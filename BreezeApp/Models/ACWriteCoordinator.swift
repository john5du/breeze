import BreezeCore
import Combine
import Observation

/// 同一端点的控制页和快捷指令共享防抖和写入代次。网络操作仍由会话串行执行。
@MainActor
@Observable
final class ACWriteCoordinator {
    let session: BroadlinkACSession
    let didReceiveState = PassthroughSubject<ACState, Never>()

    private(set) var writeGeneration: UInt64 = 0
    private(set) var temperatureGeneration: UInt64 = 0
    private(set) var pendingTemperature: Double?
    private var activeWriteCount = 0
    private var debounceTask: Task<ACState, Error>?

    init(session: BroadlinkACSession) {
        self.session = session
    }

    var isWriting: Bool { activeWriteCount > 0 }
    var isBusy: Bool { isWriting || pendingTemperature != nil }

    func canApplyPoll(_ generation: UInt64) -> Bool {
        !isBusy && generation == writeGeneration && !Task.isCancelled
    }

    func scheduleTemperature(_ target: Double, readBack: Bool = false) -> Task<ACState, Error> {
        debounceTask?.cancel()
        writeGeneration &+= 1
        temperatureGeneration &+= 1
        let generation = temperatureGeneration
        pendingTemperature = target

        let task = Task {
            defer {
                // 开关等操作也会改变 writeGeneration，只有下一次调温才能接管这个标志。
                if generation == temperatureGeneration {
                    pendingTemperature = nil
                    debounceTask = nil
                }
            }
            try await Task.sleep(for: .milliseconds(400))
            try Task.checkCancellation()
            debounceTask = nil // 从这里开始，离开控制页不再撤销这次写入。
            activeWriteCount += 1
            defer { activeWriteCount -= 1 }
            return try await send { try await $0.setTemperature(target, readBack: readBack) }
        }
        debounceTask = task
        return task
    }

    func cancelDebounce(generation: UInt64) {
        guard generation == temperatureGeneration else { return }
        debounceTask?.cancel()
    }

    func scheduleWrite(_ action: @escaping @Sendable (BroadlinkACSession) async throws -> ACState) -> Task<ACState, Error> {
        // 在返回调用方之前标记写入，不能让已在途的轮询抢先写回。
        writeGeneration &+= 1
        let generation = writeGeneration
        activeWriteCount += 1
        return Task {
            defer { activeWriteCount -= 1 }
            try Task.checkCancellation()
            do {
                return try await send(action)
            } catch let error as BreezeError {
                // 定时未生效也可能读到新状态。同步到面板和列表，仍向发起方报告失败。
                if generation == writeGeneration, let observed = error.observedState {
                    didReceiveState.send(observed)
                }
                throw error
            }
        }
    }

    private func send(_ action: @Sendable (BroadlinkACSession) async throws -> ACState) async throws -> ACState {
        let updated = try await action(session)
        didReceiveState.send(updated)
        return updated
    }
}
