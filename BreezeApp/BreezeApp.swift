import SwiftUI

@main
struct BreezeApp: App {
    @State private var deviceStore = DeviceStore()

    var body: some Scene {
        WindowGroup {
            ContentView(store: deviceStore)
        }
    }
}
