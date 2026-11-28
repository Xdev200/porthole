import Foundation

/// H.264 helpers. scrcpy emits Annex-B (start-code delimited) data; VideoToolbox and
/// AVSampleBufferDisplayLayer want AVCC (4-byte length prefixed) NAL units plus a format description
/// built from the SPS and PPS.
public enum AnnexB {
    /// Splits an Annex-B buffer into NAL units (start codes removed). Handles 3- and 4-byte start codes.
    public static func splitNALUnits(_ data: [UInt8]) -> [[UInt8]] {
        var starts: [(codeStart: Int, payloadStart: Int)] = []
        var i = 0
        let n = data.count
        while i + 3 <= n {
            if data[i] == 0, data[i + 1] == 0 {
                if data[i + 2] == 1 {
                    starts.append((i, i + 3)); i += 3; continue
                }
                if i + 4 <= n, data[i + 2] == 0, data[i + 3] == 1 {
                    starts.append((i, i + 4)); i += 4; continue
                }
            }
            i += 1
        }
        var units: [[UInt8]] = []
        for (idx, s) in starts.enumerated() {
            let end = idx + 1 < starts.count ? starts[idx + 1].codeStart : n
            if s.payloadStart < end { units.append(Array(data[s.payloadStart..<end])) }
        }
        return units
    }

    public enum NALType: UInt8 {
        case slice = 1, idr = 5, sei = 6, sps = 7, pps = 8, aud = 9
    }

    public static func nalType(_ nal: [UInt8]) -> UInt8? { nal.first.map { $0 & 0x1f } }

    /// SPS and PPS from a config packet (or from a key frame that carries them in-band).
    public static func parameterSets(in data: [UInt8]) -> (sps: [UInt8], pps: [UInt8])? {
        var sps: [UInt8]?, pps: [UInt8]?
        for nal in splitNALUnits(data) {
            switch nalType(nal) {
            case NALType.sps.rawValue: sps = nal
            case NALType.pps.rawValue: pps = nal
            default: break
            }
        }
        if let sps, let pps { return (sps, pps) }
        return nil
    }

    /// Converts an Annex-B access unit to AVCC, dropping SPS/PPS/AUD (they live in the format description).
    public static func toAVCC(_ data: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(data.count)
        for nal in splitNALUnits(data) {
            guard let t = nalType(nal), t != NALType.sps.rawValue, t != NALType.pps.rawValue, t != NALType.aud.rawValue else { continue }
            let len = UInt32(nal.count)
            out += [UInt8(len >> 24), UInt8((len >> 16) & 0xff), UInt8((len >> 8) & 0xff), UInt8(len & 0xff)]
            out += nal
        }
        return out
    }
}
