import BreezeCore
import Combine
import Foundation
import Observation

@MainActor
@Observable
final class ACControlViewModel {
    static let temperatureStep = 0.5
    static let pollInterval: Duration = .seconds(5)

    let config: ACDeviceConfig

    private(set) var state: ACState?
    private(set) var ambientTemperature: UInt8?
    private(set) var errorMessage: String?
    private(set) var lastUpdated: Date?

    private let writes: ACWriteCoordinator?
    private var writeSubscription: AnyCancellable?
    private var scheduledTemperatureGeneration: UInt64?
    private var activeRefreshCount = 0
    private var pollingTask: Task<Void, Never>?

    init(config: ACDeviceConfig) {
        self.config = config
        self.writes = try? ACSessionCenter.shared.coordinator(for: config)
        if let writes {
            writeSubscription = writes.didWrite.sink { [weak self] updated in
                self?.applyWriteState(updated)
                self?.errorMessage = nil
            }
        } else {
            errorMessage = BreezeErrorFormatter.describe(BreezeError.invalidMAC)
        }
    }

    var displayedTemperature: Double { writes?.pendingTemperature ?? state?.temperature ?? 24.0 }
    var hasPendingTemperatureWrite: Bool { writes?.pendingTemperature != nil }
    var isWriting: Bool { writes?.isWriting == true }
    var isWriteInFlight: Bool { writes?.isBusy == true }

    var isRefreshing: Bool {
        activeRefreshCount > 0
    }

    var currentMode: ACMode? {
        guard let raw = state?.mode else { return nil }
        return ACMode(rawValue: raw)
    }

    var currentFanSpeed: FanSpeed? {
        guard let raw = state?.fanSpeed else { return nil }
        return FanSpeed(rawValue: raw)
    }

    var currentVertical: VerticalFixation? {
        guard let raw = state?.vertical else { return nil }
        return VerticalFixation(rawValue: raw)
    }

    var currentHorizontal: HorizontalFixation? {
        guard let raw = state?.horizontal else { return nil }
        return HorizontalFixation(rawValue: raw)
    }

    func startPolling() {
        guard pollingTask == nil else { return }
        pollingTask = Task { [weak self] in
            guard let self else { return }
            await self.pollOnce(showSpinner: true)
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: Self.pollInterval)
                } catch {
                    break
                }
                guard !Task.isCancelled else { break }
                if self.isWriteInFlight {
                    continue
                }
                await self.pollOnce(showSpinner: false)
            }
        }
    }

    func pausePolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    func stopPolling() {
        pausePolling()
        if let scheduledTemperatureGeneration {
            writes?.cancelDebounce(generation: scheduledTemperatureGeneration)
            self.scheduledTemperatureGeneration = nil
        }
    }

    func refreshNow() {
        Task { [weak self] in
            await self?.pollOnce(showSpinner: true)
        }
    }

    func adjustTemperature(by delta: Double) {
        guard let writes else { return }
        let clamped = min(max(displayedTemperature + delta, ACState.temperatureMin), ACState.temperatureMax)
        let task = writes.scheduleTemperature((clamped * 2).rounded() / 2)
        let generation = writes.temperatureGeneration
        scheduledTemperatureGeneration = generation
        Task { [weak self] in
            do {
                _ = try await task.value
            } catch is CancellationError {
                return
            } catch {
                guard generation == writes.temperatureGeneration else { return }
                self?.errorMessage = BreezeErrorFormatter.describe(error)
            }
        }
    }

    func setPower(_ on: Bool) {
        performWrite { session in
            try await session.setPower(on)
        }
    }

    func setOffTimer(minutes: Int) {
        performWrite { session in
            try await session.setOffTimer(minutes: minutes)
        }
    }

    func cancelOffTimer() {
        performWrite { session in
            try await session.cancelOffTimer()
        }
    }

    func setMode(_ mode: ACMode) {
        performWrite { session in
            try await session.setMode(mode)
        }
    }

    func setFanSpeed(_ speed: FanSpeed) {
        performWrite { session in
            try await session.setFanSpeed(speed)
        }
    }

    func setVertical(_ fixation: VerticalFixation) {
        performWrite { session in
            try await session.setVertical(fixation)
        }
    }

    func setHorizontal(_ fixation: HorizontalFixation) {
        performWrite { session in
            try await session.setHorizontal(fixation)
        }
    }

    func setDisplay(_ on: Bool) {
        performWrite { session in
            try await session.setDisplay(on)
        }
    }

    func setSleep(_ on: Bool) {
        performWrite { session in
            try await session.setSleep(on)
        }
    }

    func setHealth(_ on: Bool) {
        performWrite { session in
            try await session.setHealth(on)
        }
    }

    func setClean(_ on: Bool) {
        performWrite { session in
            try await session.setClean(on)
        }
    }

    func setMildew(_ on: Bool) {
        performWrite { session in
            try await session.setMildew(on)
        }
    }

    func setTurbo(_ on: Bool) {
        performWrite { session in
            try await session.setTurbo(on)
        }
    }

    func setMute(_ on: Bool) {
        performWrite { session in
            try await session.setMute(on)
        }
    }

    private func performWrite(_ action: @escaping @Sendable (BroadlinkACSession) async throws -> ACState) {
        guard let writes else { return }
        let task = writes.scheduleWrite(action)
        let generation = writes.writeGeneration
        Task { [weak self] in
            do {
                _ = try await task.value
            } catch is CancellationError {
                return
            } catch {
                guard writes.writeGeneration == generation else { return }
                if let observedState = (error as? BreezeError)?.observedState {
                    self?.applyWriteState(observedState)
                }
                self?.errorMessage = BreezeErrorFormatter.describe(error)
            }
        }
    }

    private func applyWriteState(_ updated: ACState) {
        state = updated
        lastUpdated = Date()
    }

    private func pollOnce(showSpinner: Bool) async {
        guard let writes, !writes.isBusy else { return }
        let session = writes.session
        let generationBeforePoll = writes.writeGeneration
        if showSpinner {
            activeRefreshCount += 1
        }
        defer {
            if showSpinner {
                activeRefreshCount -= 1
            }
        }

        do {
            let fetchedState = try await session.refreshState()
            guard writes.canApplyPoll(generationBeforePoll) else { return }
            let fetchedAmbient: UInt8?
            do {
                fetchedAmbient = try await session.refreshAmbient()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                fetchedAmbient = nil
            }

            // 若轮询期间有新的写入请求发出，丢弃旧轮询结果，防止界面回弹。
            // 离开页面时的取消也要丢掉，不能当成设备错误显示。
            guard writes.canApplyPoll(generationBeforePoll) else { return }
            state = fetchedState
            if let ambient = fetchedAmbient {
                ambientTemperature = ambient
            }
            errorMessage = nil
            lastUpdated = Date()
        } catch is CancellationError {
            return
        } catch {
            guard writes.canApplyPoll(generationBeforePoll) else { return }
            errorMessage = BreezeErrorFormatter.describe(error)
        }
    }
}

