import AppIntents

struct BreezeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TurnOnACIntent(),
            phrases: [
                "Turn on the air conditioner with \(.applicationName)",
                "Turn on \(\.$device) with \(.applicationName)",
            ],
            shortTitle: "打开空调", systemImageName: "power"
        )
        AppShortcut(
            intent: TurnOffACIntent(),
            phrases: [
                "Turn off the air conditioner with \(.applicationName)",
                "Turn off \(\.$device) with \(.applicationName)",
            ],
            shortTitle: "关闭空调", systemImageName: "power.circle"
        )
        AppShortcut(
            intent: SetACTemperatureIntent(),
            phrases: [
                "Adjust the air conditioner with \(.applicationName)",
                "Adjust the temperature of \(\.$device) with \(.applicationName)",
                "Set the air conditioner to \(\.$temperature) with \(.applicationName)",
            ],
            shortTitle: "设置空调温度", systemImageName: "thermometer.medium"
        )
        AppShortcut(
            intent: GetACStatusIntent(),
            phrases: [
                "Check the air conditioner with \(.applicationName)",
                "Check \(\.$device) with \(.applicationName)",
            ],
            shortTitle: "查询空调状态", systemImageName: "air.conditioner.horizontal"
        )
        AppShortcut(
            intent: GetAmbientTemperatureIntent(),
            phrases: [
                "Check the room temperature with \(.applicationName)",
                "Check the room temperature for \(\.$device) with \(.applicationName)",
            ],
            shortTitle: "查询室温", systemImageName: "thermometer.sun"
        )
        AppShortcut(
            intent: SetACModeIntent(),
            phrases: [
                "Change the air conditioner mode with \(.applicationName)",
                "Change the mode of \(\.$device) with \(.applicationName)",
                "Switch the air conditioner to \(\.$mode) mode with \(.applicationName)",
            ],
            shortTitle: "设置空调模式", systemImageName: "snowflake"
        )
        AppShortcut(
            intent: SetACFanSpeedIntent(),
            phrases: [
                "Adjust the air conditioner fan speed with \(.applicationName)",
                "Adjust the fan speed of \(\.$device) with \(.applicationName)",
                "Set the air conditioner fan speed to \(\.$speed) with \(.applicationName)",
            ],
            shortTitle: "设置空调风速", systemImageName: "fan"
        )
        AppShortcut(
            intent: SetACOffTimerIntent(),
            phrases: [
                "Set the air conditioner off timer with \(.applicationName)",
                "Set the off timer for \(\.$device) with \(.applicationName)",
                "Turn off the air conditioner in \(\.$delay) with \(.applicationName)",
            ],
            shortTitle: "设置延时关机", systemImageName: "timer"
        )
        AppShortcut(
            intent: CancelACOffTimerIntent(),
            phrases: [
                "Cancel the air conditioner off timer with \(.applicationName)",
                "Cancel the off timer for \(\.$device) with \(.applicationName)",
            ],
            shortTitle: "取消延时关机", systemImageName: "timer.circle"
        )
        AppShortcut(
            intent: SetACComfortIntent(),
            phrases: [
                "Adjust air conditioner comfort settings with \(.applicationName)",
                "Adjust comfort settings for \(\.$device) with \(.applicationName)",
                "Apply \(\.$action) to the air conditioner with \(.applicationName)",
            ],
            shortTitle: "睡眠、静音与强力", systemImageName: "moon.zzz"
        )
    }
}
