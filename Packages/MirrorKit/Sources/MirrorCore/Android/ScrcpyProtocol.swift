import Foundation

/// scrcpy's client/server protocol is INTERNAL and changes between releases. The server jar and
/// the client code here must come from the same version. The wire formats below follow
/// scrcpy v5.0.1's doc/develop.md ("current protocol in scrcpy 4.0") and its control-message unit tests.
public enum ScrcpyVersion {
    public static let server = "5.0.1"
    public static let serverFileName = "scrcpy-server-v5.0.1"
    public static let remoteJarPath = "/data/local/tmp/porthole-scrcpy-server.jar"
}

public enum VideoCodec: UInt32, Sendable {
    case h264 = 0x6832_3634
    case h265 = 0x6832_3635
    case av1  = 0x0061_7631
    case vp8  = 0x0076_7038
    case vp9  = 0x0076_7039
}

// MARK: - Video stream

public enum VideoStreamEvent: Equatable, Sendable {
    /// A new capture session: sent first, and again whenever the device rotates.
    case session(width: Int, height: Int, clientResized: Bool)
    /// Codec configuration (for H.264: Annex-B SPS+PPS).
    case config(data: [UInt8])
    /// A compressed frame (for H.264: Annex-B access unit).
    case frame(data: [UInt8], ptsMicros: UInt64, keyFrame: Bool)
}

/// Incremental parser for the video socket after the preamble (dummy byte, device name, codec id).
///
/// Every record starts with 12 bytes.
/// - MSB of byte 0 set: session packet: `u32 flags | u32 width | u32 height`.
/// - Otherwise a media packet: `u64 (0 C K pts:61) | u32 size | payload`.
public struct VideoPacketParser: Sendable {
    private var buffer: [UInt8] = []
    private var offset = 0
    public static let maxPacketSize = 16 * 1024 * 1024

    public init() {}

    public enum ParseError: Error { case packetTooLarge(Int) }

    public mutating func feed(_ bytes: [UInt8]) throws -> [VideoStreamEvent] {
        buffer += bytes
        var events: [VideoStreamEvent] = []
        while buffer.count - offset >= 12 {
            let h = offset
            if buffer[h] & 0x80 != 0 {
                let flags = Self.u32(buffer, h)
                let width = Int(Self.u32(buffer, h + 4))
                let height = Int(Self.u32(buffer, h + 8))
                events.append(.session(width: width, height: height, clientResized: flags & 1 != 0))
                offset += 12
                continue
            }
            let ptsAndFlags = Self.u64(buffer, h)
            let size = Int(Self.u32(buffer, h + 8))
            if size > Self.maxPacketSize { throw ParseError.packetTooLarge(size) }
            guard buffer.count - offset >= 12 + size else { break }
            let isConfig = ptsAndFlags & (1 << 62) != 0
            let isKey = ptsAndFlags & (1 << 61) != 0
            let pts = ptsAndFlags & ((1 << 61) - 1)
            let payload = Array(buffer[(h + 12)..<(h + 12 + size)])
            events.append(isConfig ? .config(data: payload) : .frame(data: payload, ptsMicros: pts, keyFrame: isKey))
            offset += 12 + size
        }
        if offset > 1 << 20 || offset == buffer.count {
            buffer.removeFirst(offset)
            offset = 0
        }
        return events
    }

    static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        (UInt32(b[i]) << 24) | (UInt32(b[i + 1]) << 16) | (UInt32(b[i + 2]) << 8) | UInt32(b[i + 3])
    }
    static func u64(_ b: [UInt8], _ i: Int) -> UInt64 {
        (UInt64(u32(b, i)) << 32) | UInt64(u32(b, i + 4))
    }
}

// MARK: - Control messages (client -> device)

public enum AndroidKeyAction: UInt8, Sendable { case down = 0, up = 1 }
public enum AndroidTouchAction: UInt8, Sendable { case down = 0, up = 1, move = 2 }

public enum AndroidKeyCode {
    public static let home: UInt32 = 3
    public static let back: UInt32 = 4
    public static let dpadUp: UInt32 = 19
    public static let dpadDown: UInt32 = 20
    public static let dpadLeft: UInt32 = 21
    public static let dpadRight: UInt32 = 22
    public static let volumeUp: UInt32 = 24
    public static let volumeDown: UInt32 = 25
    public static let power: UInt32 = 26
    public static let tab: UInt32 = 61
    public static let space: UInt32 = 62
    public static let enter: UInt32 = 66
    public static let delete: UInt32 = 67
    public static let pageUp: UInt32 = 92
    public static let pageDown: UInt32 = 93
    public static let escape: UInt32 = 111
    public static let forwardDelete: UInt32 = 112
    public static let moveHome: UInt32 = 122
    public static let moveEnd: UInt32 = 123
    public static let appSwitch: UInt32 = 187   // "Recents"
}

