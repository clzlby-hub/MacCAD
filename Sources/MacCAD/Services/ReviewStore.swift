import CryptoKit
import Foundation

final class ReviewStore: @unchecked Sendable {
    static let shared = ReviewStore()

    private let rootDir: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        let dir = appSupport.appendingPathComponent("MacCAD/Reviews", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private func storageURL(for fileURL: URL) -> URL {
        let path = fileURL.standardizedFileURL.path
        let hash = SHA256.hash(data: Data(path.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return rootDir.appendingPathComponent("\(hash).json")
    }

    func load(for fileURL: URL) -> DrawingReviewDocument {
        let url = storageURL(for: fileURL)
        if let data = try? Data(contentsOf: url),
           let doc = try? JSONDecoder().decode(DrawingReviewDocument.self, from: data) {
            return doc
        }
        return DrawingReviewDocument(filePath: fileURL.standardizedFileURL.path)
    }

    func save(_ doc: DrawingReviewDocument, for fileURL: URL) {
        var copy = doc
        copy.filePath = fileURL.standardizedFileURL.path
        copy.updatedAt = Date()
        let url = storageURL(for: fileURL)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(copy) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
