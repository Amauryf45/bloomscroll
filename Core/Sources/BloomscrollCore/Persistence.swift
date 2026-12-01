import Foundation

/// Reads and writes the library as one JSON file. Writes are atomic, and the previous
/// file is kept as a backup so that a bad write never loses the user's progress.
public struct LibraryFile: Sendable {
    public var url: URL

    public init(url: URL) {
        self.url = url
    }

    public var backupURL: URL { url.appendingPathExtension("bak") }

    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// Returns an empty library when no file exists. Falls back to the backup when the main file is unreadable.
    public func load() throws -> Library {
        let manager = FileManager.default
        guard manager.fileExists(atPath: url.path) else {
            if manager.fileExists(atPath: backupURL.path) {
                return try Self.decoder().decode(Library.self, from: Data(contentsOf: backupURL))
            }
            return Library()
        }
        do {
            return try Self.decoder().decode(Library.self, from: Data(contentsOf: url))
        } catch {
            if manager.fileExists(atPath: backupURL.path),
               let backup = try? Self.decoder().decode(Library.self, from: Data(contentsOf: backupURL)) {
                return backup
            }
            throw error
        }
    }

    public func save(_ library: Library) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try Self.encoder().encode(library)
        if manager.fileExists(atPath: url.path) {
            try? manager.removeItem(at: backupURL)
            try? manager.copyItem(at: url, to: backupURL)
        }
        try data.write(to: url, options: .atomic)
    }
}
