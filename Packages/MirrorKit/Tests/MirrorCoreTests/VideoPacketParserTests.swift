import XCTest
@testable import MirrorCore

final class VideoPacketParserTests: XCTestCase {
    private func be32(_ v: UInt32) -> [UInt8] { ControlMessage.be32(v) }
    private func be64(_ v: UInt64) -> [UInt8] { ControlMessage.be64(v) }

    func testSessionConfigAndFrameAcrossSplitChunks() throws {
        var stream: [UInt8] = []
        stream += [0x80, 0, 0, 0] + be32(1080) + be32(2400)                       // session packet
        stream += be64(1 << 62) + be32(3) + [0, 0, 1]                              // config packet
        stream += be64((1 << 61) | 1234) + be32(4) + [9, 8, 7, 6]                  // key frame, pts 1234
        stream += be64(5000) + be32(2) + [1, 2]                                    // delta frame

        var parser = VideoPacketParser()
        var events: [VideoStreamEvent] = []
        // Feed one byte at a time to prove the parser is incremental.
        for b in stream { events += try parser.feed([b]) }

        XCTAssertEqual(events, [
            .session(width: 1080, height: 2400, clientResized: false),
            .config(data: [0, 0, 1]),
            .frame(data: [9, 8, 7, 6], ptsMicros: 1234, keyFrame: true),
            .frame(data: [1, 2], ptsMicros: 5000, keyFrame: false),
        ])
    }

    func testRotationProducesSecondSession() throws {
        var parser = VideoPacketParser()
        let a = try parser.feed([0x80, 0, 0, 1] + be32(1080) + be32(2400) + [0x80, 0, 0, 0] + be32(2400) + be32(1080))
        XCTAssertEqual(a, [.session(width: 1080, height: 2400, clientResized: true),
                           .session(width: 2400, height: 1080, clientResized: false)])
    }

    func testOversizePacketThrows() {
        var parser = VideoPacketParser()
        XCTAssertThrowsError(try parser.feed(be64(0) + be32(0x7fff_ffff)))
    }
}
