import Foundation

/// Minimal ZIP writer (STORE method, no compression) — enough for Slipstream `.ftl` mods.
public struct ZipWriter {
    private var entries: [(name: String, data: Data)] = []

    public init() {}

    public mutating func add(_ name: String, _ data: Data) { entries.append((name, data)) }

    public func build() -> Data {
        var out = Data()
        var central = Data()
        // DOS time/date: 2000-01-01 00:00 (deterministic output)
        let dosTime: UInt16 = 0
        let dosDate: UInt16 = UInt16((2000 - 1980) << 9 | 1 << 5 | 1)
        for (name, data) in entries.sorted(by: { $0.name < $1.name }) {
            let nameBytes = Data(name.utf8)
            let crc = CRC32.checksum(data)
            let offset = UInt32(out.count)
            out.append(le32(0x04034b50)); out.append(le16(20)); out.append(le16(0x0800)); out.append(le16(0))
            out.append(le16(dosTime)); out.append(le16(dosDate))
            out.append(le32(crc)); out.append(le32(UInt32(data.count))); out.append(le32(UInt32(data.count)))
            out.append(le16(UInt16(nameBytes.count))); out.append(le16(0))
            out.append(nameBytes); out.append(data)

            central.append(le32(0x02014b50)); central.append(le16(20)); central.append(le16(20))
            central.append(le16(0x0800)); central.append(le16(0)); central.append(le16(dosTime)); central.append(le16(dosDate))
            central.append(le32(crc)); central.append(le32(UInt32(data.count))); central.append(le32(UInt32(data.count)))
            central.append(le16(UInt16(nameBytes.count))); central.append(le16(0)); central.append(le16(0))
            central.append(le16(0)); central.append(le16(0)); central.append(le32(0)); central.append(le32(offset))
            central.append(nameBytes)
        }
        let cdOffset = UInt32(out.count)
        out.append(central)
        out.append(le32(0x06054b50)); out.append(le16(0)); out.append(le16(0))
        out.append(le16(UInt16(entries.count))); out.append(le16(UInt16(entries.count)))
        out.append(le32(UInt32(central.count))); out.append(le32(cdOffset)); out.append(le16(0))
        return out
    }

    private func le16(_ v: UInt16) -> Data { Data([UInt8(v & 0xFF), UInt8(v >> 8)]) }
    private func le32(_ v: UInt32) -> Data { Data([UInt8(v & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v >> 16 & 0xFF), UInt8(v >> 24)]) }
}

/// Minimal ZIP reader for STORE/DEFLATE entries (used to re-open exported mods in tests).
public enum ZipReader {
    public static func entries(_ zip: Data) -> [String: Data] {
        var result: [String: Data] = [:]
        let b = [UInt8](zip)
        func u16(_ o: Int) -> Int { Int(b[o]) | Int(b[o + 1]) << 8 }
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
        var o = 0
        while o + 30 <= b.count, u32(o) == 0x04034b50 {
            let method = u16(o + 8), csize = u32(o + 18), usize = u32(o + 22)
            let nlen = u16(o + 26), xlen = u16(o + 28)
            let name = String(decoding: b[(o + 30)..<(o + 30 + nlen)], as: UTF8.self)
            let start = o + 30 + nlen + xlen
            let payload = Data(b[start..<(start + csize)])
            if method == 0 { result[name] = payload }
            else if method == 8 {
                var outBuf = Data(count: max(usize, 1))
                let n = outBuf.withUnsafeMutableBytes { dst in
                    payload.withUnsafeBytes { src in
                        compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, usize,
                                                  src.bindMemory(to: UInt8.self).baseAddress!, csize, nil, COMPRESSION_ZLIB)
                    }
                }
                if n == usize { result[name] = outBuf }
            }
            o = start + csize
        }
        return result
    }
}

import Compression

enum CRC32 {
    static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func checksum(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        data.withUnsafeBytes { buf in
            for byte in buf { c = table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        }
        return c ^ 0xFFFFFFFF
    }
}
