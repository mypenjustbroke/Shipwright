import Foundation
import Compression

public enum PackError: Error, CustomStringConvertible {
    case notPkg
    case truncated
    case missing(String)
    case inflateFailed(String)

    public var description: String {
        switch self {
        case .notPkg: return "Not an FTL 1.6+ ftl.dat (PKG) file."
        case .truncated: return "ftl.dat is truncated or corrupt."
        case .missing(let p): return "Not found in ftl.dat: \(p)"
        case .inflateFailed(let p): return "Could not decompress \(p)"
        }
    }
}

/// Read-only reader for FTL 1.6+ `ftl.dat` (the "PKG" container).
///
/// Layout (all big-endian):
///   "PKG\n", u16 headerSize, u16 entrySize, u32 entryCount, u32 pathsRegionSize,
///   entries[entryCount] = { u32 hash, u32 (flags << 24 | pathOffset), u32 dataOffset,
///                           u32 dataSize, u32 unpackedSize },
///   paths region (NUL-terminated strings). Flag 1 => zlib-compressed data.
public final class PkgArchive: @unchecked Sendable {
    struct Entry {
        let compressed: Bool
        let offset: Int
        let size: Int
        let unpacked: Int
    }

    private let data: Data
    private let entries: [String: Entry]
    public var paths: [String] { Array(entries.keys) }

    public convenience init(url: URL) throws {
        try self.init(data: Data(contentsOf: url, options: .alwaysMapped))
    }

    public init(data: Data) throws {
        self.data = data
        guard data.count >= 16, data.prefix(4) == Data("PKG\n".utf8) else { throw PackError.notPkg }
        func u16(_ o: Int) -> Int { Int(data[data.startIndex + o]) << 8 | Int(data[data.startIndex + o + 1]) }
        func u32(_ o: Int) -> Int {
            let b = data.startIndex + o
            return Int(data[b]) << 24 | Int(data[b + 1]) << 16 | Int(data[b + 2]) << 8 | Int(data[b + 3])
        }
        let headerSize = u16(4), entrySize = u16(6), count = u32(8), pathsSize = u32(12)
        let pathsStart = headerSize + count * entrySize
        guard data.count >= pathsStart + pathsSize else { throw PackError.truncated }
        var map: [String: Entry] = [:]
        map.reserveCapacity(count)
        for i in 0..<count {
            let o = headerSize + i * entrySize
            let fp = u32(o + 4)
            let pathOff = fp & 0xFFFFFF
            let flags = fp >> 24
            var end = pathsStart + pathOff
            while end < pathsStart + pathsSize, data[data.startIndex + end] != 0 { end += 1 }
            let pathData = data[(data.startIndex + pathsStart + pathOff)..<(data.startIndex + end)]
            guard let path = String(data: pathData, encoding: .utf8) else { continue }
            map[path] = Entry(compressed: flags & 1 != 0, offset: u32(o + 8), size: u32(o + 12), unpacked: u32(o + 16))
        }
        entries = map
    }

    public func contains(_ path: String) -> Bool { entries[path] != nil }

    public func read(_ path: String) throws -> Data {
        guard let e = entries[path] else { throw PackError.missing(path) }
        let start = data.startIndex + e.offset
        guard e.offset + e.size <= data.count else { throw PackError.truncated }
        let raw = data[start..<(start + e.size)]
        if !e.compressed { return Data(raw) }
        guard let out = Inflate.zlib(Data(raw), expectedSize: e.unpacked) else { throw PackError.inflateFailed(path) }
        return out
    }

    public func readString(_ path: String) throws -> String {
        let d = try read(path)
        return String(data: d, encoding: .utf8) ?? String(decoding: d, as: UTF8.self)
    }
}

enum Inflate {
    /// Decode a zlib stream (2-byte header + raw deflate + adler32).
    static func zlib(_ input: Data, expectedSize: Int) -> Data? {
        guard input.count > 2 else { return nil }
        let body = input.dropFirst(2)
        var out = Data(count: max(expectedSize, 1))
        let written = out.withUnsafeMutableBytes { dst -> Int in
            body.withUnsafeBytes { src -> Int in
                compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, expectedSize,
                                          src.bindMemory(to: UInt8.self).baseAddress!, body.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expectedSize else { return nil }
        return out
    }
}
