#if os(macOS)
import AppKit
import AVFoundation
import MirrorCore

/// View-only mirror of an iPhone/iPad captured over USB, with the device's audio played on the Mac.
@MainActor
public final class IOSMirrorController: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate {
    public enum Status: Equatable {
        case idle, starting, live
        case failed(String)
    }

    @Published public private(set) var status: Status = .idle
    @Published public private(set) var isRecording = false

    public let view = IOSPreviewView(frame: .zero)
    private let session = AVCaptureSession()
    private let audioPreview = AVCaptureAudioPreviewOutput()
    private let movieOutput = AVCaptureMovieFileOutput()

    public func start(deviceID: String) {
        status = .starting
        AVCaptureDevice.requestAccess(for: .video) { granted in
            Task { @MainActor in
                guard granted else {
                    self.status = .failed("Camera access is required to read the iPhone's screen. Enable it in System Settings > Privacy & Security > Camera.")
                    return
                }
                self.configure(deviceID: deviceID)
            }
        }
    }

    private func configure(deviceID: String) {
        guard let device = AVCaptureDevice(uniqueID: deviceID) else {
            status = .failed("The device is no longer connected.")
            return
        }
        do {
            let input = try AVCaptureDeviceInput(device: device)
            session.beginConfiguration()
            session.inputs.forEach { session.removeInput($0) }
            session.outputs.forEach { session.removeOutput($0) }
            if session.canAddInput(input) { session.addInput(input) }
            audioPreview.volume = 1.0
            if session.canAddOutput(audioPreview) { session.addOutput(audioPreview) }
            if session.canAddOutput(movieOutput) { session.addOutput(movieOutput) }
            session.commitConfiguration()

            view.attach(session: session)
            let s = session
            DispatchQueue.global(qos: .userInitiated).async { s.startRunning() }
            status = .live
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    public func stop() {
        if movieOutput.isRecording { movieOutput.stopRecording() }
        let s = session
        DispatchQueue.global(qos: .userInitiated).async { if s.isRunning { s.stopRunning() } }
        status = .idle
    }

    // MARK: Recording (M4 starter)

    public func startRecording(to url: URL) {
        guard !movieOutput.isRecording else { return }
        movieOutput.startRecording(to: url, recordingDelegate: self)
        isRecording = true
    }

    public func stopRecording() { if movieOutput.isRecording { movieOutput.stopRecording() } }

    nonisolated public func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                                       from connections: [AVCaptureConnection], error: Error?) {
        Task { @MainActor in self.isRecording = false }
    }
}

public final class IOSPreviewView: NSView {
    private var previewLayer: AVCaptureVideoPreviewLayer?

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.black.cgColor
    }
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func attach(session: AVCaptureSession) {
        previewLayer?.removeFromSuperlayer()
        let p = AVCaptureVideoPreviewLayer(session: session)
        p.videoGravity = .resizeAspect
        p.frame = bounds
        layer?.addSublayer(p)
        previewLayer = p
    }

    public override func layout() {
        super.layout()
        previewLayer?.frame = bounds
    }
}
#endif
