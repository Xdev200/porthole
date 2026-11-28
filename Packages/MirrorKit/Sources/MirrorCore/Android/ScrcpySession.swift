import Foundation

public struct ScrcpyOptions: Sendable {
    public var maxSize = 1920            // longest edge in pixels; 0 = device resolution
    public var videoBitRate = 8_000_000
    public var maxFPS = 60
    public var control = true
    public var stayAwake = false
    public var showTouches = false
    public init() {}
}

public enum ScrcpyError: Error, LocalizedError {
    case serverJarMissing(String)
    case serverFailed(String)
    case handshakeFailed(String)
    case unsupportedCodec(UInt32)

    public var errorDescription: String? {
        switch self {
        case .serverJarMissing(let p): return "scrcpy server jar not found at \(p). Run scripts/fetch-scrcpy-server.sh."
        case .serverFailed(let log): return "scrcpy server failed to start:\n\(log)"
        case .handshakeFailed(let why): return "Could not connect to the device's scrcpy server: \(why)"
        case .unsupportedCodec(let c): return String(format: "Unsupported video codec 0x%08x", c)
        }
    }
}

public protocol AndroidMirrorDelegate: AnyObject {
    func mirror(_ session: AndroidMirrorSession, didReceive event: VideoStreamEvent)
    func mirror(_ session: AndroidMirrorSession, didStopWith error: Error?)
}

/// One live mirror of one Android device: pushes and launches scrcpy-server through adb,
/// opens the video and control sockets through an `adb forward` tunnel, and parses the stream.
public final class AndroidMirrorSession: @unchecked Sendable {
    public let serial: String
    public private(set) var deviceName = ""
    public private(set) var codec: VideoCodec = .h264
    public weak var delegate: AndroidMirrorDelegate?

    private let adb: ADB
    private let serverJar: URL
    private let options: ScrcpyOptions

    private var serverProcess: LongRunningProcess?
    private var videoSocket: TCPSocket?
    private var controlSocket: TCPSocket?
    private var localPort: UInt16?
    private var stopped = false
    private let stateLock = NSLock()

    public init(adb: ADB, serial: String, serverJar: URL, options: ScrcpyOptions = ScrcpyOptions()) {
        self.adb = adb
        self.serial = serial
        self.serverJar = serverJar
        self.options = options
    }

    // MARK: Lifecycle

    public func start() async throws {
        guard FileManager.default.fileExists(atPath: serverJar.path) else {
            throw ScrcpyError.serverJarMissing(serverJar.path)
        }
        do {
            try await adb.push(serial, local: serverJar, remote: ScrcpyVersion.remoteJarPath)

            guard let port = TCPSocket.freeLoopbackPort() else { throw ScrcpyError.handshakeFailed("no free local port") }
            localPort = port
            let scid = String(format: "%08x", UInt32.random(in: 1..<0x7fff_ffff))
            try await adb.forward(serial, localPort: port, remote: "localabstract:scrcpy_\(scid)")

            let server = LongRunningProcess(executable: adb.executable,
                                            arguments: ["-s", serial, "shell", serverCommand(scid: scid)])
            try server.start()
            serverProcess = server

            try await connectSockets(port: port, server: server)
        } catch {
            teardown()
            throw error
        }
        startReaders()
    }

    public func stop() {
        teardown()
    }

    private func serverCommand(scid: String) -> String {
        var args = [
            "CLASSPATH=\(ScrcpyVersion.remoteJarPath)", "app_process", "/", "com.genymobile.scrcpy.Server",
            ScrcpyVersion.server,           // must match the jar exactly
            "scid=\(scid)",
            "log_level=info",
            "tunnel_forward=true",
            "video=true", "audio=false",
            "control=\(options.control)",
            "video_codec=h264",
            "max_size=\(options.maxSize)",
            "video_bit_rate=\(options.videoBitRate)",
            "max_fps=\(options.maxFPS)",
            "stay_awake=\(options.stayAwake)",
            "show_touches=\(options.showTouches)",
            "cleanup=true",
        ]
        args.removeAll { $0.isEmpty }
        return args.joined(separator: " ")
    }

    /// Opens the video socket (then control), retrying while the server boots.
    /// With adb forward the TCP connect succeeds immediately, so readiness is proven by the dummy byte.
    private func connectSockets(port: UInt16, server: LongRunningProcess) async throws {
        let deadline = Date().addingTimeInterval(10)
        var video: TCPSocket?
        while Date() < deadline {
            if !server.isRunning {
                throw ScrcpyError.serverFailed(server.recentOutput)
            }
            if let s = try? TCPSocket.connect(port: port) {
                s.setReceiveTimeout(2)
                if let dummy = try? s.readExactly(1), dummy.count == 1 {
                    s.setReceiveTimeout(0)
                    video = s
                    break
                }
                s.close()
            }
            try await Task.sleep(nanoseconds: 150_000_000)
        }
        guard let video else { throw ScrcpyError.handshakeFailed("server did not answer. Log:\n\(server.recentOutput)") }
        videoSocket = video

        if options.control {
            controlSocket = try TCPSocket.connect(port: port)
        }

        video.setReceiveTimeout(5)
        let nameBytes = try video.readExactly(64)
        deviceName = String(decoding: nameBytes.prefix { $0 != 0 }, as: UTF8.self)
        let codecBytes = try video.readExactly(4)
        let codecID = VideoPacketParser.u32(codecBytes, 0)
        guard let codec = VideoCodec(rawValue: codecID) else { throw ScrcpyError.unsupportedCodec(codecID) }
        self.codec = codec
        video.setReceiveTimeout(0)
    }

    // MARK: Reader threads

    private func startReaders() {
        guard let video = videoSocket else { return }
        let t = Thread { [weak self] in
            var parser = VideoPacketParser()
            var failure: Error?
            do {
                while true {
                    let chunk = try video.read()
                    if chunk.isEmpty { break }
                    for event in try parser.feed(chunk) {
                        guard let self else { return }
                        self.delegate?.mirror(self, didReceive: event)
                    }
                }
            } catch {
                failure = error
            }
            guard let self else { return }
            let wasStopped = self.isStopped
            self.teardown()
            self.delegate?.mirror(self, didStopWith: wasStopped ? nil : failure)
        }
        t.name = "porthole.scrcpy.video"
        t.qualityOfService = .userInteractive
        t.start()

        if let control = controlSocket {
            // The server may send device messages (clipboard); drain and ignore them in v1.
            let c = Thread {
                while let chunk = try? control.read(), !chunk.isEmpty {}
            }
            c.name = "porthole.scrcpy.control-drain"
            c.start()
        }
    }

    private var isStopped: Bool {
        stateLock.lock(); defer { stateLock.unlock() }
        return stopped
    }

    private func teardown() {
        stateLock.lock()
        let already = stopped
        stopped = true
        stateLock.unlock()
        if already { return }
        videoSocket?.close()
        controlSocket?.close()
        serverProcess?.terminate()
        if let port = localPort {
            let adb = self.adb, serial = self.serial
            Task { await adb.removeForward(serial, localPort: port) }
        }
    }

    // MARK: Control

    /// Sends a control message. Safe to call from any thread; failures are ignored (the video thread reports disconnects).
    public func send(_ message: ControlMessage) {
        try? controlSocket?.writeAll(message.serialized())
    }
}
