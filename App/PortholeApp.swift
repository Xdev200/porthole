import SwiftUI
import MirrorCore
import MirrorApple

@main
struct PortholeApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        // Hub: the device list.
        WindowGroup("Porthole", id: "hub") {
            DeviceListView()
                .environmentObject(model)
                .frame(minWidth: 420, minHeight: 360)
        }
        .defaultSize(width: 520, height: 520)

        // One window per mirrored device, keyed by device id.
        WindowGroup("Device", id: "mirror", for: String.self) { $deviceID in
            if let deviceID {
                MirrorWindowView(deviceID: deviceID)
                    .environmentObject(model)
            }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 360, height: 780)

        Settings {
            SettingsView().environmentObject(model)
        }
    }
}
