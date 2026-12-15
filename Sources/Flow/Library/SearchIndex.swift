import Foundation

/// Fuzzy search over tracks.
///
/// Every query word must match the track's "title artist album" text, either
/// as a substring (scored higher, especially at a word start or in the title)
/// or as an in-order subsequence of letters ("nbhd" → "neighbourhood").
/// Folding makes it case- and accent-insensitive ("pnl" matches "PNL",
/// "eclair" matches "Éclair").
struct SearchIndex: Sendable {
    private struct Entry: Sendable {
        let id: String
        let title: [UInt8]
        let all: [UInt8]
    }

    private let entries: [Entry]

    init(tracks: [Track]) {
        entries = tracks.map {
            Entry(id: $0.id,
                  title: Array(Self.fold($0.name).utf8),
                  all: Array(Self.fold("\($0.name) \($0.artist) \($0.album)").utf8))
        }
    }

    /// Returns matching track IDs, best first. `limit` caps the result count.
    func search(_ query: String, limit: Int = .max) -> [String] {
        let words = Self.fold(query).split(separator: " ").map { Array($0.utf8) }
        guard !words.isEmpty else { return [] }

        var scored: [(id: String, score: Int, order: Int)] = []
        for (order, entry) in entries.enumerated() {
            var total = 0
            var matchedAll = true
            for word in words {
                let s = Self.score(word, in: entry)
                if s == 0 { matchedAll = false; break }
                total += s
            }
            if matchedAll { scored.append((entry.id, total, order)) }
        }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.order < $1.order }
        return scored.prefix(limit).map(\.id)
    }

    /// Same scoring, applied to arbitrary strings (used for playlist names).
    static func matches(_ query: String, _ text: String) -> Bool {
        let words = fold(query).split(separator: " ").map { Array($0.utf8) }
        let haystack = Array(fold(text).utf8)
        return words.allSatisfy { substringScore($0, in: haystack) > 0 || isSubsequence($0, of: haystack) }
    }

    // MARK: Scoring

    private static func score(_ word: [UInt8], in entry: Entry) -> Int {
        let titleScore = substringScore(word, in: entry.title)
        if titleScore > 0 { return titleScore + 50 }
        let allScore = substringScore(word, in: entry.all)
        if allScore > 0 { return allScore }
        return isSubsequence(word, of: entry.all) ? 5 : 0
    }

    /// 0 = no match; 100 = match at a word start; 40 = match mid-word.
    private static func substringScore(_ needle: [UInt8], in haystack: [UInt8]) -> Int {
        guard needle.count <= haystack.count else { return 0 }
        var best = 0
        var i = 0
        while i + needle.count <= haystack.count {
            if haystack[i] == needle[0] && haystack[i..<(i + needle.count)].elementsEqual(needle) {
                let atWordStart = i == 0 || !isAlphanumeric(haystack[i - 1])
                if atWordStart { return 100 }
                best = 40
            }
            i += 1
        }
        return best
    }

    private static func isSubsequence(_ needle: [UInt8], of haystack: [UInt8]) -> Bool {
        var i = 0
        for byte in haystack where i < needle.count && byte == needle[i] { i += 1 }
        return i == needle.count
    }

    private static func isAlphanumeric(_ byte: UInt8) -> Bool {
        (byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 122) || byte >= 128
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}
