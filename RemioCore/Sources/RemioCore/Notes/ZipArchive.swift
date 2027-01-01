import Compression
import Foundation

/// The little of ZIP an import needs (D-122): reading an archive and packing files into one, without a dependency.
/// No ZIP64, no encryption: an import is at most 64 MB.
public enum ZipArchive {
    public struct Entry: Hashable, Sendable {
        public var path: String
        public var data: Data
        public init(path: String, data: Data) { self.path = path; self.data = data }
    }
    public enum Failure: Error { case damaged, tooLarge }

    // MARK: writing

    public static func pack(_ entries: [Entry]) -> Data {
        var out = Data(), directory = Data()
        for e in entries {
            let name = Data(e.path.utf8), crc = crc32(e.data)
            let packed = (try? (e.data as NSData).compressed(using: .zlib)) as Data? // raw deflate, which is what ZIP holds
            let deflate = packed.map { $0.count < e.data.count } ?? false
            let body = deflate ? packed! : e.data
            var head = Data()
            head.put16(20); head.put16(0x0800) // version, names in UTF-8
            head.put16(deflate ? 8 : 0); head.put16(0); head.put16(0x21) // method, time, date (1980-01-01)
            head.put32(crc); head.put32(UInt32(body.count)); head.put32(UInt32(e.data.count))
            head.put16(UInt16(name.count)); head.put16(0)
            directory.put32(0x0201_4b50); directory.put16(20); directory.append(head)
            directory.put16(0); directory.put16(0); directory.put16(0); directory.put32(0); directory.put32(UInt32(out.count))
            directory.append(name)
            out.put32(0x0403_4b50); out.append(head); out.append(name); out.append(body)
        }
        let start = UInt32(out.count)
        out.append(directory)
        out.put32(0x0605_4b50); out.put16(0); out.put16(0)
        out.put16(UInt16(entries.count)); out.put16(UInt16(entries.count))
        out.put32(UInt32(directory.count)); out.put32(start); out.put16(0)
        return out
    }

    // MARK: reading

    /// The files `want` asks for (by path and size). `limit` is what they may take together once unpacked.
    public static func read(_ data: Data, limit: Int, want: (String, Int) -> Bool = { _, _ in true }) throws -> [Entry] {
        let b = [UInt8](data)
        func u16(_ i: Int) throws -> Int { guard i >= 0, i + 2 <= b.count else { throw Failure.damaged }; return Int(b[i]) | Int(b[i + 1]) << 8 }
        func u32(_ i: Int) throws -> Int { try u16(i) | u16(i + 2) << 16 }
        // the end record is the last thing in the file but for a comment of at most 64 kB
        guard b.count >= 22, let end = stride(from: b.count - 22, through: max(0, b.count - 22 - 65_535), by: -1)
            .first(where: { b[$0] == 0x50 && b[$0 + 1] == 0x4b && b[$0 + 2] == 5 && b[$0 + 3] == 6 }) else { throw Failure.damaged }
        var at = try u32(end + 16), total = 0, out: [Entry] = []
        for _ in 0..<(try u16(end + 10)) {
            guard try u32(at) == 0x0201_4b50 else { throw Failure.damaged }
            let flags = try u16(at + 8), method = try u16(at + 10), packed = try u32(at + 20), size = try u32(at + 24)
            let nameLength = try u16(at + 28), local = try u32(at + 42)
            guard at + 46 + nameLength <= b.count else { throw Failure.damaged }
            let raw = Data(b[(at + 46)..<(at + 46 + nameLength)])
            let path = String(data: raw, encoding: .utf8) ?? String(data: raw, encoding: .isoLatin1) ?? ""
            at += 46 + nameLength + (try u16(at + 30)) + (try u16(at + 32))
            guard !path.hasSuffix("/"), want(path, size) else { continue }
            total += size
            guard total <= limit else { throw Failure.tooLarge }
            guard flags & 1 == 0, try u32(local) == 0x0403_4b50 else { throw Failure.damaged }
            let from = local + 30 + (try u16(local + 26)) + (try u16(local + 28))
            guard from + packed <= b.count else { throw Failure.damaged }
            switch method {
            case 0:
                guard packed == size else { throw Failure.damaged }
                out.append(Entry(path: path, data: Data(b[from..<(from + size)])))
            case 8:
                guard size > 0 else { out.append(Entry(path: path, data: Data())); continue }
                // the buffer is as large as the archive says, so a file that lies about its size cannot fill the memory
                var into = Data(count: size)
                let n = into.withUnsafeMutableBytes { dst in
                    b[from..<(from + packed)].withUnsafeBufferPointer { src in
                        src.isEmpty ? 0 : compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, size, src.baseAddress!, packed, nil, COMPRESSION_ZLIB)
                    }
                }
                guard n == size else { throw Failure.damaged }
                out.append(Entry(path: path, data: into))
            default: throw Failure.damaged
            }
        }
        return out
    }

    private static let table: [UInt32] = (0..<256).map { i in
        (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }

    static func crc32(_ data: Data) -> UInt32 {
        ~data.withUnsafeBytes { bytes in
            table.withUnsafeBufferPointer { t in bytes.reduce(~UInt32(0)) { t[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) } }
        }
    }
}

private extension Data {
    mutating func put16(_ v: UInt16) { append(UInt8(v & 0xFF)); append(UInt8(v >> 8)) }
    mutating func put32(_ v: UInt32) { put16(UInt16(v & 0xFFFF)); put16(UInt16(v >> 16)) }
}
