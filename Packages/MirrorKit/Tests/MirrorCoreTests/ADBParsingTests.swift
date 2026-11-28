import XCTest
@testable import MirrorCore

final class ADBParsingTests: XCTestCase {
    func testDevicesParsing() {
        let out = """
        * daemon not running; starting now at tcp:5037
        * daemon started successfully
        List of devices attached
        R5CT123ABC             device usb:336592896X product:o1s model:SM_G991B device:o1s transport_id:3
        192.168.1.23:5555      device product:panther model:Pixel_7 device:panther transport_id:5
        0123456789ABCDEF       unauthorized usb:1-1 transport_id:7

        """
        let devices = ADB.parseDevices(out)
        XCTAssertEqual(devices.count, 3)
        XCTAssertEqual(devices[0].serial, "R5CT123ABC")
        XCTAssertTrue(devices[0].isUSB)
        XCTAssertEqual(devices[0].model, "SM G991B")
        XCTAssertFalse(devices[1].isUSB)
        XCTAssertEqual(devices[1].model, "Pixel 7")
        XCTAssertEqual(devices[2].state, "unauthorized")

        let mapped = devices.map(AndroidDeviceProvider.makeDevice)
        XCTAssertEqual(mapped[0].state, .ready)
        XCTAssertEqual(mapped[1].connection, .wifi)
        XCTAssertEqual(mapped[2].state, .unauthorized)
        XCTAssertTrue(mapped[0].supportsControl)
    }

    func testParseInet() {
        let out = """
        24: wlan0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc mq state UP group default qlen 3000
            inet 192.168.1.23/24 brd 192.168.1.255 scope global wlan0
               valid_lft forever preferred_lft forever
        """
        XCTAssertEqual(ADB.parseInet(out), "192.168.1.23")
    }
}
