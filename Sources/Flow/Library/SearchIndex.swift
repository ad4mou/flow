import Foundation

/// Search over songs and artists, built to forgive how people actually type.
///
/// Each query word is matched against the words of a song's title, artist
/// and album, from strongest to weakest:
/// 1. a word that *starts with* the query word ("les" → "Lesley")
/// 2. the query word anywhere inside a word ("sley" → "Lesley")
/// 3. a near-miss spelling, by edit distance ("leslie" → "Lesley",
///    "neighborhood" → "Neighbourhood")
/// 4. the letters in order ("nbhd" → "Neighbourhood")
///
/// Every query word must match something. Title and artist matches outrank
/// album matches, and favourites/most-played songs win ties. Text is folded,
/// so case and accents never matter ("eclair" finds "Éclair").
struct SearchIndex: Sendable {
    struct ArtistHit: Sendable, Equatable {
        let name: String
        let trackIDs: [String]
        let score: Int
    }

    private struct Entry: Sendable {
        let id: String
        let title: [[UInt8]]
        let artist: [[UInt8]]
        let album: [[UInt8]]
        /// The whole artist field, folded, for an exact-artist bonus.
        let artistKey: String
        let boost: Int
    }

    private struct ArtistEntry: Sendable {
        let name: String
        let words: [[UInt8]]
        var trackIDs: [String]
    }

    private let entries: [Entry]
    private let artists: [ArtistEntry]

    init(tracks: [Track]) {
        entries = tracks.map { track in
            // "(feat. X)" counts as artist text, not title, so "dave" ranks
            // Dave's own songs above ones merely featuring a Dave.
            let title = track.name.replacingOccurrences(of: Self.featPattern, with: " ",
                                                        options: [.regularExpression, .caseInsensitive])
            return Entry(id: track.id,
                         title: Self.words(title),
                         artist: Self.artistNames(of: track).flatMap(Self.words),
                         album: Self.words(track.album),
                         artistKey: Self.fold(track.artist),
                         boost: (track.favorited ? 3 : 0) + min(5, track.playCount / 5))
        }

        // Every individual artist, including featured ones ("A & B", "feat. C").
        var byKey: [String: ArtistEntry] = [:]
        var order: [String] = []
        for track in tracks {
            for name in Self.artistNames(of: track) {
                let key = Self.fold(name)
                if byKey[key] == nil {
                    byKey[key] = ArtistEntry(name: name, words: Self.words(name), trackIDs: [])
                    order.append(key)
                }
                byKey[key]!.trackIDs.append(track.id)
            }
        }
        artists = order.compactMap { byKey[$0] }
    }

    // MARK: Songs

