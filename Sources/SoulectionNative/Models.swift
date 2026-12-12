import Foundation

// The same records as Soulection Radio 5.3 (same fields and JSON), so 5.3's backup file
// imports as it is, and this app's export opens in 5.3.

/// A song saved from a show's tracklist (Likes), or one you listened to (History).
struct Favorite: Codable, Equatable, Identifiable, Sendable {
    /// Show page path plus start time, e.g. "/episodes/4516fb23-…#366".
    var id: String
    var song: String
    var artist: String
    /// Show name, e.g. "Show #739".
    var show: String
    /// Show page path on radio.soulection.com.
    var episodeURL: String
    var cover: String
    /// Start of the song in the show, in seconds.
    var start: Double
    /// Start of the next song (the end of this one), or nil for the show's last song.
    var end: Double?
    /// When it was saved, in milliseconds since 1970.
    var favoritedAt: Double

    init(id: String, song: String, artist: String, show: String, episodeURL: String,
         cover: String, start: Double, end: Double?, favoritedAt: Double) {
        self.id = id
        self.song = song
        self.artist = artist
        self.show = show
        self.episodeURL = episodeURL
        self.cover = cover
        self.start = start
        self.end = end
        self.favoritedAt = favoritedAt
    }

    /// Lenient: only `id` is required, so an entry with a missing field still imports.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        song = (try? c.decodeIfPresent(String.self, forKey: .song)) ?? ""
        artist = (try? c.decodeIfPresent(String.self, forKey: .artist)) ?? ""
        show = (try? c.decodeIfPresent(String.self, forKey: .show)) ?? ""
        episodeURL = (try? c.decodeIfPresent(String.self, forKey: .episodeURL)) ?? ""
        cover = (try? c.decodeIfPresent(String.self, forKey: .cover)) ?? ""
        start = (try? c.decodeIfPresent(Double.self, forKey: .start)) ?? 0
        end = (try? c.decodeIfPresent(Double.self, forKey: .end)) ?? nil
        favoritedAt = (try? c.decodeIfPresent(Double.self, forKey: .favoritedAt)) ?? Date.nowMillis
    }

    static func makeID(path: String, start: Double) -> String { "\(path)#\(Int(start.rounded()))" }
}

/// A show you were in the middle of (Continue listening).
struct ContinueEntry: Codable, Equatable, Identifiable, Sendable {
    var path: String
    var show: String
    var cover: String
    var t: Double
    var d: Double
    /// When it was last played (milliseconds since 1970).
    var at: Double

    var id: String { path }

    init(path: String, show: String, cover: String, t: Double, d: Double, at: Double) {
        self.path = path
        self.show = show
        self.cover = cover
        self.t = t
        self.d = d
        self.at = at
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        path = try c.decode(String.self, forKey: .path)
        show = (try? c.decodeIfPresent(String.self, forKey: .show)) ?? ""
        cover = (try? c.decodeIfPresent(String.self, forKey: .cover)) ?? ""
        t = (try? c.decodeIfPresent(Double.self, forKey: .t)) ?? 0
        d = (try? c.decodeIfPresent(Double.self, forKey: .d)) ?? 0
        at = (try? c.decodeIfPresent(Double.self, forKey: .at)) ?? 0
    }
}

/// The backup file (same as 5.3's Export).
struct FavoritesBackup: Codable {
    var app = "SoulectionRadio"
    var version = 1
    var exportedAt: Date
    var favorites: [Favorite]
    var history: [Favorite]?
    var continueListening: [ContinueEntry]?
}

/// A show in the list.
struct Show: Identifiable, Equatable, Codable, Sendable {
    /// The show page path, e.g. "/episodes/4516fb23-…".
    var id: String
    var title: String
    var subtitle: String
    var date: String
    var cover: String

    var number: String? {
        guard let range = title.range(of: #"#\s*\d+"#, options: .regularExpression) else { return nil }
        return title[range].filter(\.isNumber)
    }

    /// "Show #752" (what the mini player and Likes show).
    var shortName: String { number.map { "Show #\($0)" } ?? title }
}

/// A song in a show's tracklist.
struct Track: Codable, Equatable, Identifiable, Sendable {
    var start: Double
    var artist: String
    /// Empty for a voice-over ("VO - Joe Kay"): the host talking, not a song.
    var title: String

    var id: Double { start }
    var isVoiceOver: Bool { title.isEmpty }
}

/// What a show page holds beyond the list: its SoundCloud link and tracklist.
struct ShowDetail: Codable, Equatable, Sendable {
    var link: String
    var title: String
    var subtitle: String
    var cover: String
    var tracks: [Track]
}

extension Date {
    static var nowMillis: Double { (Date().timeIntervalSince1970 * 1000).rounded() }
}

func clock(_ seconds: Double) -> String {
    let s = max(0, Int(seconds))
    return s >= 3600
        ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
        : String(format: "%d:%02d", s / 60, s % 60)
}