public enum ControlMessage: Equatable, Sendable {
    case keycode(action: AndroidKeyAction, keycode: UInt32, repeatCount: UInt32 = 0, metaState: UInt32 = 0)
    case text(String)
    case touch(action: AndroidTouchAction, pointerId: UInt64, x: Int32, y: Int32,
               screenWidth: UInt16, screenHeight: UInt16, pressure: Float,
               actionButton: UInt32, buttons: UInt32)
    case scroll(x: Int32, y: Int32, screenWidth: UInt16, screenHeight: UInt16,
                hScroll: Float, vScroll: Float, buttons: UInt32)
    case backOrScreenOn(AndroidKeyAction)
    case expandNotificationPanel
    case expandSettingsPanel
    case collapsePanels
    case setDisplayPower(on: Bool)
    case rotateDevice
    case resetVideo

    /// scrcpy uses these ids for the real mouse / a generic finger.
    public static let mousePointerId = UInt64.max
    public static let fingerPointerId = UInt64.max - 1

    public static let maxTextBytes = 300

    public func serialized() -> [UInt8] {
        var out = [UInt8]()
        switch self {
        case let .keycode(action, keycode, rep, meta):
            out.append(0); out.append(action.rawValue)
            out += Self.be32(keycode); out += Self.be32(rep); out += Self.be32(meta)
        case let .text(string):
            out.append(1)
            let bytes = Self.truncatedUTF8(string, max: Self.maxTextBytes)
            out += Self.be32(UInt32(bytes.count)); out += bytes
        case let .touch(action, pointerId, x, y, sw, sh, pressure, actionButton, buttons):
            out.append(2); out.append(action.rawValue)
            out += Self.be64(pointerId)
            out += Self.be32(UInt32(bitPattern: x)); out += Self.be32(UInt32(bitPattern: y))
            out += Self.be16(sw); out += Self.be16(sh)
            out += Self.be16(Self.unsignedFixed16(pressure))
            out += Self.be32(actionButton); out += Self.be32(buttons)
        case let .scroll(x, y, sw, sh, h, v, buttons):
            out.append(3)
            out += Self.be32(UInt32(bitPattern: x)); out += Self.be32(UInt32(bitPattern: y))
            out += Self.be16(sw); out += Self.be16(sh)
            out += Self.be16(UInt16(bitPattern: Self.signedFixed16(h / 16)))
            out += Self.be16(UInt16(bitPattern: Self.signedFixed16(v / 16)))
            out += Self.be32(buttons)
        case let .backOrScreenOn(action):
            out.append(4); out.append(action.rawValue)
        case .expandNotificationPanel: out.append(5)
        case .expandSettingsPanel: out.append(6)
        case .collapsePanels: out.append(7)
        case let .setDisplayPower(on):
            out.append(10); out.append(on ? 1 : 0)
        case .rotateDevice: out.append(11)
        case .resetVideo: out.append(17)
        }
        return out
    }

    // MARK: encoding helpers

    static func be16(_ v: UInt16) -> [UInt8] { [UInt8(v >> 8), UInt8(v & 0xff)] }
    static func be32(_ v: UInt32) -> [UInt8] { (0..<4).map { UInt8((v >> UInt32(24 - 8 * $0)) & 0xff) } }
    static func be64(_ v: UInt64) -> [UInt8] { (0..<8).map { UInt8((v >> UInt64(56 - 8 * $0)) & 0xff) } }

    /// float in [0, 1] -> u16 (1.0 -> 0xFFFF)
    static func unsignedFixed16(_ f: Float) -> UInt16 {
        let v = Int(f * 65536)
        return UInt16(clamping: max(0, v))
    }

    /// float in [-1, 1] -> i16 (1.0 -> 0x7FFF, -1.0 -> 0x8000)
    static func signedFixed16(_ f: Float) -> Int16 {
        let v = Int(f * 32768)
        return Int16(clamping: v)
    }

    static func truncatedUTF8(_ s: String, max: Int) -> [UInt8] {
        var bytes = Array(s.utf8)
        guard bytes.count > max else { return bytes }
        var end = max
        // don't cut in the middle of a multi-byte scalar
        while end > 0 && (bytes[end] & 0xC0) == 0x80 { end -= 1 }
        bytes.removeSubrange(end...)
        return bytes
    }
}
