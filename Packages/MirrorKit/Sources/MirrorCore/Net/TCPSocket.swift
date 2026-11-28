import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public enum SocketError: Error, LocalizedError {
    case connectFailed(Int32)
    case closed
    case timedOut
    case io(Int32)

    public var errorDescription: String? {
        switch self {
        case .connectFailed(let e): return "Socket connect failed (errno \(e))"
        case .closed: return "Connection closed"
        case .timedOut: return "Timed out"
        case .io(let e): return "Socket I/O error (errno \(e))"
        }
    }
}

/// Minimal blocking TCP client socket over POSIX. Used for the scrcpy video/control sockets
/// that adb forwards to 127.0.0.1. Reads are meant to run on a dedicated thread.
public final class TCPSocket: @unchecked Sendable {
    private var fd: Int32
    private let lock = NSLock()

    private init(fd: Int32) { self.fd = fd }
    deinit { close() }

    public static func connect(host: String = "127.0.0.1", port: UInt16) throws -> TCPSocket {
        #if canImport(Darwin)
        let sockType = SOCK_STREAM
        #else
        let sockType = Int32(SOCK_STREAM.rawValue)
        #endif
        let fd = socket(AF_INET, sockType, 0)
        guard fd >= 0 else { throw SocketError.connectFailed(errno) }

        #if canImport(Darwin)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif
        var noDelay: Int32 = 1
        setsockopt(fd, Int32(IPPROTO_TCP), TCP_NODELAY, &noDelay, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else {
            Foundation.close(fd)
            throw SocketError.connectFailed(EINVAL)
        }
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Foundation.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard rc == 0 else {
            let e = errno
            Foundation.close(fd)
            throw SocketError.connectFailed(e)
        }
        return TCPSocket(fd: fd)
    }

    /// Receive timeout in seconds (0 = block forever).
    public func setReceiveTimeout(_ seconds: TimeInterval) {
        let micros = Int((seconds - floor(seconds)) * 1_000_000)
        #if canImport(Darwin)
        var tv = timeval(tv_sec: Int(seconds), tv_usec: Int32(micros))
        #else
        var tv = timeval(tv_sec: Int(seconds), tv_usec: micros)
        #endif
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    }

    /// Reads up to `max` bytes. Returns an empty array on EOF.
    public func read(max: Int = 65_536) throws -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: max)
        while true {
            let n = buf.withUnsafeMutableBytes { Foundation.read(fd, $0.baseAddress, max) }
            if n > 0 { return Array(buf[0..<n]) }
            if n == 0 { return [] }
            if errno == EINTR { continue }
            if errno == EAGAIN || errno == EWOULDBLOCK { throw SocketError.timedOut }
            throw SocketError.io(errno)
        }
    }

    public func readExactly(_ count: Int) throws -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(count)
        while out.count < count {
            let chunk = try read(max: count - out.count)
            if chunk.isEmpty { throw SocketError.closed }
            out += chunk
        }
        return out
    }

    public func writeAll(_ bytes: [UInt8]) throws {
        lock.lock(); defer { lock.unlock() }
        var sent = 0
        while sent < bytes.count {
            #if canImport(Darwin)
            let flags: Int32 = 0
            #else
            let flags = Int32(MSG_NOSIGNAL)
            #endif
            let n = bytes.withUnsafeBytes { raw in
                Foundation.send(fd, raw.baseAddress! + sent, bytes.count - sent, flags)
            }
            if n < 0 {
                if errno == EINTR { continue }
                throw SocketError.io(errno)
            }
            sent += n
        }
    }

    /// Unblocks any thread stuck in read() and closes the descriptor.
    public func close() {
        lock.lock(); defer { lock.unlock() }
        if fd >= 0 {
            shutdown(fd, Int32(SHUT_RDWR))
            Foundation.close(fd)
            fd = -1
        }
    }

    /// Finds a free TCP port on loopback by binding port 0.
    public static func freeLoopbackPort() -> UInt16? {
        #if canImport(Darwin)
        let sockType = SOCK_STREAM
        #else
        let sockType = Int32(SOCK_STREAM.rawValue)
        #endif
        let fd = socket(AF_INET, sockType, 0)
        guard fd >= 0 else { return nil }
        defer { Foundation.close(fd) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else { return nil }
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let got = withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
        }
        guard got == 0 else { return nil }
        return UInt16(bigEndian: addr.sin_port)
    }
}
