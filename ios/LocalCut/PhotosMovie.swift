import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// The system owns the received URL only for the duration of the import closure.
/// Copy once before returning. Only this uniquely owned copy may be moved.
final class PhotosMovie: Transferable, Sendable {
    let url: URL
    let title: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            try PhotosMovie(copying: received.file)
        }
    }

    init(copying source: URL) throws {
        try Task.checkCancellation()
        let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension
        title = source.lastPathComponent
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("lcut-photos-" + UUID().uuidString)
            .appendingPathExtension(ext)
        do {
            let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true, (values.fileSize ?? 0) > 0 else {
                throw StudioError.message("Photos returned an empty or unavailable movie.")
            }
            try FileManager.default.copyItem(at: source, to: url)
            try Task.checkCancellation()
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}
