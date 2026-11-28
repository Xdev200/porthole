import XCTest
@testable import MirrorCore

/// Expected bytes are copied from scrcpy v5.0.1 app/tests/test_control_msg_serialize.c.
final class ControlMessageTests: XCTestCase {
    func testKeycode() {
        let m = ControlMessage.keycode(action: .up, keycode: AndroidKeyCode.enter, repeatCount: 5, metaState: 0x41)
        XCTAssertEqual(m.serialized(), [0, 1, 0, 0, 0, 0x42, 0, 0, 0, 5, 0, 0, 0, 0x41])
    }

    func testTouch() {
        let m = ControlMessage.touch(action: .down, pointerId: 0x1234_5678_8765_4321, x: 100, y: 200,
                                     screenWidth: 1080, screenHeight: 1920, pressure: 1.0,
                                     actionButton: 1, buttons: 1)
        let expected: [UInt8] = [2, 0,
                                 0x12, 0x34, 0x56, 0x78, 0x87, 0x65, 0x43, 0x21,
                                 0, 0, 0, 0x64, 0, 0, 0, 0xc8,
                                 0x04, 0x38, 0x07, 0x80,
                                 0xff, 0xff,
                                 0, 0, 0, 1, 0, 0, 0, 1]
        XCTAssertEqual(m.serialized(), expected)
        XCTAssertEqual(m.serialized().count, 32)
    }

    func testScroll() {
        let m = ControlMessage.scroll(x: 260, y: 1026, screenWidth: 1080, screenHeight: 1920,
                                      hScroll: 16, vScroll: -16, buttons: 1)
        let expected: [UInt8] = [3, 0, 0, 1, 4, 0, 0, 4, 2, 0x04, 0x38, 0x07, 0x80,
                                 0x7f, 0xff, 0x80, 0x00, 0, 0, 0, 1]
        XCTAssertEqual(m.serialized(), expected)
    }

    func testBackOrScreenOn() {
        XCTAssertEqual(ControlMessage.backOrScreenOn(.up).serialized(), [4, 1])
    }

    func testTextTruncatesOnScalarBoundary() {
        let long = String(repeating: "é", count: 200)   // 400 bytes
        let bytes = ControlMessage.text(long).serialized()
        let len = Int(bytes[1]) << 24 | Int(bytes[2]) << 16 | Int(bytes[3]) << 8 | Int(bytes[4])
        XCTAssertEqual(len, 300)
        XCTAssertEqual(bytes.count, 5 + 300)
        XCTAssertNotNil(String(bytes: bytes[5...], encoding: .utf8))
    }

    func testSimplePanels() {
        XCTAssertEqual(ControlMessage.expandNotificationPanel.serialized(), [5])
        XCTAssertEqual(ControlMessage.rotateDevice.serialized(), [11])
        XCTAssertEqual(ControlMessage.setDisplayPower(on: false).serialized(), [10, 0])
    }
}