struct DeviceRowStatus: Equatable, Sendable {
    var state: ACState?
    var ambientTemperature: UInt8?
    var isLoading = false
    var hasError = false
    var endpointSignature: String
}

@MainActor
@Observable
final class DeviceListViewModel {
    static let pollInterval: Duration = .seconds(10)

    private(set) var statuses: [UUID: DeviceRowStatus] = [:]
    private var pollingTask: Task<Void, Never>?
    private var isVisible = false
    private var devices: [ACDeviceConfig] = []
    /// 设备列表或轮询循环换代后，在途结果不能再写回。
    private var pollGeneration: UInt64 = 0
    /// 下拉刷新按设备复用在途查询，已完成的设备会重新查询。
    private var devicePolls: [UUID: Task<Void, Never>] = [:]
    private var writeSubscriptions: [UUID: AnyCancellable] = [:]

    func status(for deviceID: UUID) -> DeviceRowStatus? {
        statuses[deviceID]
    }

    func start(devices: [ACDeviceConfig]) {
        isVisible = true
        self.devices = devices
        pruneAndResetChanged(devices: devices)
        restartLoop()
    }

    func stop() {
        isVisible = false
        cancelLoop()
    }

    func updateDevices(_ devices: [ACDeviceConfig]) {
        guard devices != self.devices else { return }
        let configurationsChanged = Set(devices) != Set(self.devices)
        self.devices = devices
        // 行顺序变化时保留现有状态和在途查询。
        guard configurationsChanged else { return }
        pruneAndResetChanged(devices: devices)
        guard isVisible else { return }
        restartLoop()
    }

    func refreshAll(devices: [ACDeviceConfig]) async {
        guard isVisible, !Task.isCancelled else { return }
        updateDevices(devices)
        await pollNow(showLoading: true)
    }

    private func cancelLoop() {
        pollGeneration &+= 1
        pollingTask?.cancel()
        pollingTask = nil
        for task in devicePolls.values {
            task.cancel()
        }
        devicePolls.removeAll()
        writeSubscriptions.removeAll()
        clearLoading()
    }

    private func restartLoop() {
        cancelLoop()
        guard isVisible, !devices.isEmpty else { return }
        let generation = pollGeneration
        pollingTask = Task { [weak self] in
            guard let self else { return }
            guard !Task.isCancelled, generation == self.pollGeneration else { return }
            await self.pollNow(showLoading: true)
            while !Task.isCancelled, generation == self.pollGeneration {
                do {
                    try await Task.sleep(for: Self.pollInterval)
                } catch {
                    break
                }
                guard !Task.isCancelled, generation == self.pollGeneration else { break }
                await self.pollNow(showLoading: false)
            }
        }
    }

