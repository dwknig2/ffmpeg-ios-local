import Foundation
import Observation
import UIKit

@MainActor @Observable
final class DiagnosticSession {
    struct Event:Codable {
        let id:UUID
        let time:Date
        let command,response:String
        let job:UUID?
    }
    let id = UUID()
    let started = Date()
    private(set) var events = [Event]()
    private(set) var dropped = 0
    var measurements:String?
    var measuredSelection:MediaSelection?
    func record(_ command:String,_ response:String,job:UUID? = nil) {
        let summary = response.utf8.count > 65536 ? String(decoding:response.utf8.prefix(65536),as:UTF8.self)+" [truncated]" : response
        events.append(Event(id:UUID(),time:Date(),command:command,response:summary,job:job))
        if events.count > 300 { events.removeFirst(); dropped += 1 }
    }
    var cache:[String:Int] {
        let c = FrameStudy.Cache.shared
        return ["frameEntries":c.entries.count,"hits":c.hits,"misses":c.misses]
    }

    func archive(_ studio:StudioCompositionRoot,includeMedia:Bool) async throws -> URL {
        var files = [String:Data]()
        var missing = [String]()
        func put<T:Encodable>(_ name:String,_ value:T?) throws {
            guard let value else { missing.append(name); return }
            files[name+".json"] = try JSONEncoder().encode(value)
        }
        let p = studio.editProject
        let renderer = studio.renderCoordinator
        let source = studio.libraryStore.sourceDescriptor
        let jobs = JobRecord.history
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        let details = "Local Cut \(version) (\(build)) · \(system)\nSession \(id) since \(started)\n\(events.count) events, \(dropped) older events evicted. \(jobs.count) retained job records across launches.\n\(renderer.status)\n\(studio.playback.route.label)"
        files["summary.txt"] = Data(Self.safe(details).utf8)
        try put("environment",["model":UIDevice.current.model,"OS":system,"build":build,"version":version,
             "processors":MotionMethod.capabilities,"legacyAudit":HEVCQualification.audit,
             "thermal":String(ProcessInfo.processInfo.thermalState.rawValue),"resident":String(PerformanceSample.residentBytes()),
             "inspection":studio.capabilities.status,"render":renderer.status,"session":id.uuidString,"started":started.description])
        try put("events",events)
        try put("display",studio.displayReport)
        try put("cache",cache)
        try put("source",source)
        if let measurements,measuredSelection == studio.libraryStore.currentSelection {
            files["measurements.json"] = Data(measurements.utf8)
        } else { missing.append("current source measurements") }
        try put("requested",p.document())
        try put("undo",p.undoStack)
        do { try put("plan",try ProcessingAPI.plan(p.document(),studio:studio)) }
        catch { try put("conflicts",["reason":error.localizedDescription]); missing.append("current plan") }
        try put("jobs",jobs)
        try put("active",renderer.activeJob)
        try put("performance",renderer.lastPerformance)
        try put("validation",renderer.completedArtifact?.report)
        try put("recheck",renderer.recheck)
        try put("policy",["sample":renderer.sampleValidation,"final":renderer.finalValidation])
        let media = includeMedia ? studio.libraryStore.sourceURL : nil
        if includeMedia && media == nil { throw StudioError.message("Select an original first.") }
        return try await Self.package(id,files,missing,jobs.map(\.id),media,
            source?.video?.width.value ?? 1280,source?.video?.height.value ?? 720)
    }

    nonisolated static func safe(_ text:String) -> String {
        text.replacingOccurrences(of:#"(?i)(?:bearer\s|password|secret|api[_-]?key|token\s*[:=]|authorization|(?:https?|file)://|/(?:private/)?var/mobile/)[^\r\n]*"#,
                                  with:"[redacted]",options:.regularExpression)
    }
    nonisolated static func sanitize(_ data:Data) throws -> Data {
        func clean(_ value:Any) -> Any {
            if let object = value as? [String:Any] {
                var result = [String:Any]()
                for (key,item) in object {
                    if key.range(of:"(?i)password|secret|credential|token|authorization|api[_-]?key",options:.regularExpression) != nil {
                        result[key] = "[redacted]"
                    } else { result[key] = clean(item) }
                }
                return result
            }
            if let array = value as? [Any] { return array.map(clean) }
            if let text = value as? String { return safe(text) }
            return value
        }
        return try JSONSerialization.data(withJSONObject:clean(JSONSerialization.jsonObject(with:data)),options:[.sortedKeys])
    }

    nonisolated static func package(_ id:UUID,_ files:[String:Data],_ absent:[String],_ jobs:[UUID],
                                    _ media:URL?,_ width:Int,_ height:Int) async throws -> URL {
        let fm = FileManager.default
        let target = fm.temporaryDirectory.appendingPathComponent("LocalCut-session-\(UUID()).zip")
        let temp = target.appendingPathExtension("partial")
        defer { try? fm.removeItem(at:temp) }
        var missing = absent
        let zip = try SessionArchive(temp)
        for name in files.keys.sorted() {
            guard let data = files[name] else { continue }
            try zip.add(name,data:name.hasSuffix(".json") ? try sanitize(data) : data)
        }
        try zip.add("registry.json",data:JSONEncoder().encode(RuntimeFilters.all))
        do {
            let info = try await HardwareInventory.inspect(width:width,height:height)
            try zip.add("hardware.json",data:JSONEncoder().encode(info))
        } catch { missing.append("encoder probe · "+error.localizedDescription) }
        let root = fm.urls(for:.documentDirectory,in:.userDomainMask)[0].resolvingSymlinksInPath()
        for job in jobs {
            let key = job.uuidString
            for path in ["Exports/LocalCut-\(key)/provenance.json","Processing Reports/failed-\(key).json","Exports/LocalCut-\(key)/frames.csv"] {
                let url = root.appendingPathComponent(path)
                guard fm.fileExists(atPath:url.path),url.resolvingSymlinksInPath().path == url.path else { continue }
                let name = "jobs/\(key)/"+url.lastPathComponent
                if path.hasSuffix(".csv") { try zip.add(name,file:url) }
                else if let size = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize,size <= 16_777_216,
                        let data = try? sanitize(Data(contentsOf:url)) { try zip.add(name,data:data) }
                else { missing.append(name) }
            }
            if !zip.entries.contains(where:{ $0.name.hasPrefix("jobs/\(key)/") && $0.name.hasSuffix(".json") }) {
                missing.append("report "+key)
            }
        }
        if let media {
            let revision = try RenderJob.Revision(source:media)
            try zip.add("media/original",file:media)
            guard try RenderJob.Revision(source:media) == revision else { throw StudioError.message("Source changed.") }
        } else { missing.append("media excluded") }
        try Task.checkCancellation()
        try zip.finish(session:id,unavailable:missing)
        try fm.moveItem(at:temp,to:target)
        return target
    }
}
