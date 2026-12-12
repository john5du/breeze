import AppIntents
import BreezeCore
import Foundation

enum ACModeChoice: String, AppEnum {
    case cooling, heating, dry, fan, auto

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "运行模式")
    static let caseDisplayRepresentations: [ACModeChoice: DisplayRepresentation] = [
        .cooling: "制冷", .heating: "制热", .dry: "除湿", .fan: "送风", .auto: "自动",
    ]

    var value: ACMode {
        switch self {
        case .cooling: .cooling
        case .heating: .heating
        case .dry: .dry
        case .fan: .fan
        case .auto: .auto
        }
    }
}

struct SetACModeIntent: AppIntent {
    static let title: LocalizedStringResource = "设置空调模式"
    static var parameterSummary: some ParameterSummary { Summary("将\(\.$device)切换到\(\.$mode)模式") }

    @Parameter(title: "空调") var device: ACDeviceEntity?
    @Parameter(title: "运行模式", requestValueDialog: "要切换到哪种模式？") var mode: ACModeChoice

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        try await $device.control(.mode(mode.value))
    }
}

enum ACFanSpeedChoice: String, AppEnum {
    case auto, low, medium, high

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "风速")
    static let caseDisplayRepresentations: [ACFanSpeedChoice: DisplayRepresentation] = [
        .auto: "自动",
        .low: .init(title: "低风", synonyms: ["低速", "低档"]),
        .medium: .init(title: "中风", synonyms: ["中速", "中档"]),
        .high: .init(title: "高风", synonyms: ["高速", "高档"]),
    ]

    var value: FanSpeed {
        switch self {
        case .auto: .auto
        case .low: .low
        case .medium: .medium
        case .high: .high
        }
    }
}

struct SetACFanSpeedIntent: AppIntent {
    static let title: LocalizedStringResource = "设置空调风速"
    static let description = IntentDescription("设置常规风速，同时关闭静音和强力。")
    static var parameterSummary: some ParameterSummary { Summary("将\(\.$device)的风速设为\(\.$speed)") }

    @Parameter(title: "空调") var device: ACDeviceEntity?
    @Parameter(title: "风速", requestValueDialog: "要把风速调到哪一档？") var speed: ACFanSpeedChoice

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        try await $device.control(.fanSpeed(speed.value))
    }
}

/// 口令只带一个动态参数，把功能和开关方向放在一起，重复执行不会反转。
enum ACComfortAction: String, AppEnum {
    case sleepOn, sleepOff, muteOn, muteOff, turboOn, turboOff

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "舒适功能")
    static let caseDisplayRepresentations: [ACComfortAction: DisplayRepresentation] = [
        .sleepOn: "开启睡眠模式", .sleepOff: "关闭睡眠模式",
        .muteOn: "开启静音", .muteOff: "关闭静音",
        .turboOn: "开启强力模式", .turboOff: "关闭强力模式",
    ]

    func apply(to session: BroadlinkACSession) async throws -> ACState {
        switch self {
        case .sleepOn, .sleepOff: try await session.setSleep(self == .sleepOn, readBack: true)
        case .muteOn, .muteOff: try await session.setMute(self == .muteOn, readBack: true)
        case .turboOn, .turboOff: try await session.setTurbo(self == .turboOn, readBack: true)
        }
    }

    func isConfirmed(by state: ACState) -> Bool {
        switch self {
        case .sleepOn, .sleepOff: state.sleep == (self == .sleepOn)
        case .muteOn, .muteOff: state.mute == (self == .muteOn) && !state.turbo
        case .turboOn, .turboOff: state.turbo == (self == .turboOn) && !state.mute
        }
    }
}

struct SetACComfortIntent: AppIntent {
    static let title: LocalizedStringResource = "设置空调睡眠、静音或强力"
    static let description = IntentDescription("静音和强力互斥。开启或关闭其中一项时，另一项和常规风速都会清除。")
    static var parameterSummary: some ParameterSummary { Summary("让\(\.$device)\(\.$action)") }

    @Parameter(title: "空调") var device: ACDeviceEntity?
    @Parameter(title: "舒适功能", requestValueDialog: "要开启或关闭哪项功能？睡眠、静音还是强力？") var action: ACComfortAction

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        try await $device.control(.comfort(action))
    }
}

struct SetACOffTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "设置空调延时关机"
    static let description = IntentDescription("空调开机时可设置 30 分钟至 23 小时 30 分钟的延时，每半小时一档。")
    static var parameterSummary: some ParameterSummary { Summary("让\(\.$device)在\(\.$delay)后关机") }

    @Parameter(title: "空调") var device: ACDeviceEntity?
    @Parameter(title: "延时时长", requestValueDialog: "要让空调多久后关机？") var delay: ACOffTimerDelay

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        try await $device.control(.offTimer(delay))
    }
}

struct CancelACOffTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "取消空调延时关机"
    static var parameterSummary: some ParameterSummary { Summary("取消\(\.$device)的延时关机") }

    @Parameter(title: "空调") var device: ACDeviceEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        try await $device.control(.cancelOffTimer)
    }
}