    private func clearLoading() {
        for id in statuses.keys {
            guard var status = statuses[id], status.isLoading else { continue }
            status.isLoading = false
            statuses[id] = status
        }
    }

    private func pollNow(showLoading: Bool) async {
        let generation = pollGeneration
        let tasks = devices.map { device in
            if let task = devicePolls[device.id] {
                return task
            }
            let task = Task { [weak self] in
                guard let self else { return }
                await self.pollSingleDevice(device, generation: generation, showLoading: showLoading)
                if generation == self.pollGeneration {
                    self.devicePolls[device.id] = nil
                }
            }
            devicePolls[device.id] = task
            return task
        }
        for task in tasks {
            await task.value
        }
    }

    private func pruneAndResetChanged(devices: [ACDeviceConfig]) {
        let validIDs = Set(devices.map(\.id))
        statuses = statuses.filter { validIDs.contains($0.key) }
        for device in devices {
            let signature = Self.endpointSignature(for: device)
            if let existing = statuses[device.id], existing.endpointSignature != signature {
                statuses[device.id] = DeviceRowStatus(endpointSignature: signature)
            }
        }
    }

    private func pollSingleDevice(
        _ device: ACDeviceConfig,
        generation: UInt64,
        showLoading: Bool
    ) async {
        let signature = Self.endpointSignature(for: device)
        guard generation == pollGeneration else { return }
        guard let writes = try? ACSessionCenter.shared.coordinator(for: device) else {
            writeStatus(deviceID: device.id, generation: generation, signature: signature) { current in
                current.isLoading = false
                current.hasError = true
            }
            return
        }

        if writeSubscriptions[device.id] == nil {
            writeSubscriptions[device.id] = writes.didWrite.sink { [weak self] updated in
                self?.writeStatus(deviceID: device.id, generation: generation, signature: signature) { current in
                    current.state = updated
                    current.isLoading = false
                    current.hasError = false
                }
            }
        }
        guard !writes.isBusy else { return }
        let session = writes.session
        let beforePoll = writes.writeGeneration
        defer {
            if !writes.canApplyPoll(beforePoll) {
                writeStatus(deviceID: device.id, generation: generation, signature: signature) { $0.isLoading = false }
            }
        }
        if showLoading {
            let cachedState = await session.state
            let cachedAmbient = await session.ambientTemperature
            guard generation == pollGeneration, writes.canApplyPoll(beforePoll) else { return }
            writeStatus(deviceID: device.id, generation: generation, signature: signature) { current in
                if let cachedState {
                    current.state = cachedState
                }
                if let cachedAmbient {
                    current.ambientTemperature = cachedAmbient
                }
                current.isLoading = current.state == nil
            }
        }

        do {
            let fetchedState = try await session.refreshState()
            guard generation == pollGeneration, writes.canApplyPoll(beforePoll) else { return }
            let fetchedAmbient = try await ambientIgnoringFailure(session)
            guard generation == pollGeneration, writes.canApplyPoll(beforePoll) else { return }
            let cachedAmbient = await session.ambientTemperature
            guard generation == pollGeneration, writes.canApplyPoll(beforePoll) else { return }
            let resolvedAmbient = fetchedAmbient ?? cachedAmbient
            writeStatus(deviceID: device.id, generation: generation, signature: signature) { current in
                current.state = fetchedState
                if let resolvedAmbient {
                    current.ambientTemperature = resolvedAmbient
                }
                current.isLoading = false
                current.hasError = false
            }
        } catch is CancellationError {
            writeStatus(deviceID: device.id, generation: generation, signature: signature) { current in
                current.isLoading = false
            }
        } catch {
            guard writes.canApplyPoll(beforePoll) else { return }
            writeStatus(deviceID: device.id, generation: generation, signature: signature) { current in
                current.isLoading = false
                current.hasError = true
            }
        }
    }

    /// 室温读失败留空，调用方改用会话里已有的值。取消必须继续往外抛。
    private func ambientIgnoringFailure(_ session: BroadlinkACSession) async throws -> UInt8? {
        do {
            return try await session.refreshAmbient()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return nil
        }
    }

    /// 设备已删除、端点已变或这一轮已被取消时不写回，避免把剪掉的行又插回来。
    private func writeStatus(
        deviceID: UUID,
        generation: UInt64,
        signature: String,
        _ update: (inout DeviceRowStatus) -> Void
    ) {
        guard generation == pollGeneration else { return }
        guard devices.contains(where: { $0.id == deviceID }) else { return }
        var current = statuses[deviceID] ?? DeviceRowStatus(endpointSignature: signature)
        guard current.endpointSignature == signature else { return }
        update(&current)
        statuses[deviceID] = current
    }

    private static func endpointSignature(for device: ACDeviceConfig) -> String {
        "\(device.host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())|\(device.port)|\(device.macString)"
    }
}
