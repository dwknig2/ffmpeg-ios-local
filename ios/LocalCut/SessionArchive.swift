import Foundation
import CryptoKit

/// Append-only STORE ZIP. All member names are app constants or UUIDs.
/// A data descriptor permits a single streaming pass over optional media.
final class SessionArchive {
    struct Entry:Codable {
        let name:String
        let bytes:Int
        let sha256:String
    }
    struct Manifest:Codable {
        let version:Int
        let session:UUID
        let created:Date
        let entries:[Entry]
        let unavailable:[String]
    }
    private let file:FileHandle
    private var directory = Data()
    private(set) var entries = [Entry]()
    private var offset = 0
    private static let table:[UInt32] = (0..<256).map { index in
        var n = UInt32(index)
        for _ in 0..<8 { n = n & 1 == 1 ? (n >> 1) ^ 0xedb88320 : n >> 1 }
        return n
    }
    init(_ url:URL) throws {
        try Data().write(to:url,options:.withoutOverwriting)
        file = try FileHandle(forWritingTo:url)
    }
    private func write(_ data:Data) throws {
        try Task.checkCancellation()
        guard offset + data.count < Int(UInt32.max) else {
            throw StudioError.message("ZIP32 size limit. Export diagnostics without media.")
        }
        try file.write(contentsOf:data)
        offset += data.count
    }
    func add(_ name:String,data:Data) throws {
        var sent = false
        try add(name) { defer { sent = true }; return sent ? nil : data }
    }
    func add(_ name:String,file url:URL) throws {
        let resource = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard resource.isRegularFile == true,resource.isSymbolicLink != true,
              let size = resource.fileSize,size + offset < Int(UInt32.max) else { throw StudioError.message("Unavailable or oversized ZIP member.") }
        let handle = try FileHandle(forReadingFrom:url)
        defer { try? handle.close() }
        try add(name) { try handle.read(upToCount:1_048_576) }
    }
    private func add(_ name:String,read:() throws -> Data?) throws {
        guard !name.contains(".."), !name.hasPrefix("/"), !entries.contains(where:{$0.name == name}),
              name.utf8.count < 256 else { throw StudioError.message("Invalid archive member.") }
        let start = offset
        var common = Data()
        for n:UInt16 in [20,8,0,0,33] { common.le(n) }
        var local = Data()
        local.le(UInt32(0x04034b50))
        local.append(common)
        local.append(Data(repeating:0,count:12))
        local.le(UInt16(name.utf8.count))
        local.le(UInt16(0))
        local.append(contentsOf:name.utf8)
        try write(local)
        let content = offset
        var hash = SHA256()
        var crc = UInt32.max
        while let part = try read(),!part.isEmpty {
            try write(part)
            hash.update(data:part)
            let table = Self.table
            for byte in part { crc = table[Int((crc ^ UInt32(byte)) & 255)] ^ (crc >> 8) }
        }
        let size = offset-content
        var values = Data()
        values.le(~crc)
        values.le(UInt32(size))
        values.le(UInt32(size))
        var descriptor = Data()
        descriptor.le(UInt32(0x08074b50))
        descriptor.append(values)
        try write(descriptor)
        directory.le(UInt32(0x02014b50))
        directory.le(UInt16(20))
        directory.append(common)
        directory.append(values)
        directory.le(UInt16(name.utf8.count))
        directory.append(Data(repeating:0,count:12))
        directory.le(UInt32(start))
        directory.append(contentsOf:name.utf8)
        entries.append(Entry(name:name,bytes:size,sha256:hash.finalize().map { String(format:"%02x",$0) }.joined()))
    }
    func finish(session:UUID,unavailable:[String]) throws {
        let manifest = Manifest(version:1,session:session,created:Date(),entries:entries,unavailable:unavailable)
        try add("manifest.json",data:JSONEncoder().encode(manifest))
        let position = offset
        try write(directory)
        var end = Data()
        end.le(UInt32(0x06054b50))
        end.le(UInt32(0))
        end.le(UInt16(entries.count))
        end.le(UInt16(entries.count))
        end.le(UInt32(directory.count))
        end.le(UInt32(position))
        end.le(UInt16(0))
        try write(end)
        try file.close()
    }
}
private extension Data {
    mutating func le<T:FixedWidthInteger>(_ n:T) {
        var value = n.littleEndian
        Swift.withUnsafeBytes(of:&value) { append(contentsOf:$0) }
    }
}
