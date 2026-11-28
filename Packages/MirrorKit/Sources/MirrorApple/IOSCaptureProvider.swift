#if os(macOS)
import AVFoundation
import CoreMediaIO
import MirrorCore

/// iPhone and iPad over USB, the way QuickTime's "New Movie Recording" does it:
/// opt in to screen-capture devices in CoreMediaIO, then the device shows up as an external
/// *muxed* AVCaptureDevice (video + audio). View and audio only. There is no public API to control iOS.
@MainActor
public final class IOSCaptureProvider: ObservableObject {
    @Published public private(set) var devices: [MirrorDevice] = []

    private var discovery: AVCaptureDevice.DiscoverySession?
    private var observers: [NSObjectProtocol] = []
    private var started = false

    public init() {}

    public static func allowScreenCaptureDevices() {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowScreenCaptureDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var allow: UInt32 = 1
        CMIOObjectSetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil,
                                  UInt32(MemoryLayout<UInt32>.size), &allow)
    }

    /// Call once at app launch. Devices appear a few seconds after the property is set, and the
    /// DiscoverySession must exist *before* then, or the connect notifications never arrive.
    public func start() {
        guard !started else { return }
        started = true
        Self.allowScreenCaptureDevices()

        let deviceType: AVCaptureDevice.DeviceType
        if #available(macOS 14.0, *) { deviceType = .external } else { deviceType = .externalUnknown }
        let session = AVCaptureDevice.DiscoverySession(deviceTypes: [deviceType], mediaType: .muxed, position: .unspecified)
        discovery = session

        let nc = NotificationCenter.default
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            })
        }
        refresh()
    }

    public func refresh() {
        let found = discovery?.devices ?? []
        devices = found.map {
            MirrorDevice(id: $0.uniqueID, name: $0.localizedName, platform: .iOS,
                         connection: .usb, state: .ready, model: $0.modelID)
        }
    }

    public static func captureDevice(id: String) -> AVCaptureDevice? {
        AVCaptureDevice(uniqueID: id)
    }
}
#endif
