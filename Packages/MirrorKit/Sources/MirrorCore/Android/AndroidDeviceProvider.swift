import Foundation

/// Polls adb and publishes the list of Android devices (USB and wireless).
public final class AndroidDeviceProvider: @unchecked Sendable {
    private let adb: ADB
    private let interval: TimeInterval

    public init(adb: ADB, pollInterval: TimeInterval = 2) {
        self.adb = adb
        self.interval = pollInterval
    }

    public func snapshot() async throws -> [MirrorDevice] {
        try await adb.devices().map(Self.makeDevice)
    }

    /// Emits a new array whenever the set of devices changes.
    public func updates() -> AsyncStream<[MirrorDevice]> {
        AsyncStream { continuation in
            let task = Task {
                var last: [MirrorDevice]?
                while !Task.isCancelled {
                    if let now = try? await snapshot(), now != last {
                        last = now
                        continuation.yield(now)
                    }
                    try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func makeDevice(_ d: ADBDevice) -> MirrorDevice {
        let state: DeviceState
        switch d.state {
        case "device": state = .ready
        case "unauthorized": state = .unauthorized
        case "offline": state = .offline
        default: state = .other
        }
        return MirrorDevice(id: d.serial,
                            name: d.model ?? d.serial,
                            platform: .android,
                            connection: d.isUSB ? .usb : .wifi,
                            state: state,
                            model: d.model)
    }
}