    /// Matching track IDs, best first.
    func search(_ query: String, limit: Int = .max) -> [String] {
        let foldedQuery = Self.fold(query).trimmingCharacters(in: .whitespaces)
        var query = Self.words(query)
        // "feat." isn't indexed (see init), so a full title typed with it must still match.
        let withoutFeat = query.filter { !Self.featWords.contains($0) }
        if !withoutFeat.isEmpty { query = withoutFeat }
        guard !query.isEmpty else { return [] }

        var scored: [(id: String, score: Int, order: Int)] = []
        for (order, entry) in entries.enumerated() {
            var total = 0
            var matchedAll = true
            for word in query {
                // Titles get a small edge over artists for the same quality of match.
                let title = Self.score(word, in: entry.title)
                let s = max(title > 0 ? title + 15 : 0,
                            Self.score(word, in: entry.artist),
                            Self.score(word, in: entry.album) / 2)
                if s == 0 { matchedAll = false; break }
                total += s
            }
            if matchedAll {
                let exactArtist = entry.artistKey == foldedQuery ? 40 : 0
                scored.append((entry.id, total + entry.boost + exactArtist, order))
            }
        }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.order < $1.order }
        return scored.prefix(limit).map(\.id)
    }

    // MARK: Artists

    /// Artists whose name matches every query word, best first.
    func searchArtists(_ query: String, limit: Int = 5) -> [ArtistHit] {
        let query = Self.words(query)
        guard !query.isEmpty else { return [] }
        let folded = query.map { String(decoding: $0, as: UTF8.self) }.joined(separator: " ")

        var hits: [ArtistHit] = []
        for artist in artists {
            var total = 0
            var matchedAll = true
            for word in query {
                let s = Self.score(word, in: artist.words)
                // Only solid matches for artists: loose ones ("sweater" → "Beach
                // Weather") would crowd the top of the results.
                if s < 30 { matchedAll = false; break }
                total += s
            }
            guard matchedAll else { continue }
            let exact = artist.words.map { String(decoding: $0, as: UTF8.self) }.joined(separator: " ") == folded
            hits.append(ArtistHit(name: artist.name, trackIDs: artist.trackIDs,
                                  score: total + (exact ? 80 : 0) + min(20, artist.trackIDs.count)))
        }
        hits.sort { $0.score != $1.score ? $0.score > $1.score : $0.trackIDs.count > $1.trackIDs.count }
        return Array(hits.prefix(limit))
    }

    /// All songs by (or featuring) an artist, in library order.
    func tracks(byArtist name: String) -> [String] {
        let key = Self.fold(name)
        return artists.first { Self.fold($0.name) == key }?.trackIDs ?? []
    }

    // MARK: Generic

    /// Whether every query word matches `text` (used for playlist names).
    static func matches(_ query: String, _ text: String) -> Bool {
        let query = words(query)
        let haystack = words(text)
        return !query.isEmpty && query.allSatisfy { score($0, in: haystack) > subsequenceScore }
    }

    // MARK: Scoring

    private static let subsequenceScore = 8

    /// Best score of `word` against any of `words`; 0 = no match.
    private static func score(_ word: [UInt8], in words: [[UInt8]]) -> Int {
        var best = 0
        for candidate in words {
            if candidate.starts(with: word) {
                return candidate.count == word.count ? 110 : 100
            }
            if word.count >= 2, contains(candidate, word) { best = max(best, 45) }
        }
        if best > 0 { return best }

        // Near-miss spellings.
        let allowed = word.count >= 7 ? 2 : word.count >= 4 ? (word.count >= 5 ? 2 : 1) : 0
        if allowed > 0 {
            // Typos rarely hit the first letter; requiring it keeps this fast.
            for candidate in words where candidate.first == word.first && abs(candidate.count - word.count) <= allowed + 2 {
                // Compare against the whole word and against a same-length prefix
                // (so "leslie" matches "lesley" and "neighbo" matches "neighbourhood").
                let prefix = Array(candidate.prefix(word.count))
                let distance = min(editDistance(word, candidate), editDistance(word, prefix))
                if distance <= allowed { best = max(best, 40 - distance * 10) }
            }
            for candidate in words where candidate.first == word.first && candidate.count > word.count + allowed + 2 {
                let distance = editDistance(word, Array(candidate.prefix(word.count)))
                if distance <= allowed { best = max(best, 35 - distance * 10) }
            }
        }
        if best > 0 { return best }

        // Letters in order, within the combined words.
        if word.count >= 3 {
            let joined = Array(words.joined(separator: [32]))
            if isSubsequence(word, of: joined) { return subsequenceScore }
        }
        return 0
    }

    private static func contains(_ haystack: [UInt8], _ needle: [UInt8]) -> Bool {
        guard needle.count <= haystack.count else { return false }
        for i in 0...(haystack.count - needle.count) where haystack[i] == needle[0] {
            if haystack[i..<(i + needle.count)].elementsEqual(needle) { return true }
        }
        return false
    }

    private static func isSubsequence(_ needle: [UInt8], of haystack: [UInt8]) -> Bool {
        var i = 0
        for byte in haystack where i < needle.count && byte == needle[i] { i += 1 }
        return i == needle.count
    }

    /// Damerau–Levenshtein (optimal string alignment) distance.
    static func editDistance(_ a: [UInt8], _ b: [UInt8]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var previous2 = [Int](repeating: 0, count: b.count + 1)
        var previous = Array(0...b.count)
        var current = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    current[j] = min(current[j], previous2[j - 2] + 1)
                }
            }
            (previous2, previous, current) = (previous, current, previous2)
        }
        return previous[b.count]
    }

    // MARK: Text

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// Folded words, split on anything that isn't a letter or digit.
    static func words(_ text: String) -> [[UInt8]] {
        fold(text)
            .split { !$0.isLetter && !$0.isNumber }
            .map { Array($0.utf8) }
    }

    private static let featWords: Set<[UInt8]> = [Array("feat".utf8), Array("ft".utf8)]

    /// Matches "(feat. X)" / "[ft. X]" / "(with X)" in a title.
    static let featPattern = #"[\(\[](feat\.?|ft\.?|with) [^\)\]]+[\)\]]"#

    /// Individual artist names for a track: splits "A & B", "A, B", "A x B",
    /// "A feat. B", and picks up "(feat. C)" from the title.
    static func artistNames(of track: Track) -> [String] {
        var raw = [track.artist]
        if !track.albumArtist.isEmpty, track.albumArtist != track.artist,
           !track.albumArtist.localizedCaseInsensitiveContains("various") {
            raw.append(track.albumArtist)
        }
        if let range = track.name.range(of: featPattern, options: [.regularExpression, .caseInsensitive]) {
            raw.append(String(track.name[range].dropFirst().dropLast()))
        }

        var names: [String] = []
        for part in raw {
            let pieces = part.replacingOccurrences(
                of: #"\s*(,|&|\bx\b|\bfeat\.?|\bft\.?|\bwith\b)\s*"#,
                with: "\u{1F}", options: [.regularExpression, .caseInsensitive]
            ).components(separatedBy: "\u{1F}")
            for piece in pieces {
                let name = piece.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty, !names.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                    names.append(name)
                }
            }
        }
        return names
    }
}
