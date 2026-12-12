import Foundation
import Observation

/// The show list and each show's page (link, tracklist), from the site's data, kept on the
/// phone so the app opens instantly and works offline.
@MainActor
@Observable
final class Catalog {
    private(set) var shows: [Show] = []
    private(set) var loading = false
    private(set) var error: String?
    private(set) var details: [String: ShowDetail] = [:]

    @ObservationIgnored let site: SiteBridge
    @ObservationIgnored let log: TestLog
    @ObservationIgnored private var fetching: Set<String> = []
    @ObservationIgnored private var db: SiteBridge.Database?

    private static var folder: URL? {
        try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    }
    private static var showsFile: URL? { folder?.appendingPathComponent("shows.json") }
    private static var detailsFile: URL? { folder?.appendingPathComponent("show-pages.json") }

    init(site: SiteBridge, log: TestLog) {
        self.site = site
        self.log = log
        if let url = Self.showsFile, let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([Show].self, from: data) { shows = saved }
        if let url = Self.detailsFile, let data = try? Data(contentsOf: url),
           let saved = try? JSONDecoder().decode([String: ShowDetail].self, from: data) { details = saved }
    }

    func show(_ path: String) -> Show? { shows.first { $0.id == path } }

    // MARK: Show list

    /// Loads the newest shows (all of them, a page at a time).
    func refresh() async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }
        var database = await site.database(fresh: false)
        if database == nil { database = await site.database(fresh: true) }
        guard var database else {
            error = shows.isEmpty ? "The show list couldn't be loaded. Check your connection and pull to refresh." : nil
            return
        }
        var all: [Show] = []
        var offset = 0
        var retried = false
        while offset < 3000 {
            guard let text = await site.episodes(database, offset: offset, limit: 500),
                  let data = text.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) else {
                log.add("Show list: no answer from the database")
                break
            }
            guard let rows = json as? [[String: Any]] else {
                let message = (json as? [String: Any])?["error"] as? String ?? "unexpected answer"
                log.add("Show list: \(message)")
                // The saved address may be out of date: look it up again once.
                if !retried, let fresh = await site.database(fresh: true) {
                    retried = true
                    database = fresh
                    continue
                }
                break
            }
            if offset == 0, let first = rows.first {
                log.add("Show fields: \(first.keys.sorted().joined(separator: ", "))")
            }
            all += rows.compactMap(Self.show(from:))
            if rows.count < 500 { break }
            offset += 500
        }
        guard !all.isEmpty else {
            if shows.isEmpty { error = "The show list couldn't be loaded. Pull to refresh to try again." }
            return
        }
        // Keep what show pages already told us (title, cover) when the list lacks it.
        shows = all.map { show in
            var s = show
            if let d = details[s.id] {
                if s.cover.isEmpty { s.cover = d.cover }
                if s.title == "Show" && !d.title.isEmpty { s.title = d.title }
            }
            return s
        }
        log.add("Loaded \(shows.count) shows")
        save(shows, to: Self.showsFile)
    }

    /// Picks the fields by what they hold, so a renamed column doesn't break the list.
    private static func show(from row: [String: Any]) -> Show? {
        guard let id = row["id"] as? String, !id.isEmpty else { return nil }
        let strings = row.compactMapValues { $0 as? String }
        let title = strings["title"] ?? strings["name"] ?? "Show"
        let subtitle = strings["description"] ?? strings["subtitle"] ?? strings["summary"] ?? ""
        let date = String((strings["release_date"] ?? strings["date"] ?? strings["created_at"] ?? "").prefix(10))
        let cover = strings.first { key, value in
            value.hasPrefix("http") && (key.contains("image") || key.contains("cover") || key.contains("artwork") ||
                value.range(of: #"\.(jpe?g|png|webp)(\?|$)"#, options: .regularExpression) != nil)
        }?.value ?? ""
        return Show(id: "/episodes/\(id)", title: title, subtitle: subtitle, date: date, cover: cover)
    }

    func randomShow() -> Show? { shows.randomElement() }

    // MARK: Show pages

    /// The show page (link, tracklist), from the phone if it was read before.
    func detail(for path: String, fresh: Bool = false) async -> ShowDetail? {
        if !fresh, let saved = details[path], !saved.link.isEmpty { return saved }
        guard !fetching.contains(path) else {
            // Another caller is reading it: wait for that.
            for _ in 0..<60 {
                try? await Task.sleep(for: .milliseconds(250))
                if let d = details[path] { return d }
            }
            return nil
        }
        fetching.insert(path)
        defer { fetching.remove(path) }
        guard let page = await site.showPage(path: path) else {
            log.add("Couldn't read the show page \(path)")
            return details[path]
        }
        if page.link.isEmpty { log.add("No SoundCloud link on \(path)") }
        details[path] = page
        if let i = shows.firstIndex(where: { $0.id == path }) {
            if shows[i].cover.isEmpty { shows[i].cover = page.cover }
            if shows[i].title == "Show" && !page.title.isEmpty { shows[i].title = page.title }
        }
        save(details, to: Self.detailsFile)
        return page
    }

    private func save<T: Encodable>(_ value: T, to url: URL?) {
        guard let url, let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
