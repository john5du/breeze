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
    }
}
