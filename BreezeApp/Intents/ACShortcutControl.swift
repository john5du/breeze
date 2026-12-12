import AppIntents
import BreezeCore
import Foundation

extension ACState {
    var spokenSettings: String {
        let mode = ACMode(rawValue: self.mode).map { "，\($0.displayName)模式" } ?? ""
        return "\(mode)，设定温度为\(temperature.formatted())摄氏度"
    }
}

/// 用同一份目标参数发送和核对指令；只有成功确认才向后续快捷指令输出文本。
enum ACShortcutControl: Sendable {
    case power(Bool)
    case temperature(Double)
    case mode(ACMode)
    case fanSpeed(FanSpeed)
    case comfort(ACComfortAction)
    case offTimer(ACOffTimerDelay)
    case cancelOffTimer

    @MainActor
    func schedule(on writes: ACWriteCoordinator) -> Task<ACState, Error> {
        switch self {
        case .power(let on):
            writes.scheduleWrite { try await $0.setPower(on, readBack: true) }
        case .temperature(let degrees):
            writes.scheduleTemperature(degrees, readBack: true)
        case .mode(let mode):
            writes.scheduleWrite { try await $0.setMode(mode, readBack: true) }
        case .fanSpeed(let speed):
            writes.scheduleWrite { try await $0.setFanSpeed(speed, readBack: true) }
        case .comfort(let action):
            writes.scheduleWrite { try await action.apply(to: $0) }
        // 这两个会话方法已经读回并校验定时，无需额外查询。
        case .offTimer(let delay):
            writes.scheduleWrite { try await $0.setOffTimer(minutes: delay.rawValue) }
        case .cancelOffTimer:
            writes.scheduleWrite { try await $0.cancelOffTimer() }
        }
    }

    func result(name: String, observed state: ACState) throws -> IntentResultContainer<String, Never, Never, IntentDialog> {
        let message = try feedback(name: name, state: state)
        return .result(value: message, dialog: "\(message)")
    }

    private func feedback(name: String, state: ACState) throws -> String {
        let ending = state.power ? "。" : "，空调目前处于关机状态。"
        switch self {
        case .power(let on):
            guard state.power == on else {
                throw ACIntentError.unexpectedState(state.power ? "\(name)仍然开着。" : "\(name)仍处于关机状态。")
            }
            return on ? "已为你打开\(name)\(state.spokenSettings)。" : "\(name)已关闭。"
        case .temperature(let degrees):
            let actual = state.temperature.formatted()
            guard state.temperature == degrees else {
                throw ACIntentError.unexpectedState("\(name)当前的设定温度为\(actual)度。")
            }
            return "\(name)的设定温度已调至\(actual)度\(ending)"
        case .mode(let mode):
            guard state.mode == mode.rawValue else {
                throw ACIntentError.unexpectedState("\(name)未切换到\(mode.displayName)模式。")
            }
            return "\(name)已切换到\(mode.displayName)模式\(ending)"
        case .fanSpeed(let speed):
            guard state.fanSpeed == speed.rawValue, !state.turbo, !state.mute else {
                throw ACIntentError.unexpectedState("\(name)的风速与设置不符。")
            }
            return "\(name)的风速已设为\(speed.displayName)\(ending)"
        case .comfort(let action):
            guard action.isConfirmed(by: state) else {
                throw ACIntentError.unexpectedState("\(name)的舒适功能与设置不符。")
            }
            return "\(name)已\(String(localized: action.localizedStringResource))\(ending)"
        case .offTimer(let delay):
            return "\(name)已设为\(String(localized: delay.localizedStringResource))后关机。"
        case .cancelOffTimer:
            return "\(name)的延时关机已取消。"
        }
    }
}
