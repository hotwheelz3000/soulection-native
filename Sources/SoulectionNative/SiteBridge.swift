import Foundation
import SwiftUI
import WebKit

/// Reads the site's data the way a browser does: a hidden web view opens
/// radio.soulection.com once, and small scripts run inside it to find the database address
/// (as 5.3 does), read the show list, and read a show page (SoundCloud link, tracklist).
/// A plain download gets a different page from the site, so everything goes through here.
@MainActor
final class SiteBridge: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    private let log: TestLog
    private var loaded = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var started = false

    static let home = URL(string: "https://radio.soulection.com/")!

    init(log: TestLog) {
        self.log = log
        let config = WKWebViewConfiguration()
        // The site must never play sound here: playback has its own player.
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.allowsInlineMediaPlayback = false
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.isUserInteractionEnabled = false
    }

    // MARK: Page

    private func ensureLoaded() async {
        if loaded { return }
        if !started {
            started = true
            log.add("Opening the site in the background")
            webView.load(URLRequest(url: Self.home))
            // Never wait forever: after 25 seconds, go on with what loaded.
            Task {
                try? await Task.sleep(for: .seconds(25))
                self.finishLoading(reason: "timed out waiting for the site")
            }
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func finishLoading(reason: String?) {
        guard !loaded else { return }
        loaded = true
        if let reason { log.add("Site: \(reason)") }
        let pending = waiters
        waiters = []
        pending.forEach { $0.resume() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        log.add("Site loaded")
        // Give its scripts a moment to load the rest of its code.
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            self.finishLoading(reason: nil)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finishLoading(reason: "failed to load (\(error.localizedDescription))")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finishLoading(reason: "failed to load (\(error.localizedDescription))")
    }

    /// Runs an async script body in the site's page; it returns a string (JSON) or null.
    private func run(_ body: String, _ args: [String: Any] = [:]) async -> String? {
        await ensureLoaded()
        return await withCheckedContinuation { (cont: CheckedContinuation<String?, Never>) in
            // Each script is an async function expression; its promise is the answer.
            webView.callAsyncJavaScript("return " + body, arguments: args, in: nil, in: .defaultClient) { result in
                switch result {
                case .success(let value):
                    cont.resume(returning: value as? String)
                case .failure(let error):
                    MainActor.assumeIsolated { self.log.add("Site script failed: \(error.localizedDescription)") }
                    cont.resume(returning: nil)
                }
            }
        }
    }

    // MARK: Database

    struct Database: Codable, Sendable {
        let base: String
        let key: String
    }

    private static let dbKey = "site-database"

    /// The database address and public read key from the site's code (remembered).
    func database(fresh: Bool) async -> Database? {
        if !fresh, let data = UserDefaults.standard.data(forKey: Self.dbKey),
           let saved = try? JSONDecoder().decode(Database.self, from: data) { return saved }
        let js = #"""
        (async function () {
          const pattern = /"(https:\/\/[a-z0-9]+\.supabase\.co)","(eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)"/;
          const fromTags = Array.from(document.querySelectorAll('script[src]')).map(s => s.src);
          const fromLoads = performance.getEntriesByType('resource').map(e => e.name).filter(n => /\.js(\?|$)/.test(n));
          const urls = Array.from(new Set(fromTags.concat(fromLoads))).filter(u => u.indexOf(location.origin + '/') === 0);
          for (const u of urls) {
            try {
              const code = await (await fetch(u, { credentials: 'same-origin' })).text();
              const m = pattern.exec(code);
              if (m) return JSON.stringify({ base: m[1], key: m[2], searched: urls.length });
            } catch (e) {}
          }
          return JSON.stringify({ searched: urls.length });
        })()
        """#
        guard let text = await run(js), let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            log.add("Database address: no answer from the site")
            return nil
        }
        guard let base = obj["base"] as? String, let key = obj["key"] as? String else {
            log.add("Database address not found in \(obj["searched"] as? Int ?? 0) site scripts")
            return nil
        }
        let db = Database(base: base, key: key)
        if let saved = try? JSONEncoder().encode(db) { UserDefaults.standard.set(saved, forKey: Self.dbKey) }
        log.add("Found the database address")
        return db
    }

    /// Rows of the episodes table, newest first, as JSON text.
    func episodes(_ db: Database, offset: Int, limit: Int) async -> String? {
        let js = #"""
        (async function () {
          const r = await fetch(base + '/rest/v1/episodes?select=*&order=release_date.desc&offset=' + offset + '&limit=' + limit, {
            headers: { apikey: key, Authorization: 'Bearer ' + key }
          });
          if (!r.ok) return JSON.stringify({ error: 'database answered ' + r.status });
          return await r.text();
        })()
        """#
        return await run(js, ["base": db.base, "key": db.key, "offset": offset, "limit": limit])
    }

    // MARK: Show page

    /// A show page's SoundCloud link, title, cover and tracklist (5.3's page reading).
    func showPage(path: String) async -> ShowDetail? {
        let js = #"""
        (async function () {
          function text(el) { return el ? (el.textContent || '').replace(/\s+/g, ' ').trim() : ''; }
          function stamp(s) {
            const m = /^(\d+):(\d{1,2})(?::(\d{1,2}))?$/.exec(s);
            if (!m) return null;
            return m[3] == null ? +m[1] * 60 + +m[2] : +m[1] * 3600 + +m[2] * 60 + +m[3];
          }
          const html = await (await fetch(path, { credentials: 'same-origin' })).text();
          const doc = new DOMParser().parseFromString(html, 'text/html');
          const a = doc.querySelector('a[href*="soundcloud.com/"]');
          const h1 = doc.querySelector('#episode-card-header h1, main h1');
          const sub = doc.querySelector('#episode-card-header p, main h1 + p');
          const img = doc.querySelector('#episode-card-header img');
          const tracks = [];
          doc.querySelectorAll('.col-span-full.grid').forEach(row => {
            const spans = row.querySelectorAll(':scope > span');
            if (spans.length < 3) return;
            const start = stamp(text(spans[0]));
            if (start == null) return;
            let artist = text(row.querySelector('a[href*="/artists/"]')) || text(spans[1]);
            let song = text(row.querySelector('a[href*="/songs/"]')) || text(spans[2]);
            const vo = !song || /^\s*VO\b/i.test(artist);
            if (!song) { song = artist; artist = ''; }
            tracks.push(vo ? { start: start, artist: artist || song, title: '' } : { start: start, artist: artist, title: song });
          });
          tracks.sort((x, y) => x.start - y.start);
          return JSON.stringify({
            link: a ? a.href : '',
            title: text(h1),
            subtitle: text(sub),
            cover: img && img.getAttribute('src') ? new URL(img.getAttribute('src'), location.href).href : '',
            tracks: tracks
          });
        })()
        """#
        guard let text = await run(js, ["path": path]), let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(ShowDetail.self, from: data)
    }
}

/// Puts a web view on screen at 1×1 point, invisible, so iOS keeps it running.
struct TinyWebView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView {
        webView.alpha = 0.02
        return webView
    }

    func updateUIView(_ view: WKWebView, context: Context) {}
}
