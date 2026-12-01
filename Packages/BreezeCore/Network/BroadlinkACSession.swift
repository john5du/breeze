import Foundation

/// 一台空调一个 actor。认证、查询、控制都在这里串行。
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
        isAuthenticated = false
        try await performAuth()
    }

    /// 丢掉会话 key 与 device ID。下次查询或控制会重新发 `0x65`。
    /// 同一台设备必须继续用这个 actor，不能为了重置再新建一个。
    public func invalidateAuthentication() {
        isAuthenticated = false
        key = Broadlink.initKey
        deviceID = Data(repeating: 0, count: 4)
    }

    public func refreshState() async throws -> ACState {
        if !isAuthenticated {
            try await performAuth()
        }
        do {
            return try await readState()
        } catch {
            isAuthenticated = false
            try await performAuth()
            return try await readState()
        }
    }

    public func refreshAmbient() async throws -> UInt8? {
        if !isAuthenticated {
            try await performAuth()
        }
        do {
            return try await readAmbient()
        } catch {
            isAuthenticated = false
            try await performAuth()
            return try await readAmbient()
        }
    }

    public func setTemperature(_ celsius: Double) async throws -> ACState {
        try await update { state in
            state.temperature = celsius
        }
    }

    public func setPower(_ on: Bool) async throws -> ACState {
        try await update { state in
            state.power = on
        }
    }

    public func setMode(_ mode: ACMode) async throws -> ACState {
        try await update { state in
            state.mode = mode.rawValue
        }
    }

    public func setFanSpeed(_ speed: FanSpeed) async throws -> ACState {
        // 参考 `set_fanspeed`：改风速时 turbo、mute 都清 0。
        try await update { state in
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

    public func setSleep(_ on: Bool) async throws -> ACState {
        try await update { state in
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
    public func setTurbo(_ on: Bool) async throws -> ACState {
        try await update { state in
            state.turbo = on
            state.mute = false
            state.fanSpeed = FanSpeed.none.rawValue
        }
    }

    /// 参考 `set_mute` 同样会清 turbo，并把风速置 `NONE`。
    public func setMute(_ on: Bool) async throws -> ACState {
        try await update { state in
            state.mute = on
            state.turbo = false
            state.fanSpeed = FanSpeed.none.rawValue
        }
    }

    private func update(_ mutate: (inout ACState) -> Void) async throws -> ACState {
        if !isAuthenticated {
            try await performAuth()
        }
        do {
            return try await apply(mutate)
        } catch {
            isAuthenticated = false
            try await performAuth()
            return try await apply(mutate)
        }
    }

    private func apply(_ mutate: (inout ACState) -> Void) async throws -> ACState {
        var current = try await readState()
        mutate(&current)
        try await commit(&current)
        state = current
        return current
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
