import AppKit
import Observation

/// An artist's photo, observed so avatars update when it arrives.
@MainActor
@Observable
final class ArtistPhoto {
    fileprivate(set) var image: NSImage?
    @ObservationIgnored fileprivate var requested = false
}

/// Real artist photos from Apple Music, cached on disk.
///
/// 1. Apple's public iTunes Search API finds artists with that name.
/// 2. If several share it (there are many "Dave"s), the one whose albums match
///    the albums in your library wins.
/// 3. The photo URL comes from the artist's Apple Music page (`og:image`) and
///    is requested square at 600 px.
///
/// Only artist names and album titles are sent, to Apple. Results (including
/// "no photo found") are cached in `~/Library/Caches/Flow/artists`.
@MainActor
final class ArtistImageStore {
    private var photos: [String: ArtistPhoto] = [:]
    private var queue: [(name: String, albums: [String])] = []
    private var running = 0
    private let maxConcurrent = 3

    private nonisolated static let directory: URL = {
        let url = AppPaths.caches.appendingPathComponent("artists", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    /// The photo for an artist; starts loading it the first time.
    /// `albums` are album titles from the library, used to pick the right artist.
    func photo(for name: String, albums: @autoclosure () -> [String]) -> ArtistPhoto {
        let key = SearchIndex.fold(name)
        let photo = photos[key] ?? {
            let p = ArtistPhoto()
            photos[key] = p
            return p
        }()
        if !photo.requested {
            photo.requested = true
            let file = Self.fileURL(for: key, ext: "jpg")
            if let image = NSImage(contentsOf: file) {
                photo.image = image
            } else if !Self.recentlyMissed(key) {
                queue.append((name, Array(albums().prefix(30))))
                pump()
            }
        }
        return photo
    }

    private func pump() {
        while running < maxConcurrent, let job = queue.popLast() {
            running += 1
            Task {
                let data = await Self.fetchPhoto(artist: job.name, libraryAlbums: job.albums)
                let key = SearchIndex.fold(job.name)
                if let data, let image = NSImage(data: data) {
                    photos[key]?.image = image
                    try? data.write(to: Self.fileURL(for: key, ext: "jpg"), options: .atomic)
                } else {
                    try? Data().write(to: Self.fileURL(for: key, ext: "none"))
                }
                running -= 1
                pump()
            }
        }
    }

    // MARK: Network (off the main actor)

    private struct SearchResponse: Decodable {
        struct Item: Decodable {
            let wrapperType: String?
            let artistName: String?
            let artistId: Int?
            let artistLinkUrl: String?
            let collectionName: String?
        }
        let results: [Item]
    }

    private nonisolated static func fetchPhoto(artist: String, libraryAlbums: [String]) async -> Data? {
        guard let page = await artistPage(for: artist, libraryAlbums: libraryAlbums),
              let html = try? await get(page),
              let imageURL = ogImage(in: String(decoding: html, as: UTF8.self))
        else { return nil }
        return try? await get(imageURL)
    }

    /// The Apple Music page of the best-matching artist.
    private nonisolated static func artistPage(for artist: String, libraryAlbums: [String]) async -> URL? {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [.init(name: "term", value: artist), .init(name: "entity", value: "musicArtist"),
                                 .init(name: "limit", value: "10")]
        guard let data = try? await get(components.url!),
              let response = try? JSONDecoder().decode(SearchResponse.self, from: data) else { return nil }

        let wanted = SearchIndex.fold(artist)
        let candidates = response.results.filter { $0.artistName.map(SearchIndex.fold) == wanted && $0.artistId != nil }
        guard !candidates.isEmpty else { return nil }
        if candidates.count == 1 { return candidates[0].artistLinkUrl.flatMap(URL.init(string:)) }

        // Several artists share the name: count album-title overlaps with the library.
        let ids = candidates.compactMap(\.artistId).map(String.init).joined(separator: ",")
        let albums = libraryAlbums.map { String(SearchIndex.fold($0).prefix(15)) }.filter { !$0.isEmpty }
        var scores: [Int: Int] = [:]
        if let data = try? await get(URL(string: "https://itunes.apple.com/lookup?id=\(ids)&entity=album&limit=200")!),
           let lookup = try? JSONDecoder().decode(SearchResponse.self, from: data) {
            for item in lookup.results where item.wrapperType == "collection" {
                guard let id = item.artistId, let name = item.collectionName.map(SearchIndex.fold) else { continue }
                if albums.contains(where: { name.contains($0) }) { scores[id, default: 0] += 1 }
            }
        }
        let best = candidates.max { scores[$0.artistId!, default: 0] < scores[$1.artistId!, default: 0] }
        return best?.artistLinkUrl.flatMap(URL.init(string:))
    }

    /// Extracts the `og:image` URL and asks for a 600 px square JPEG instead.
    private nonisolated static func ogImage(in html: String) -> URL? {
        guard let range = html.range(of: #"<meta property="og:image" content="[^"]+""#, options: .regularExpression)
        else { return nil }
        let tag = html[range]
        guard let start = tag.range(of: "content=\"")?.upperBound else { return nil }
        var url = String(tag[start...].dropLast())
        // Default artwork (no photo) uses a generic placeholder; skip it.
        guard url.contains("ArtistImages") || url.contains("AMCArtistImages") else { return nil }
        if let sizeRange = url.range(of: #"/\d+x\d+[a-z]*\.(png|jpg|webp)$"#, options: .regularExpression) {
            url.replaceSubrange(sizeRange, with: "/600x600cc.jpg")
        }
        return URL(string: url)
    }

    private nonisolated static func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Mozilla/5.0 (Macintosh)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    // MARK: Disk

    private nonisolated static func fileURL(for key: String, ext: String) -> URL {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in key.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return directory.appendingPathComponent(String(hash, radix: 16) + "." + ext)
    }

    /// "No photo" results are retried after a week.
    private nonisolated static func recentlyMissed(_ key: String) -> Bool {
        let file = fileURL(for: key, ext: "none")
        guard let date = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        else { return false }
        return Date().timeIntervalSince(date) < 7 * 24 * 3600
    }
}
