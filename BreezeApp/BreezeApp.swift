import SwiftUI

@main
struct BreezeApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView(store: DeviceStore.shared)
                .onAppear {
                    // 升级后同步已有设备。后台执行快捷指令不需要重建口令索引。
                    BreezeShortcuts.updateAppShortcutParameters()
                }
        }
    }
}
