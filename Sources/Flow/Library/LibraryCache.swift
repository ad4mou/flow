import Foundation

/// Where Flow keeps its files: `~/Library/Application Support/Flow`.
enum AppPaths {
    static let support: URL = {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Flow", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static let caches: URL = {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Flow", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static let libraryCache = caches.appendingPathComponent("library.json")
    static let settings = support.appendingPathComponent("settings.json")
    static let artwork: URL = {
        let url = caches.appendingPathComponent("artwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
}

/// Persists the last library snapshot so the app opens instantly, before
/// Music.app has answered.
enum LibraryCache {
    static func load() -> LibrarySnapshot? {
        guard let data = try? Data(contentsOf: AppPaths.libraryCache) else { return nil }
        return try? decoder.decode(LibrarySnapshot.self, from: data)
    }

    static func save(_ snapshot: LibrarySnapshot) {
        guard let data = try? encoder.encode(snapshot) else { return }
        try? data.write(to: AppPaths.libraryCache, options: .atomic)
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()
}
