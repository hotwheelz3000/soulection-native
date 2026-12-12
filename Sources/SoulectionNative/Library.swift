import Foundation
import Observation
#if canImport(AppCore)
import AppCore
#endif

/// Your Likes, History and Continue listening, kept on the phone in 5.3's format, plus the
/// Songs search over every tracklist the app has read (the Rust core's search index).
@MainActor
@Observable
final class Library {
    private(set) var likes: [Favorite] = []      // newest first
    private(set) var history: [Favorite] = []    // newest first
    private(set) var continueListening: [ContinueEntry] = [] // newest first

    static let historyLimit = 300
    static let continueLimit = 6

    @ObservationIgnored private var searchEntries: [String: SongResult] = [:]
    #if canImport(AppCore)
    @ObservationIgnored private var index = SearchIndex()
    #endif

    private static var file: URL? {
        try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("library.json")
    }

    init() {
        if let url = Self.file, let data = try? Data(contentsOf: url), let saved = try? Self.decoder.decode(FavoritesBackup.self, from: data) {
            likes = saved.favorites
            history = saved.history ?? []
            continueListening = saved.continueListening ?? []
        }
    }

    // MARK: Likes

    func isLiked(_ id: String) -> Bool { likes.contains { $0.id == id } }

    func toggleLike(_ fav: Favorite) {
        if let i = likes.firstIndex(where: { $0.id == fav.id }) {
            likes.remove(at: i)
        } else {
            var f = fav
            f.favoritedAt = Date.nowMillis
            likes.insert(f, at: 0)
        }
        save()
    }

    // MARK: History

    func addToHistory(_ fav: Favorite) {
        if history.first?.id == fav.id { return }
        history.removeAll { $0.id == fav.id }
        var f = fav
        f.favoritedAt = Date.nowMillis
        history.insert(f, at: 0)
        if history.count > Self.historyLimit { history.removeLast(history.count - Self.historyLimit) }
        save()
    }

    func clearHistory() {
        history = []
        save()
    }

    // MARK: Continue listening

    func updateContinue(path: String, show: String, cover: String, t: Double, d: Double) {
        continueListening.removeAll { $0.path == path }
        // Near the end: finished, so it leaves the list.
        if d > 0 && d - t < 180 { save(); return }
        guard t > 30 else { save(); return }
        continueListening.insert(ContinueEntry(path: path, show: show, cover: cover, t: t, d: d, at: Date.nowMillis), at: 0)
        if continueListening.count > Self.continueLimit { continueListening.removeLast(continueListening.count - Self.continueLimit) }
        save()
    }

    func position(for path: String) -> Double? { continueListening.first { $0.path == path }?.t }

    func removeContinue(_ path: String) {
        continueListening.removeAll { $0.path == path }
        save()
    }

    // MARK: Backup (5.3's file)

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    /// Adds a backup's Likes, History and Continue listening to what's here (nothing is lost).
    /// Returns how many new Likes and History songs came in.
    func importBackup(_ data: Data) throws -> (likes: Int, history: Int) {
        let backup = try Self.decoder.decode(FavoritesBackup.self, from: data)
        let haveLikes = Set(likes.map(\.id)), haveHistory = Set(history.map(\.id))
        let newLikes = backup.favorites.filter { !haveLikes.contains($0.id) }
        let newHistory = (backup.history ?? []).filter { !haveHistory.contains($0.id) }
        likes = (likes + newLikes).sorted { $0.favoritedAt > $1.favoritedAt }
        history = Array((history + newHistory).sorted { $0.favoritedAt > $1.favoritedAt }.prefix(Self.historyLimit))
        let havePaths = Set(continueListening.map(\.path))
        let more = (backup.continueListening ?? []).filter { !havePaths.contains($0.path) }
        continueListening = Array((continueListening + more).sorted { $0.at > $1.at }.prefix(Self.continueLimit))
        save()
        return (newLikes.count, newHistory.count)
    }

    func backupData() -> Data? {
        try? Self.encoder.encode(FavoritesBackup(exportedAt: Date(), favorites: likes, history: history, continueListening: continueListening))
    }

    private func save() {
        guard let url = Self.file, let data = backupData() else { return }
        try? data.write(to: url, options: .atomic)
    }

    // MARK: Songs search

    struct SongResult: Identifiable, Equatable {
        let id: String
        let song: String
        let artist: String
        let show: String
        let cover: String
        let path: String
        let start: Double
        let end: Double?
    }

    /// Rebuilds the search index from every show page read so far.
    func rebuildSearch(catalog: Catalog) {
        searchEntries = [:]
        #if canImport(AppCore)
        index = SearchIndex()
        #endif
        for (path, detail) in catalog.details {
            let show = catalog.show(path)
            let name = show?.shortName ?? detail.title
            let cover = show?.cover ?? detail.cover
            for (i, track) in detail.tracks.enumerated() where !track.isVoiceOver {
                let end = i + 1 < detail.tracks.count ? detail.tracks[i + 1].start : nil
                let r = SongResult(id: Favorite.makeID(path: path, start: track.start), song: track.title, artist: track.artist,
                                   show: name, cover: cover, path: path, start: track.start, end: end)
                searchEntries[r.id] = r
                #if canImport(AppCore)
                index.add(id: r.id, text: "\(track.artist) \(track.title) \(name)")
                #endif
            }
        }
    }

    var searchedShowCount: Int { Set(searchEntries.values.map(\.path)).count }

    func search(_ query: String) -> [SongResult] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        #if canImport(AppCore)
        return index.search(query: q, limit: 150).compactMap { searchEntries[$0.id] }
        #else
        let words = q.lowercased().split(separator: " ")
        return searchEntries.values
            .filter { r in words.allSatisfy { "\(r.artist) \(r.song) \(r.show)".lowercased().contains($0) } }
            .prefix(150).map { $0 }
        #endif
    }
}
