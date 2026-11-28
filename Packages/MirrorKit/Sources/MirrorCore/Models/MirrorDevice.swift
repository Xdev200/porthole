import Foundation

public enum DevicePlatform: String, Sendable, Hashable {
    case android
    case iOS      // iPhone and iPad
}

public enum ConnectionKind: String, Sendable, Hashable {
    case usb
    case wifi
}

public enum DeviceState: String, Sendable, Hashable {
    case ready
    case unauthorized   // adb: user has not accepted the "Allow USB debugging" prompt
    case offline
    case other
}

/// One mirrorable device, regardless of platform. `id` is the adb serial (Android)
/// or the AVCaptureDevice.uniqueID (iOS/iPadOS).
public struct MirrorDevice: Identifiable, Hashable, Sendable {
    public let id: String
    public var name: String
    public var platform: DevicePlatform
    public var connection: ConnectionKind
    public var state: DeviceState
    public var model: String?

    public init(id: String, name: String, platform: DevicePlatform,
                connection: ConnectionKind, state: DeviceState = .ready, model: String? = nil) {
        self.id = id
        self.name = name
        self.platform = platform
        self.connection = connection
        self.state = state
        self.model = model
    }

    /// Android: full control via scrcpy. iOS/iPadOS: view and audio only (no public API for control).
    public var supportsControl: Bool { platform == .android }
    public var isMirrorable: Bool { state == .ready }
}
