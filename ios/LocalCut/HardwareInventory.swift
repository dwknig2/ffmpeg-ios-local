import Foundation
import VideoToolbox

struct HardwareInventory: Codable {
    struct Property: Codable {
        let key, type, access: String
        let low, high: Double?
        let allowed, documentation: String?
        let mutability: String
    }
    struct Probe: Codable {
        let codec: String
        let hardwareDecode: Bool
        let status: Int32
        let properties: [Property]
        let experiment: String?
    }
    let motion: String
    let encoders: [String]
    let sessions: [Probe]
    let width, height: Int32
    let purpose: String

    static func inspect(width:Int,height:Int,experiment:[String] = []) async throws -> Self {
        guard (1...8192).contains(width), (1...8192).contains(height) else { throw StudioError.message("Unsupported probe size.") }
        let w = Int32(width), h = Int32(height)
        var list: CFArray?
        let status = VTCopyVideoEncoderList(nil,&list)
        let ids = (list as? [[String:Any]])?.compactMap { $0[kVTVideoEncoderList_EncoderID as String] as? String } ?? []
        var sessions = [Probe]()
        for (name,codec) in [("h264",kCMVideoCodecType_H264),("hevc",kCMVideoCodecType_HEVC)] {
            try Task.checkCancellation()
            let decode = VTIsHardwareDecodeSupported(codec)
            var session:VTCompressionSession?
            let result = VTCompressionSessionCreate(allocator:nil,width:w,height:h,codecType:codec,
                encoderSpecification:nil,imageBufferAttributes:nil,compressedDataAllocator:nil,outputCallback:nil,
                refcon:nil,compressionSessionOut:&session)
            guard let session, result == noErr else {
                sessions.append(Probe(codec:name,hardwareDecode:decode,status:result,properties:[],experiment:nil))
                continue
            }
            defer { VTCompressionSessionInvalidate(session) }
            var raw:CFDictionary?
            let code = VTSessionCopySupportedPropertyDictionary(session,supportedPropertyDictionaryOut:&raw)
            let metadata = raw as? [String:[String:Any]] ?? [:]
            var properties = [Property]()
            var report:String?
            for key in metadata.keys.sorted() {
                guard let entry = metadata[key] else { continue }
                let kind = entry[kVTPropertyTypeKey as String] as? String ?? "unknown"
                let access = entry[kVTPropertyReadWriteStatusKey as String] as? String ?? "unknown"
                let lo = (entry[kVTPropertySupportedValueMinimumKey as String] as? NSNumber)?.doubleValue
                let hi = (entry[kVTPropertySupportedValueMaximumKey as String] as? NSNumber)?.doubleValue
                let writable = access == (kVTPropertyReadWriteStatus_ReadWrite as String)
                properties.append(Property(key:key,type:kind,access:access,low:lo,high:hi,
                    allowed:entry[kVTPropertySupportedValueListKey as String].map { String(describing:$0) },
                    documentation:entry[kVTPropertyDocumentationKey as String] as? String,
                    mutability:writable ? "Preflight probe only. Runtime changes unknown." : "No writable evidence"))
                if experiment.count == 3, experiment[0] == name, experiment[1] == key {
                    guard writable, let n = Double(experiment[2]), n.isFinite, abs(n) <= Double(Int32.max),
                          n >= (lo ?? -Double.infinity), n <= (hi ?? Double.infinity) else {
                        throw StudioError.message("Read-only, untyped or out-of-range VT property " + key)
                    }
                    let value:NSNumber
                    if kind == (kVTPropertyType_Boolean as String), n == 0 || n == 1 { value = NSNumber(value:n == 1) }
                    else if kind == (kVTPropertyType_Number as String) { value = NSNumber(value:n) }
                    else { throw StudioError.message("Only advertised Boolean (0/1) and number keys can be probed.") }
                    let response = VTSessionSetProperty(session,key:key as CFString,value:value)
                    report = "\(name) \(key)=\(n) · OSStatus \(response) · probe only"
                }
            }
            sessions.append(Probe(codec:name,hardwareDecode:decode,status:code,properties:properties,experiment:report))
        }
        if !experiment.isEmpty && !sessions.contains(where:{ $0.experiment != nil }) {
            throw StudioError.message("Unknown session/key. Use hardware, then hardware try h264 AverageBitRate 4000000.")
        }
        return Self(motion:MotionMethod.capabilities,encoders:ids,sessions:sessions,width:w,height:h,
            purpose:"Encoder list status \(status). Disposable sessions. AVAssetWriter selects its own implementation.")
    }
}
