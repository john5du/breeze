import Foundation

/// 一台空调一个 actor。认证、查询、控制都在这里串行。
/// actor 在 `await` 时会重入，所以下面用操作门闩把一整轮网络调用包住，
/// 避免两帧同时在飞，也避免后一次 `0x65` 把正在用的 key 清掉。
public actor BroadlinkACSession {
    /// 首次发送之外再试的次数。附录 B 要求超时重试 2–3 次。
    public static let timeoutRetries = 3
    public static let attemptTimeout: Duration = .seconds(1)

    public let name: String
    public let host: String
    public let port: UInt16
    public let mac: Data

    public private(set) var state: ACState?
    public private(set) var ambientTemperature: UInt8?
    public private(set) var isAuthenticated = false

    private let transport: any UDPTransport
    /// 初始值 `0...0xFFFE`，每次发送前加 1。
    private var packetCount: UInt16
    private var deviceID: Data
    private var key: Data
    private let iv: Data
    /// 为真时已有一轮认证、查询或控制占着传输。等待者在它结束后按顺序继续。
    private var operationInFlight = false
    private var operationWaiters: [CheckedContinuation<Void, Never>] = []

    public init(
        name: String,
        host: String,
        mac: Data,
        port: UInt16 = Broadlink.defaultPort,
        transport: any UDPTransport,
        packetCount: UInt16 = UInt16.random(in: 0...0xFFFE)
    ) throws {
        guard mac.count == 6 else { throw BreezeError.invalidMAC }
        self.name = name
        self.host = host
        self.port = port
        self.mac = mac
        self.transport = transport
        self.packetCount = packetCount
        self.deviceID = Data(repeating: 0, count: 4)
        self.key = Broadlink.initKey
        self.iv = Broadlink.iv
    }

    public init(
        name: String,
        host: String,
        mac: Data,
        port: UInt16 = Broadlink.defaultPort
    ) throws {
        try self.init(
            name: name,
            host: host,
            mac: mac,
            port: port,
            transport: NWUDPTransport(host: host, port: port)
        )
    }

    public func authenticate() async throws {
        try await exclusively {
            self.isAuthenticated = false
            try await self.performAuth()
        }
    }

    /// 等当前操作完成后丢掉会话 key 与 device ID。下次查询或控制会重新发 `0x65`。
    /// 同一台设备必须继续用这个 actor，不能为了重置再新建一个。
    public func invalidateAuthentication() async {
        await beginOperation()
        defer { endOperation() }
        isAuthenticated = false
        key = Broadlink.initKey
        deviceID = Data(repeating: 0, count: 4)
    }

    public func refreshState() async throws -> ACState {
        try await exclusively {
            try await self.readWithAuth {
                try await self.readState()
            }
        }
    }

    public func refreshAmbient() async throws -> UInt8? {
        try await exclusively {
            try await self.readWithAuth {
                try await self.readAmbient()
            }
        }
    }

    /// 支持 readBack 的控制默认返回已应答的写入值；启用时返回设备实际读回值，
    /// 由调用方核对目标字段。写入与读回之间不会插入其他会话操作。
    public func setTemperature(_ celsius: Double, readBack: Bool = false) async throws -> ACState {
        try await update(readBack: readBack) { state in
            state.temperature = celsius
        }
    }

    public func setPower(_ on: Bool, readBack: Bool = false) async throws -> ACState {
        try await update(readBack: readBack) { state in
            if state.power != on {
                state.offTimer.isEnabled = false
            }
            state.power = on
        }
    }

    public func setOffTimer(minutes: Int) async throws -> ACState {
        try await updateOffTimer(ACOffTimer(delayMinutes: minutes))
    }

    public func cancelOffTimer() async throws -> ACState {
        try await updateOffTimer(nil)
    }

    public func setMode(_ mode: ACMode, readBack: Bool = false) async throws -> ACState {
        try await update(readBack: readBack) { state in
            state.mode = mode.rawValue
        }
    }

    public func setFanSpeed(_ speed: FanSpeed, readBack: Bool = false) async throws -> ACState {
        // 参考 `set_fanspeed`：改风速时 turbo、mute 都清 0。
        try await update(readBack: readBack) { state in
            state.fanSpeed = speed.rawValue
            state.turbo = false
            state.mute = false
        }
    }

    public func setVertical(_ fixation: VerticalFixation) async throws -> ACState {
        try await update { state in
            state.vertical = fixation.rawValue
        }
    }

    public func setHorizontal(_ fixation: HorizontalFixation) async throws -> ACState {
        try await update { state in
            state.horizontal = fixation.rawValue
        }
    }

    public func setDisplay(_ on: Bool) async throws -> ACState {
        try await update { state in
            state.display = on
        }
    }

    public func setSleep(_ on: Bool, readBack: Bool = false) async throws -> ACState {
        try await update(readBack: readBack) { state in
            state.sleep = on
        }
    }

    public func setHealth(_ on: Bool) async throws -> ACState {
        try await update { state in
            state.health = on
        }
    }

    public func setClean(_ on: Bool) async throws -> ACState {
        try await update { state in
            state.clean = on
        }
    }

    public func setMildew(_ on: Bool) async throws -> ACState {
        try await update { state in
            state.mildew = on
        }
    }

    /// 参考 `set_turbo` 不论传入 ON 还是 OFF，都会把 mute 置 0、风速置 `NONE`。
    public func setTurbo(_ on: Bool, readBack: Bool = false) async throws -> ACState {
        try await update(readBack: readBack) { state in
            state.turbo = on
            state.mute = false
            state.fanSpeed = FanSpeed.none.rawValue
        }
    }

    /// 参考 `set_mute` 同样会清 turbo，并把风速置 `NONE`。
    public func setMute(_ on: Bool, readBack: Bool = false) async throws -> ACState {
        try await update(readBack: readBack) { state in
            state.mute = on
            state.turbo = false
            state.fanSpeed = FanSpeed.none.rawValue
        }
    }

    private func update(readBack: Bool = false, _ mutate: (inout ACState) -> Void) async throws -> ACState {
        try await exclusively {
            let requested = try await self.readWithAuth {
                var current = try await self.readState()
                mutate(&current)
                try await self.commit(&current)
                return current
            }
            guard readBack else {
                self.state = requested
                return requested
            }
            // 应答后的查询单独重试，确认失败不能重发控制，也不把请求值当作实测状态。
            return try await self.readWithAuth { try await self.readState() }
        }
    }

    private func updateOffTimer(_ timer: ACOffTimer?) async throws -> ACState {
        try await exclusively {
            let requested = try await self.readWithAuth {
                var current = try await self.readState()
                // 定时关机只在开机时写入。关机状态可能有遥控器设置的开机定时。
                guard current.power else { return current }
                if let timer {
                    current.offTimer = timer
                } else {
                    current.offTimer.isEnabled = false
                }
                try await self.commit(&current)
                return current
            }
            guard requested.power else {
                throw BreezeError.offTimerRequiresPower(observedState: requested)
            }

            let confirmed = try await self.readWithAuth { try await self.readState() }
            guard confirmed.power, confirmed.offTimer.isEnabled == requested.offTimer.isEnabled,
                  timer == nil || confirmed.offTimer == requested.offTimer else {
                throw BreezeError.offTimerNotConfirmed(observedState: confirmed)
            }
            return confirmed
        }
    }

    /// 先认证再读。取消不算会话失败，不能因此再发一次 `0x65`。
    private func readWithAuth<T>(_ read: () async throws -> T) async throws -> T {
        if !isAuthenticated {
            try await performAuth()
        }
        do {
            return try await read()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            isAuthenticated = false
            try await performAuth()
            return try await read()
        }
    }

    /// 拿到操作权后才碰 key、计数和传输。等待期间被取消的任务醒来后立刻放弃，不发报文。
    private func exclusively<T>(_ operation: () async throws -> T) async throws -> T {
        await beginOperation()
        defer { endOperation() }
        try Task.checkCancellation()
        return try await operation()
    }

    private func beginOperation() async {
        if !operationInFlight {
            operationInFlight = true
            return
        }
        await withCheckedContinuation { continuation in
            operationWaiters.append(continuation)
        }
    }

    private func endOperation() {
        if operationWaiters.isEmpty {
            operationInFlight = false
        } else {
            operationWaiters.removeFirst().resume()
        }
    }

    private func readState() async throws -> ACState {
        let decrypted = try await send(command: Broadlink.commandAC, plaintext: Broadlink.getACStates)
        let decoded = try ACState.decodeStatusResponse(decrypted)
        state = decoded
        return decoded
    }

    private func readAmbient() async throws -> UInt8? {
        let decrypted = try await send(command: Broadlink.commandAC, plaintext: Broadlink.getACInfo)
        switch ACInfo.ambient(in: decrypted) {
        case .invalid:
            throw BreezeError.invalidInfoPacket
        case .unchanged:
            return ambientTemperature
        case .value(let temperature):
            ambientTemperature = temperature
            return temperature
        }
    }

    private func commit(_ state: inout ACState) async throws {
        state.quantizeTemperature()
        // 编码器不写 ifeel。缓存改成与即将发出的报文一致，避免界面还显示刚被清掉的位。
        state.ifeel = false
        let decrypted = try await send(command: Broadlink.commandAC, plaintext: state.controlPlaintext())
        try ACState.validateControlResponse(decrypted)
    }

    private func performAuth() async throws {
        let previousKey = key
        let previousID = deviceID
        key = Broadlink.initKey
        deviceID = Data(repeating: 0, count: 4)
        do {
            let decrypted = try await send(
                command: Broadlink.commandAuth,
                plaintext: AuthPayload.plaintext()
            )
            let material = try AuthPayload.parse(decrypted)
            deviceID = material.deviceID
            key = material.key
            isAuthenticated = true
        } catch {
            key = previousKey
            deviceID = previousID
            isAuthenticated = false
            throw error
        }
    }

    private func send(command: UInt8, plaintext: Data) async throws -> Data {
        var lastTimeout: Error = BreezeError.timeout
        let attempts = Self.timeoutRetries + 1
        for _ in 0..<attempts {
            try Task.checkCancellation()
            let count = packetCount &+ 1
            let packet = try OuterPacket.build(
                command: command,
                plaintext: plaintext,
                packetCount: count,
                mac: mac,
                deviceID: deviceID,
                key: key,
                iv: iv
            )
            packetCount = count
            do {
                let datagram = try await transport.send(packet, timeout: Self.attemptTimeout)
                let response = try OuterPacket.parse(datagram)
                guard response.errorCode == 0 else {
                    throw BreezeError.deviceError(response.errorCode)
                }
                return try AES128CBC.decrypt(response.ciphertext, key: key, iv: iv)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if case BreezeError.timeout = error {
                    lastTimeout = error
                    continue
                }
                throw error
            }
        }
        throw lastTimeout
    }
}
