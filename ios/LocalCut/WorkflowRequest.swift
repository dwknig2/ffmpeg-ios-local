import Foundation

/// File transport. Always bind to the current user-selected source, never arbitrary paths.
struct WorkflowRequest: Codable, Identifiable {
    enum Method: String, Codable, CaseIterable {
        case capabilities = "capabilities.list", describe = "operation.describe"
        case inspect = "media.inspect", analyze = "media.analyze"
        case create = "recipe.create", load = "recipe.import", save = "recipe.export"
        case validate = "pipeline.validate", resolve = "pipeline.resolve"
        case preview = "pipeline.preview", compare = "pipeline.compare", execute = "pipeline.execute"
        case status = "job.status", cancel = "job.cancel", result = "job.result"
    }
    let version:Int
    let id:UUID
    let method:Method
    var operation:String?
    var recipe:ProcessingRecipe?
    var target:UUID?

    static func decode(_ data:Data) throws -> Self {
        guard data.count <= 524288 else { throw StudioError.message("Request exceeds 512 KiB.") }
        let value = try JSONDecoder().decode(Self.self,from:data)
        guard value.version == 1 else { throw StudioError.message("Use request version 1.") }
        if value.recipe != nil {
            guard let raw = try JSONSerialization.jsonObject(with:data) as? [String:Any],let nested = raw["recipe"] else {
                throw StudioError.message("Missing recipe object.")
            }
            _ = try ProcessingRecipe.read(JSONSerialization.data(withJSONObject:nested))
            guard [.load,.validate,.resolve,.execute,.preview,.compare].contains(value.method) else {
                throw StudioError.message("Unexpected recipe for this method.")
            }
        }
        if value.method == .load && value.recipe == nil { throw StudioError.message("Missing recipe.") }
        return value
    }
}

struct JobRecord: Codable {
    let version: Int
    let id: UUID
    let requestID: UUID?
    let selection: MediaSelection
    let state: String
    let stage: String
    let progress: Float
    let updated: Date
    let message: String
    let performance: PerformanceSample?
    let outputSHA256: String?
    let requested: ProcessingRecipe?

    static var history: [Self] {
        guard let data = UserDefaults.standard.data(forKey:"LocalCut.jobs.1"),
              let records = try? JSONDecoder().decode([Self].self,from:data) else { return [] }
        return records
    }

    @MainActor
    static func checkpoint(_ renderer:RenderCoordinator,job:RenderJob,requestID:UUID?,state:String) {
        renderer.session?.record("@job "+state,renderer.status,job:job.id)
        let finished = state != "running"
        let record = Self(version:1,id:job.id,requestID:requestID,selection:job.selection,state:state,
            stage:renderer.stage.rawValue,progress:renderer.progress,updated:Date(),message:renderer.status,
            performance:finished ? renderer.lastPerformance : nil,
            outputSHA256:state == "published" ? renderer.completedArtifact?.sha256 : nil,
            requested:job.recipe.requested)
        var items = history.filter { $0.id != job.id }
        items.insert(record,at:0)
        if let data = try? JSONEncoder().encode(Array(items.prefix(12))) {
            UserDefaults.standard.set(data,forKey:"LocalCut.jobs.1")
        }
    }
}
