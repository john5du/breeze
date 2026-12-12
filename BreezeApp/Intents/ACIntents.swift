import AppIntents
import BreezeCore
import Foundation

enum ACIntentError: Error, CustomLocalizedStringResourceConvertible {
    case noDevices, removed, unavailable, noAmbient
    case invalidDelay, timerRequiresPower, timerNotConfirmed

    init(_ error: BreezeError) {
        switch error {
        case .invalidOffTimerDelay: self = .invalidDelay
        case .offTimerRequiresPower: self = .timerRequiresPower
        case .offTimerNotConfirmed: self = .timerNotConfirmed
        default: self = .unavailable
        }
    }

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noDevices: "请先打开 Breeze，添加空调并允许访问本地网络。"
        case .removed: "这台空调已删除或配置无效，请在快捷指令中重新选择。"
        case .unavailable: "未能确认空调的响应。请检查手机和空调是否在同一局域网，并允许 Breeze 访问本地网络。"
        case .noAmbient: "空调暂时没有提供室温。"
        case .invalidDelay: "请选择 30 分钟到 23 小时 30 分钟之间的时长，每半小时一档。"
        case .timerRequiresPower: "空调已关机。请先开机，再设置或取消延时关机。"
        case .timerNotConfirmed: "空调未确认这次延时关机操作。请在 Breeze 中查看当前设置。"
        }
    }
}

extension IntentParameter where Value == ACDeviceEntity? {
    @MainActor
    func control(_ operation: @escaping @Sendable (BroadlinkACSession) async throws -> ACState) async throws -> String {
        try await write { $0.scheduleWrite(operation) }.name
    }

    @MainActor
    fileprivate func write(
        _ schedule: (ACWriteCoordinator) -> Task<ACState, Error>
    ) async throws -> (name: String, state: ACState) {
        try await run { name, writes in
            let task = schedule(writes)
            let updated = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
            return (name, updated)
        }
    }

    @MainActor
    fileprivate func run<T>(_ operation: (String, ACWriteCoordinator) async throws -> T) async throws -> T {
        let device = try await resolveDevice()
        try Task.checkCancellation()
        do {
            return try await operation(device.name, ACSessionCenter.shared.coordinator(for: device))
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as ACIntentError {
            throw error
        } catch let error as BreezeError {
            throw ACIntentError(error)
        } catch {
            // 不向系统暴露底层网络地址，也不把超时误判为权限被拒。
            throw ACIntentError.unavailable
        }
    }
}

struct TurnOnACIntent: AppIntent {
    static let title: LocalizedStringResource = "打开空调"
    static var parameterSummary: some ParameterSummary { Summary("打开\(\.$device)") }

    @Parameter(title: "空调") var device: ACDeviceEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let name = try await $device.control { try await $0.setPower(true) }
        return .result(dialog: "已向\(name)发送开机指令。")
    }
}

struct TurnOffACIntent: AppIntent {
    static let title: LocalizedStringResource = "关闭空调"
    static var parameterSummary: some ParameterSummary { Summary("关闭\(\.$device)") }

    @Parameter(title: "空调") var device: ACDeviceEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let name = try await $device.control { try await $0.setPower(false) }
        return .result(dialog: "已向\(name)发送关机指令。")
    }
}

struct SetACTemperatureIntent: AppIntent {
    static let title: LocalizedStringResource = "设置空调温度"
    static var parameterSummary: some ParameterSummary { Summary("将\(\.$device)设为\(\.$temperature)") }

    @Parameter(title: "空调") var device: ACDeviceEntity?
    @Parameter(title: "设定温度", requestValueDialog: "要设置为多少摄氏度？") var temperature: ACTemperature

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (name, updated) = try await $device.write { $0.scheduleTemperature(temperature.celsius) }
        return .result(dialog: "已向\(name)发送调温指令，设定温度为\(updated.temperature)摄氏度。")
    }
}

struct GetACStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "查询空调状态"
    static var parameterSummary: some ParameterSummary { Summary("查询\(\.$device)的状态") }

    @Parameter(title: "空调") var device: ACDeviceEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let summary = try await $device.run { name, writes in
            let state = try await writes.session.refreshState()
            guard state.power else { return "\(name)已关机。" }
            let mode = ACMode(rawValue: state.mode).map { "，\($0.displayName)模式" } ?? ""
            return "\(name)已开机\(mode)，设定温度为\(state.temperature.formatted())摄氏度。"
        }
        return .result(value: summary, dialog: "\(summary)")
    }
}

struct GetAmbientTemperatureIntent: AppIntent {
    static let title: LocalizedStringResource = "查询室温"
    static var parameterSummary: some ParameterSummary { Summary("查询\(\.$device)的室温") }

    @Parameter(title: "空调") var device: ACDeviceEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Int> {
        let (name, degrees) = try await $device.run { name, writes in
            guard let value = try await writes.session.refreshAmbient() else { throw ACIntentError.noAmbient }
            return (name, Int(value))
        }
        return .result(value: degrees, dialog: "\(name)的室温是\(degrees)摄氏度。")
    }
}
