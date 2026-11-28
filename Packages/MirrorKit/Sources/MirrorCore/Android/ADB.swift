import Foundation

public enum ADBError: Error, LocalizedError {
    case notFound
    case commandFailed(args: [String], stderr: String)

    public var errorDescription: String? {
        switch self {
        case .notFound:
            return "adb was not found. Install it with `brew install android-platform-tools` or bundle platform-tools in the app."
        case let .commandFailed(args, stderr):
            return "adb \(args.joined(separator: " ")) failed: \(stderr.trimmingCharacters(in: .whitespacesAndNewlines))"
        }
    }
}

public struct ADBDevice: Hashable, Sendable {
    public let serial: String
    public let state: String          // "device", "unauthorized", "offline", ...
    public let properties: [String: String]   // usb:, product:, model:, device:, transport_id:

    public var isUSB: Bool { properties["usb"] != nil }
    public var model: String? { properties["model"]?.replacingOccurrences(of: "_", with: " ") }
}

/// Thin wrapper over the adb command line tool.
public struct ADB: Sendable {
    public let executable: URL

    public init(executable: URL) { self.executable = executable }

    /// Looks for adb in: $PORTHOLE_ADB, the app bundle (Resources/platform-tools/adb),
    /// Homebrew, and the Android SDK default location.
    public static func locate(bundle: Bundle = .main) -> ADB? {
        var candidates: [String] = []
        if let env = ProcessInfo.processInfo.environment["PORTHOLE_ADB"] { candidates.append(env) }
        if let res = bundle.resourceURL {
            candidates.append(res.appendingPathComponent("platform-tools/adb").path)
        }
        candidates += [
            "/opt/homebrew/bin/adb",
            "/usr/local/bin/adb",
            NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb",
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return ADB(executable: URL(fileURLWithPath: path))
        }
        return nil
    }

    // MARK: Running commands

    @discardableResult
    public func run(_ args: [String], serial: String? = nil, timeout: TimeInterval? = 30) async throws -> String {
        var full: [String] = []
        if let serial { full += ["-s", serial] }
        full += args
        let result = try await ProcessRunner.run(executable, full, timeout: timeout)
        guard result.ok else { throw ADBError.commandFailed(args: full, stderr: result.stderr.isEmpty ? result.stdout : result.stderr) }
        return result.stdout
    }

    public func shell(_ serial: String, _ command: String) async throws -> String {
        try await run(["shell", command], serial: serial)
    }

    // MARK: Devices

    public func devices() async throws -> [ADBDevice] {
        let out = try await run(["devices", "-l"], timeout: 10)
        return Self.parseDevices(out)
    }

    /// Parses `adb devices -l`. Example line:
    /// `R5CT123ABC   device usb:336592896X product:o1s model:SM_G991B device:o1s transport_id:3`
    public static func parseDevices(_ output: String) -> [ADBDevice] {
        var result: [ADBDevice] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("List of devices") || line.hasPrefix("*") { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard parts.count >= 2 else { continue }
            var props: [String: String] = [:]
            for part in parts.dropFirst(2) {
                if let idx = part.firstIndex(of: ":") {
                    props[String(part[..<idx])] = String(part[part.index(after: idx)...])
                }
            }
            result.append(ADBDevice(serial: parts[0], state: parts[1], properties: props))
        }
        return result
    }

    public func getprop(_ serial: String, _ key: String) async throws -> String {
        try await shell(serial, "getprop \(key)").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: File transfer and tunnels

    public func push(_ serial: String, local: URL, remote: String) async throws {
        try await run(["push", local.path, remote], serial: serial, timeout: 60)
    }

    public func forward(_ serial: String, localPort: UInt16, remote: String) async throws {
        try await run(["forward", "tcp:\(localPort)", remote], serial: serial)
    }

    public func removeForward(_ serial: String, localPort: UInt16) async {
        _ = try? await run(["forward", "--remove", "tcp:\(localPort)"], serial: serial)
    }

    // MARK: Wireless debugging

    /// `adb pair host:port code` (Android 11+ "Pair device with pairing code").
    public func pair(hostPort: String, code: String) async throws -> String {
        try await run(["pair", hostPort, code], timeout: 30)
    }

    public func connect(hostPort: String) async throws -> String {
        try await run(["connect", hostPort], timeout: 15)
    }

    public func disconnect(hostPort: String) async {
        _ = try? await run(["disconnect", hostPort], timeout: 10)
    }

    /// Switches a USB-connected device to TCP/IP mode and connects to it over Wi-Fi.
    /// Returns the `ip:port` serial of the new wireless connection.
    public func switchToWifi(usbSerial: String, port: UInt16 = 5555) async throws -> String {
        let ip = try await deviceWifiIP(usbSerial)
        try await run(["tcpip", String(port)], serial: usbSerial)
        try await Task.sleep(nanoseconds: 1_000_000_000)
        let target = "\(ip):\(port)"
        _ = try await connect(hostPort: target)
        return target
    }

    public func deviceWifiIP(_ serial: String) async throws -> String {
        let out = try await shell(serial, "ip -f inet addr show wlan0")
        if let ip = Self.parseInet(out) { return ip }
        throw ADBError.commandFailed(args: ["ip addr show wlan0"], stderr: "Could not read the device's Wi-Fi address. Is it on Wi-Fi?")
    }

    /// Extracts the IPv4 address from `ip -f inet addr show` output (`inet 192.168.1.23/24 ...`).
    public static func parseInet(_ output: String) -> String? {
        for line in output.split(whereSeparator: \.isNewline) {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("inet ") else { continue }
            let rest = t.dropFirst(5)
            if let token = rest.split(separator: " ").first {
                return token.split(separator: "/").first.map(String.init)
            }
        }
        return nil
    }

    /// Raw `adb mdns services` lines, used to discover wireless-debugging endpoints on the LAN.
    public func mdnsServices() async throws -> [String] {
        let out = try await run(["mdns", "services"], timeout: 10)
        return out.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.hasPrefix("List of") }
    }
}
