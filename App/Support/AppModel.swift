import SwiftUI
import MirrorCore
import MirrorApple

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var androidDevices: [MirrorDevice] = []
    @Published private(set) var iosDevices: [MirrorDevice] = []
    @Published var adbMissing = false

    let adb: ADB?
    let ios = IOSCaptureProvider()

    private var androidTask: Task<Void, Never>?
    private var iosObserver: Task<Void, Never>?

    var devices: [MirrorDevice] { androidDevices + iosDevices }

    /// The scrcpy server jar shipped inside the app bundle (see scripts/fetch-scrcpy-server.sh).
    var serverJar: URL? {
        Bundle.main.url(forResource: ScrcpyVersion.serverFileName, withExtension: nil)
    }

    init() {
        adb = ADB.locate()
        adbMissing = (adb == nil)

        if let adb {
            let provider = AndroidDeviceProvider(adb: adb)
            androidTask = Task { [weak self] in
                for await list in provider.updates() { self?.androidDevices = list }
            }
        }

        ios.start()
        iosObserver = Task { [weak self] in
            guard let self else { return }
            for await list in self.ios.$devices.values { self.iosDevices = list }
        }
    }

    func device(id: String) -> MirrorDevice? { devices.first { $0.id == id } }

    /// Android only: switch a USB device to wireless debugging.
    func switchToWifi(_ device: MirrorDevice) async throws {
        guard let adb else { throw ADBError.notFound }
        _ = try await adb.switchToWifi(usbSerial: device.id)
    }
}
