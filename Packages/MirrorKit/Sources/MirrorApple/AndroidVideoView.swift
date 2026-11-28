#if os(macOS)
import AppKit
import AVFoundation
import MirrorCore

/// Displays the decoded Android stream and turns mouse and keyboard input into scrcpy control messages.
public final class AndroidVideoView: NSView {
    public let displayLayer = AVSampleBufferDisplayLayer()

    /// Size of the device screen in device pixels (from the scrcpy session packet).
    public var videoSize: CGSize = .zero
    /// Sends a control message to the device. Nil = view-only.
    public var sendControl: ((ControlMessage) -> Void)?

    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { true }
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.black.cgColor
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(displayLayer)
    }

    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public override func layout() {
        super.layout()
        displayLayer.frame = bounds
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    public func enqueue(_ sample: CMSampleBuffer) {
        if displayLayer.status == .failed { displayLayer.flush() }
        displayLayer.enqueue(sample)
    }

    public func flush() { displayLayer.flushAndRemoveImage() }

    // MARK: Coordinate mapping

    /// The rectangle the video occupies inside the view (aspect fit).
    private var videoRect: CGRect {
        guard videoSize.width > 0, videoSize.height > 0 else { return bounds }
        return AVMakeRect(aspectRatio: videoSize, insideRect: bounds)
    }

    /// Maps a view point to device pixels. Returns nil outside the video.
    private func devicePoint(for event: NSEvent, clamp: Bool) -> (x: Int32, y: Int32)? {
        guard videoSize.width > 0 else { return nil }
        let p = convert(event.locationInWindow, from: nil)
        let r = videoRect
        var nx = (p.x - r.minX) / r.width
        var ny = (p.y - r.minY) / r.height   // view is flipped: y grows downward, like the device
        if !clamp && (nx < 0 || nx > 1 || ny < 0 || ny > 1) { return nil }
        nx = min(max(nx, 0), 1); ny = min(max(ny, 0), 1)
        return (Int32(nx * (videoSize.width - 1)), Int32(ny * (videoSize.height - 1)))
    }

    private func touch(_ action: AndroidTouchAction, _ event: NSEvent) {
        guard let send = sendControl, let pt = devicePoint(for: event, clamp: action != .down) else { return }
        let down = action != .up
        send(.touch(action: action, pointerId: ControlMessage.mousePointerId,
                    x: pt.x, y: pt.y,
                    screenWidth: UInt16(videoSize.width), screenHeight: UInt16(videoSize.height),
                    pressure: down ? 1 : 0,
                    actionButton: action == .move ? 0 : 1,
                    buttons: down ? 1 : 0))
    }

    public override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self); touch(.down, event) }
    public override func mouseDragged(with event: NSEvent) { touch(.move, event) }
    public override func mouseUp(with event: NSEvent) { touch(.up, event) }

    public override func rightMouseDown(with event: NSEvent) {
        // like scrcpy: right click = Back
        sendControl?(.backOrScreenOn(.down)); sendControl?(.backOrScreenOn(.up))
    }

    public override func scrollWheel(with event: NSEvent) {
        guard let send = sendControl, let pt = devicePoint(for: event, clamp: true) else { return }
        // Trackpads give pixel deltas, wheels give lines. scrcpy expects roughly [-16, 16].
        let scale: CGFloat = event.hasPreciseScrollingDeltas ? 0.1 : 1
        send(.scroll(x: pt.x, y: pt.y,
                     screenWidth: UInt16(videoSize.width), screenHeight: UInt16(videoSize.height),
                     hScroll: Float(event.scrollingDeltaX * scale),
                     vScroll: Float(event.scrollingDeltaY * scale),
                     buttons: 0))
    }

    // MARK: Keyboard

    public override func keyDown(with event: NSEvent) { handleKey(event, action: .down) }
    public override func keyUp(with event: NSEvent) { handleKey(event, action: .up) }

    private func handleKey(_ event: NSEvent, action: AndroidKeyAction) {
        guard let send = sendControl else { return }
        let cmd = event.modifierFlags.contains(.command)

        // Command shortcuts that stay on the Mac (copy/paste sync arrives in a later milestone).
        if cmd { super.keyDown(with: event); return }

        if let code = Self.specialKeys[event.keyCode] {
            send(.keycode(action: action, keycode: code))
            return
        }
        // Printable text goes through text injection (handles layouts and unicode). Only on key down.
        if action == .down, let chars = event.characters, !chars.isEmpty,
           chars.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7f && !(0xF700...0xF8FF).contains($0.value) }) {
            send(.text(chars))
        }
    }

    /// macOS virtual key codes -> Android keycodes.
    private static let specialKeys: [UInt16: UInt32] = [
        36: AndroidKeyCode.enter, 76: AndroidKeyCode.enter,
        51: AndroidKeyCode.delete, 117: AndroidKeyCode.forwardDelete,
        53: AndroidKeyCode.escape, 48: AndroidKeyCode.tab,
        123: AndroidKeyCode.dpadLeft, 124: AndroidKeyCode.dpadRight,
        125: AndroidKeyCode.dpadDown, 126: AndroidKeyCode.dpadUp,
        116: AndroidKeyCode.pageUp, 121: AndroidKeyCode.pageDown,
        115: AndroidKeyCode.moveHome, 119: AndroidKeyCode.moveEnd,
    ]
}
#endif
