import Foundation
import Observation

/// One show from the site's data.
struct Show: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let date: String
    let cover: URL?
    /// The show's SoundCloud page, when the data has it (otherwise read from the show's page).
    var soundCloud: URL?

    var page: URL? { URL(string: "https://radio.soulection.com/episodes/\(id)") }
}

/// Reads the shows from the same read-only database the website reads, using the public read
/// key in the site's own code (found the way the current app finds it, and remembered).
@MainActor
@Observable
final class ShowStore {
    private(set) var shows: [Show] = []
    private(set) var loading = false
    private(set) var error: String?
    @ObservationIgnored let log: TestLog

    private static let site = URL(string: "https://radio.soulection.com/")!
    private static let dbKey = "site-database"

    init(log: TestLog) {
        self.log = log
    }

    // MARK: Shows

    func load() async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }
        do {
            let db = try await database(fresh: false)
            let rows: [[String: Any]]
            do {
                rows = try await episodes(db)
            } catch {
                log.add("Saved database address failed (\(error.localizedDescription)); looking it up again")
                rows = try await episodes(try await database(fresh: true))
            }
            if let first = rows.first {
                log.add("Show fields: \(first.keys.sorted().joined(separator: ", "))")
            }
            shows = rows.compactMap(Self.show(from:))
            let withLink = shows.filter { $0.soundCloud != nil }.count
            log.add("Loaded \(shows.count) shows; \(withLink) have a SoundCloud link in the data")
        } catch {
            self.error = error.localizedDescription
            log.add("Loading shows failed: \(error.localizedDescription)")
        }
    }

    private func episodes(_ db: Database) async throws -> [[String: Any]] {
        var request = URLRequest(url: URL(string: db.base + "/rest/v1/episodes?select=*&order=release_date.desc&limit=200")!)
        request.setValue(db.key, forHTTPHeaderField: "apikey")
        request.setValue("Bearer " + db.key, forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw TestError("database answered \(status)") }
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw TestError("database answer is not a list")
        }
        return rows
    }

    /// Picks the fields by what they hold, since the column names aren't known yet.
    private static func show(from row: [String: Any]) -> Show? {
        guard let id = row["id"] as? String else { return nil }
        let strings = row.compactMapValues { $0 as? String }
        let title = strings["title"] ?? strings["name"] ?? "Show"
        let date = String((strings["release_date"] ?? strings["date"] ?? "").prefix(10))
        let cover = strings
            .first { key, value in
                value.hasPrefix("http") && (key.contains("image") || key.contains("cover") || key.contains("artwork") ||
                    value.range(of: #"\.(jpe?g|png|webp)(\?|$)"#, options: .regularExpression) != nil)
            }
            .flatMap { URL(string: $0.value) }
        let soundCloud = strings.values.first { $0.contains("soundcloud.com") }.flatMap { URL(string: $0) }
        return Show(id: id, title: title, date: date, cover: cover, soundCloud: soundCloud)
    }

    // MARK: SoundCloud link

    /// The show's SoundCloud page: from the data, or read from the show's page on the site.
    func soundCloudLink(for show: Show) async -> URL? {
        if let link = show.soundCloud { return link }
        guard let page = show.page else { return nil }
        do {
            let (data, _) = try await URLSession.shared.data(from: page)
            let html = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\\/", with: "/")
            // A player address carries the track as its url= parameter.
            if let range = html.range(of: #"w\.soundcloud\.com/player/\?url=[^"'&\s<\\]+"#, options: .regularExpression) {
                let raw = String(html[range]).replacingOccurrences(of: "w.soundcloud.com/player/?url=", with: "")
                if let link = raw.removingPercentEncoding.flatMap(URL.init(string:)) {
                    log.add("SoundCloud link from the show's player: \(link.absoluteString)")
                    return link
                }
            }
            if let range = html.range(of: #"https://soundcloud\.com/[A-Za-z0-9_\-]+/[A-Za-z0-9_\-]+"#, options: .regularExpression),
               let link = URL(string: String(html[range]))
            {
                log.add("SoundCloud link from the show's page: \(link.absoluteString)")
                return link
            }
            log.add("No SoundCloud link found on \(page.absoluteString)")
        } catch {
            log.add("Reading the show's page failed: \(error.localizedDescription)")
        }
        return nil
    }

    // MARK: Database address

    private struct Database: Codable {
        let base: String
        let key: String
    }

    private func database(fresh: Bool) async throws -> Database {
        if !fresh, let data = UserDefaults.standard.data(forKey: Self.dbKey),
           let saved = try? JSONDecoder().decode(Database.self, from: data)
        {
            return saved
        }
        let (data, _) = try await URLSession.shared.data(from: Self.site)
        let html = String(decoding: data, as: UTF8.self)
        let scripts = Self.matches(#"src="(/_next/[^"]+\.js)""#, in: html)
        log.add("Looking for the database address in \(scripts.count) site scripts")
        for path in scripts {
            guard let url = URL(string: path, relativeTo: Self.site),
                  let (code, _) = try? await URLSession.shared.data(from: url) else { continue }
            let text = String(decoding: code, as: UTF8.self)
            let found = Self.matches(#""(https://[a-z0-9]+\.supabase\.co)","(eyJ[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+)""#, in: text, groups: 2)
            if found.count == 2 {
                let db = Database(base: found[0], key: found[1])
                if let saved = try? JSONEncoder().encode(db) { UserDefaults.standard.set(saved, forKey: Self.dbKey) }
                log.add("Found the database address")
                return db
            }
        }
        throw TestError("the database address wasn't found in the site's code")
    }

    /// The first match's capture groups (or every first group's match when groups is 1).
    private static func matches(_ pattern: String, in text: String, groups: Int = 1) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        let all = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        if groups == 1 {
            return all.map { ns.substring(with: $0.range(at: 1)) }
        }
        guard let first = all.first else { return [] }
        return (1...groups).map { ns.substring(with: first.range(at: $0)) }
    }
}

struct TestError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
