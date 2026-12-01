import BreezeCore
import Foundation
import Observation

@MainActor
@Observable
final class ACControlViewModel {
    static let temperatureStep = 0.5
    static let temperatureDebounce: Duration = .milliseconds(400)
    static let pollInterval: Duration = .seconds(5)

    let config: ACDeviceConfig

    private(set) var state: ACState?
    private(set) var ambientTemperature: UInt8?
    private(set) var displayedTemperature: Double = 24.0
    private(set) var isRefreshing = false
    private(set) var isWriting = false
    private(set) var hasPendingTemperatureWrite = false
    private(set) var errorMessage: String?
    private(set) var lastUpdated: Date?

    private let session: BroadlinkACSession?
    private var activeWriteCount = 0
    /// 调温和其他控制都会增加。已经发出的轮询用它丢掉过期结果。
    private var writeGeneration: UInt64 = 0
    /// 只有调温增加。其他控制不能动它，否则防抖标志清不掉，轮询会一直停。
    private var temperatureGeneration: UInt64 = 0
    private var temperatureDebounceTask: Task<Void, Never>?
    private var pollingTask: Task<Void, Never>?

    init(config: ACDeviceConfig) {
        self.config = config
        if let macData = config.macData {
            self.session = try? ACSessionCenter.shared.session(
                name: config.name,
                host: config.host,
                mac: macData,
                port: config.port
            )
        } else {
            self.session = nil
            self.errorMessage = BreezeErrorFormatter.describe(BreezeError.invalidMAC)
        }
    }

    var isWriteInFlight: Bool {
        activeWriteCount > 0 || hasPendingTemperatureWrite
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

    func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
        temperatureDebounceTask?.cancel()
        temperatureDebounceTask = nil
        hasPendingTemperatureWrite = false
    }

    func refreshNow() {
        Task { [weak self] in
            await self?.pollOnce(showSpinner: true)
        }
    }

    func adjustTemperature(by delta: Double) {
        let base = hasPendingTemperatureWrite ? displayedTemperature : (state?.temperature ?? displayedTemperature)
        let clamped = min(
            max(base + delta, ACState.temperatureMin),
            ACState.temperatureMax
        )
        let rounded = (clamped * 2).rounded() / 2
        displayedTemperature = rounded
        scheduleTemperatureWrite(rounded)
    }

    func setPower(_ on: Bool) {
        performWrite { session in
            try await session.setPower(on)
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

    private func scheduleTemperatureWrite(_ target: Double) {
        temperatureDebounceTask?.cancel()
        temperatureGeneration &+= 1
        writeGeneration &+= 1
        hasPendingTemperatureWrite = true
        let scheduledTemperatureGeneration = temperatureGeneration

        temperatureDebounceTask = Task { [weak self] in
            do {
                try await Task.sleep(for: Self.temperatureDebounce)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            await self.commitTemperature(
                target,
                temperatureGeneration: scheduledTemperatureGeneration
            )
        }
    }

    private func commitTemperature(
        _ target: Double,
        temperatureGeneration scheduledTemperatureGeneration: UInt64
    ) async {
        guard temperatureGeneration == scheduledTemperatureGeneration else { return }
        guard let session else {
            hasPendingTemperatureWrite = false
            return
        }
        activeWriteCount += 1
        isWriting = true
        defer {
            activeWriteCount -= 1
            // 期间如果又调了一次温度，不能把新的防抖标志清掉。
            // 其他控制只增加 writeGeneration，不会拦这里。
            if temperatureGeneration == scheduledTemperatureGeneration {
                hasPendingTemperatureWrite = false
            }
            isWriting = activeWriteCount > 0
        }

        do {
            let updated = try await session.setTemperature(target)
            guard temperatureGeneration == scheduledTemperatureGeneration else { return }
            state = updated
            displayedTemperature = updated.temperature
            errorMessage = nil
            lastUpdated = Date()
        } catch {
            guard temperatureGeneration == scheduledTemperatureGeneration else { return }
            errorMessage = BreezeErrorFormatter.describe(error)
            if let current = state {
                displayedTemperature = current.temperature
            }
        }
    }

    private func performWrite(_ action: @escaping @Sendable (BroadlinkACSession) async throws -> ACState) {
        guard let session else {
            errorMessage = BreezeErrorFormatter.describe(BreezeError.invalidMAC)
            return
        }
        writeGeneration &+= 1
        let generation = writeGeneration

        Task { [weak self] in
            guard let self else { return }
            self.activeWriteCount += 1
            self.isWriting = true
            defer {
                self.activeWriteCount -= 1
                self.isWriting = self.activeWriteCount > 0
            }

            do {
                let updated = try await action(session)
                self.state = updated
                if !self.hasPendingTemperatureWrite {
                    self.displayedTemperature = updated.temperature
                }
                self.errorMessage = nil
                self.lastUpdated = Date()
            } catch {
                if self.writeGeneration == generation {
                    self.errorMessage = BreezeErrorFormatter.describe(error)
                }
            }
        }
    }

    private func pollOnce(showSpinner: Bool) async {
        guard let session else { return }
        guard !isWriteInFlight else { return }

        let generationBeforePoll = writeGeneration
        if showSpinner {
            isRefreshing = true
        }
        defer {
            if showSpinner {
                isRefreshing = false
            }
        }

        do {
            let fetchedState = try await session.refreshState()
            let fetchedAmbient = try? await session.refreshAmbient()

            // 若轮询期间有新的写入请求发出，丢弃旧轮询结果，防止界面回弹。
            guard generationBeforePoll == writeGeneration, !isWriteInFlight else {
                return
            }
            state = fetchedState
            displayedTemperature = fetchedState.temperature
            if let ambient = fetchedAmbient ?? nil {
                ambientTemperature = ambient
            }
            errorMessage = nil
            lastUpdated = Date()
        } catch {
            guard generationBeforePoll == writeGeneration, !isWriteInFlight else {
                return
            }
            errorMessage = BreezeErrorFormatter.describe(error)
        }
    }
}
