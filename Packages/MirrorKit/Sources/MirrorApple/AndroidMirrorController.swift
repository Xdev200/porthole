#if os(macOS)
import AppKit
import AVFoundation
import MirrorCore

/// Glue between one `AndroidMirrorSession` and one `AndroidVideoView`.
/// scrcpy callbacks arrive on a background thread; they are funnelled through an AsyncStream so the
/// main actor sees every event in order.
@MainActor
public final class AndroidMirrorController: ObservableObject {
    public enum Status: Equatable {
        case idle, connecting, live
        case stopped(String?)
    }

    @Published public private(set) var status: Status = .idle
    @Published public private(set) var videoSize: CGSize = .zero
    @Published public private(set) var deviceName = ""

    public let view = AndroidVideoView(frame: .zero)
    private var session: AndroidMirrorSession?
    private var consumer: Task<Void, Never>?
    private let factory = H264SampleBufferFactory()

    public init() {}

    public func start(adb: ADB, serial: String, serverJar: URL, options: ScrcpyOptions = ScrcpyOptions()) {
        stop()
        status = .connecting

        let relay = Relay()
        let s = AndroidMirrorSession(adb: adb, serial: serial, serverJar: serverJar, options: options)
        s.delegate = relay
        session = s

        consumer = Task { [weak self] in
            for await item in relay.stream {
                guard let self else { return }
                switch item {
                case .video(let event): self.handle(event)
                case .stopped(let error): self.didStop(error)
                }
            }
        }

        Task {
            do {
                try await s.start()
                deviceName = s.deviceName
                view.sendControl = { [weak s] msg in s?.send(msg) }
                status = .live
            } catch {
                relay.finish()
                status = .stopped(error.localizedDescription)
                session = nil
            }
        }
    }

    public func stop() {
        session?.stop()
        session = nil
        consumer?.cancel()
        consumer = nil
        view.sendControl = nil
        view.flush()
        if case .stopped = status {} else { status = .stopped(nil) }
    }

    // MARK: Buttons shown under the device frame

    public func pressBack() { tap(AndroidKeyCode.back) }
    public func pressHome() { tap(AndroidKeyCode.home) }
    public func pressRecents() { tap(AndroidKeyCode.appSwitch) }
    public func pressPower() { tap(AndroidKeyCode.power) }
    public func volumeUp() { tap(AndroidKeyCode.volumeUp) }
    public func volumeDown() { tap(AndroidKeyCode.volumeDown) }
    public func rotate() { session?.send(.rotateDevice) }
    public func showNotifications() { session?.send(.expandNotificationPanel) }

    private func tap(_ keycode: UInt32) {
        session?.send(.keycode(action: .down, keycode: keycode))
        session?.send(.keycode(action: .up, keycode: keycode))
    }

    // MARK: Event handling (main actor)

    private func handle(_ event: VideoStreamEvent) {
        switch event {
        case let .session(w, h, _):
            videoSize = CGSize(width: w, height: h)
            view.videoSize = videoSize
        case let .config(data):
            factory.updateParameterSets(from: data)
        case let .frame(data, pts, key):
            if key { factory.updateParameterSets(from: data) }   // in-band SPS/PPS, if present
            if let sample = factory.makeSampleBuffer(frame: data, ptsMicros: pts) {
                view.enqueue(sample)
            }
        }
    }

    private func didStop(_ error: Error?) {
        session = nil
        status = .stopped(error?.localizedDescription)
    }

    private enum Item {
        case video(VideoStreamEvent)
        case stopped(Error?)
    }

    private final class Relay: AndroidMirrorDelegate, @unchecked Sendable {
        let stream: AsyncStream<Item>
        private let continuation: AsyncStream<Item>.Continuation

        init() {
            var c: AsyncStream<Item>.Continuation!
            stream = AsyncStream(bufferingPolicy: .unbounded) { c = $0 }
            continuation = c
        }

        func finish() { continuation.finish() }

        func mirror(_ session: AndroidMirrorSession, didReceive event: VideoStreamEvent) {
            continuation.yield(.video(event))
        }

        func mirror(_ session: AndroidMirrorSession, didStopWith error: Error?) {
            continuation.yield(.stopped(error))
            continuation.finish()
        }
    }
}
#endif
