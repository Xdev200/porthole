import XCTest
@testable import MirrorCore

final class AnnexBTests: XCTestCase {
    func testSplitMixedStartCodes() {
        let data: [UInt8] = [0, 0, 0, 1, 0x67, 1, 2, 0, 0, 1, 0x68, 3, 0, 0, 0, 1, 0x65, 9, 9, 9]
        let nals = AnnexB.splitNALUnits(data)
        XCTAssertEqual(nals, [[0x67, 1, 2], [0x68, 3], [0x65, 9, 9, 9]])
    }

    func testParameterSetsAndAVCC() {
        let config: [UInt8] = [0, 0, 0, 1, 0x67, 0xAA, 0, 0, 0, 1, 0x68, 0xBB]
        let ps = AnnexB.parameterSets(in: config)
        XCTAssertEqual(ps?.sps, [0x67, 0xAA])
        XCTAssertEqual(ps?.pps, [0x68, 0xBB])

        let frame: [UInt8] = [0, 0, 0, 1, 0x09, 0xF0, 0, 0, 0, 1, 0x65, 1, 2, 3]
        XCTAssertEqual(AnnexB.toAVCC(frame), [0, 0, 0, 4, 0x65, 1, 2, 3])
    }

    func testNoParameterSets() {
        XCTAssertNil(AnnexB.parameterSets(in: [0, 0, 1, 0x65, 1]))
    }
}
