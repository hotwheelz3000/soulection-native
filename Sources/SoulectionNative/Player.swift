import Foundation
import Observation
import UIKit
import WebKit

/// Plays shows through SoundCloud's official embeddable widget, running in a 1×1 web view
/// kept on screen (fully invisible web views can be paused by iOS), controlled with the
/// widget's own API. On top of that: the current song from the tracklist, previous/next song,
/// History, Continue listening, Mixtape, the sleep timer, lock-screen details and show colors.
@MainActor
@Observable
final class Player {
    private(set) var show: Show?
    private(set) var detail: ShowDetail?
    private(set) var playing = false
    private(set) var ready = false
    private(set) var loading = false
    private(set) var position: Double = 0
    private(set) var duration: Double = 0
    private(set) var colors = ShowColors.standard
    private(set) var mixtape: [Favorite]?
    private(set) var sleepEnds: Date?
    private(set) var sleepMode: SleepMode?
    private(set) var message: String?

    enum SleepMode: Equatable {
        case minutes(Int), endOfSong, endOfShow

        var label: String {
            switch self {
            case .minutes(let m): return "\(m) min"
            case .endOfSong: return "End of song"
            case .endOfShow: return "End of show"
            }
        }
    }

    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored private let bridge: PlayerBridge
    @ObservationIgnored private let catalog: Catalog
    @ObservationIgnored private let library: Library
    @ObservationIgnored private let log: TestLog
    @ObservationIgnored private var playWhenReady = false
    @ObservationIgnored private var startWhenReady: Double = 0
    @ObservationIgnored private var lastTrackIndex: Int?
    @ObservationIgnored private var lastSaved = Date.distantPast
    @ObservationIgnored private var lastMeta = Date.distantPast
    @ObservationIgnored private var mixtapePos = 0
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var colorCache: [String: ShowColors] = [:]
    @ObservationIgnored private var loadToken = 0

    init(catalog: Catalog, library: Library, log: TestLog) {
        self.catalog = catalog
        self.library = library
        self.log = log
        let bridge = PlayerBridge()
        self.bridge = bridge
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(bridge, name: PlayerBridge.name)
        // Inside SoundCloud's player: lock-screen details and previous/next buttons.
        config.userContentController.addUserScript(WKUserScript(source: Self.frameScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.isUserInteractionEnabled = false
        bridge.player = self
    }

    // MARK: Tracklist

    var tracks: [Track] { detail?.tracks ?? [] }

    var trackIndex: Int? {
        guard !tracks.isEmpty else { return nil }
        return tracks.lastIndex { $0.start <= position + 0.5 }
    }

    var currentTrack: Track? { trackIndex.map { tracks[$0] } }

    func favorite(for index: Int) -> Favorite? {
        guard let show, tracks.indices.contains(index), !tracks[index].isVoiceOver else { return nil }
        let t = tracks[index]
        let end = index + 1 < tracks.count ? tracks[index + 1].start : nil
        return Favorite(id: Favorite.makeID(path: show.id, start: t.start), song: t.title, artist: t.artist,
                        show: show.shortName, episodeURL: show.id, cover: show.cover, start: t.start, end: end,
                        favoritedAt: Date.nowMillis)
    }

    var currentFavorite: Favorite? { trackIndex.flatMap(favorite(for:)) }

    // MARK: Playing

    /// Plays a show from `start` seconds (nil: where you left off, or the start).
    func play(_ show: Show, from start: Double? = nil, keepMixtape: Bool = false) {
        if !keepMixtape { mixtape = nil }
        let from = start ?? library.position(for: show.id) ?? 0
        if self.show?.id == show.id, ready {
            seek(to: from)
            if !playing { run("player.play()") }
            return
        }
        loadToken += 1
        let token = loadToken
        self.show = show
        detail = catalog.details[show.id]
        ready = false
        playing = false
        loading = true
        message = nil
        position = from
        duration = 0
        lastTrackIndex = nil
        updateColors(for: show.cover)
        Task {
            guard let page = await catalog.detail(for: show.id), token == loadToken else {
                if token == loadToken { fail("This show couldn't be loaded. Check your connection and try again.") }
                return
            }
            detail = page
            if self.show?.cover.isEmpty == true, !page.cover.isEmpty {
                self.show?.cover = page.cover
                updateColors(for: page.cover)
            }
            guard let link = URL(string: page.link), !page.link.isEmpty else {
                fail("This show has no SoundCloud link on its page.")
                return
            }
            library.rebuildSearch(catalog: catalog)
            load(link, start: from)
        }
    }

    /// Plays a saved song: its show, from the song's start.
    func play(_ fav: Favorite) {
        let show = catalog.show(fav.episodeURL)
            ?? Show(id: fav.episodeURL, title: fav.show, subtitle: "", date: "", cover: fav.cover)
        play(show, from: fav.start, keepMixtape: mixtape != nil)
    }

    func playRandom() {
        guard let show = catalog.randomShow() else { return }
        play(show, from: 0)
    }

    /// Mixtape: your Likes in a shuffled order, one song after another across shows.
    func startMixtape() {
        let songs = library.likes.shuffled()
        guard let first = songs.first else { return }
        mixtape = songs
        mixtapePos = 0
        log.add("Mixtape: \(songs.count) songs")
        play(first)
    }

    func stopMixtape() { mixtape = nil }

    private func nextInMixtape() {
        guard let songs = mixtape, !songs.isEmpty else { return }
        mixtapePos = (mixtapePos + 1) % songs.count
        play(songs[mixtapePos])
    }

    private func fail(_ text: String) {
        loading = false
        message = text
        log.add(text)
    }

    func togglePlay() {
        guard ready else { return }
        run(playing ? "player.pause()" : "player.play()")
    }

    func pause() { if playing { run("player.pause()") } }

    func seek(to seconds: Double) {
        guard ready else { return }
        position = max(0, seconds)
        run("player.seek(\(Int(position * 1000)))")
    }

    func skip(_ seconds: Double) { seek(to: min(max(0, position + seconds), max(duration - 1, 0))) }

    func nextSong() {
        if mixtape != nil { nextInMixtape(); return }
        guard let i = trackIndex else { skip(30); return }
        if let next = tracks.indices.first(where: { $0 > i && !tracks[$0].isVoiceOver }) { seek(to: tracks[next].start) }
    }

    func previousSong() {
        guard let i = trackIndex else { skip(-15); return }
        // More than 5 seconds into a song: back to its start; otherwise the one before.
        if position - tracks[i].start > 5 { seek(to: tracks[i].start); return }
        if let prev = tracks.indices.last(where: { $0 < i && !tracks[$0].isVoiceOver }) { seek(to: tracks[prev].start) }
        else { seek(to: tracks[i].start) }
    }

    // MARK: Sleep timer

    func setSleep(_ mode: SleepMode?) {
        sleepTask?.cancel()
        sleepMode = mode
        sleepEnds = nil
        guard case .minutes(let m) = mode else { return }
        let end = Date().addingTimeInterval(Double(m) * 60)
        sleepEnds = end
        sleepTask = Task {
            try? await Task.sleep(for: .seconds(Double(m) * 60))
            guard !Task.isCancelled else { return }
            self.sleepNow()
        }
    }

    private func sleepNow() {
        pause()
        sleepMode = nil
        sleepEnds = nil
        log.add("Sleep timer: paused")
    }

    // MARK: Widget

    private func load(_ track: URL, start: Double) {
        playWhenReady = true
        startWhenReady = start
        let encoded = track.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width"></head>
        <body style="margin:0;background:transparent">
        <iframe id="sc" width="300" height="166" allow="autoplay" frameborder="no"
          src="https://w.soundcloud.com/player/?url=\(encoded)&auto_play=false&visual=false&show_comments=false"></iframe>
        <script src="https://w.soundcloud.com/player/api.js"></script>
        <script>
        (function () {
          function post(m) { try { webkit.messageHandlers.player.postMessage(m); } catch (e) {} }
          if (!window.SC || !SC.Widget) { post({ ev: 'error', detail: 'the SoundCloud player script did not load' }); return; }
          var frame = document.getElementById('sc');
          var w = SC.Widget(frame);
          var E = SC.Widget.Events;
          w.bind(E.READY, function () {
            post({ ev: 'ready' });
            w.getDuration(function (d) { post({ ev: 'duration', d: d }); });
          });
          w.bind(E.PLAY_PROGRESS, function (e) { post({ ev: 'progress', t: e.currentPosition }); });
          w.bind(E.PLAY, function () { post({ ev: 'play' }); });
          w.bind(E.PAUSE, function () { post({ ev: 'pause' }); });
          w.bind(E.FINISH, function () { post({ ev: 'finish' }); });
          w.bind(E.ERROR, function () { post({ ev: 'error', detail: 'SoundCloud player error' }); });
          window.addEventListener('message', function (e) {
            if (e.source === frame.contentWindow && e.data && e.data.srAction) post({ ev: 'action', action: e.data.srAction });
          });
          window.player = {
            play: function () { w.play(); },
            pause: function () { w.pause(); },
            seek: function (ms) { w.seekTo(ms); },
            meta: function (m) { frame.contentWindow.postMessage({ srMeta: m }, '*'); }
          };
        })();
        </script></body></html>
        """
        log.add("Loading the player for \(show?.shortName ?? "a show")")
        webView.loadHTMLString(html, baseURL: SiteBridge.home)
    }

    private func run(_ js: String) {
        webView.evaluateJavaScript("window.player && \(js)") { [weak self] _, error in
            guard let error else { return }
            MainActor.assumeIsolated { self?.log.add("Player command failed: \(error.localizedDescription)") }
        }
    }

    fileprivate func event(_ body: [String: Any]) {
        guard let ev = body["ev"] as? String else { return }
        switch ev {
        case "ready":
            ready = true
            loading = false
            log.add("Player ready")
            if startWhenReady > 0 { run("player.seek(\(Int(startWhenReady * 1000)))") }
            if playWhenReady {
                playWhenReady = false
                run("player.play()")
            }
        case "duration":
            duration = ((body["d"] as? NSNumber)?.doubleValue ?? 0) / 1000
        case "progress":
            position = ((body["t"] as? NSNumber)?.doubleValue ?? 0) / 1000
            progressed()
        case "play":
            playing = true
            sendMeta()
        case "pause":
            playing = false
            saveContinue()
        case "finish":
            playing = false
            if let show { library.removeContinue(show.id) }
            if sleepMode == .endOfShow { sleepMode = nil; return }
            if mixtape != nil { nextInMixtape() }
        case "action":
            if body["action"] as? String == "next" { nextSong() } else { previousSong() }
        case "error":
            fail("Playback problem: \(body["detail"] as? String ?? "unknown")")
        default:
            break
        }
    }

    /// Every progress tick: song changes (History, lock screen), Mixtape, sleep timer,
    /// Continue listening.
    private func progressed() {
        let index = trackIndex
        if index != lastTrackIndex {
            let previous = lastTrackIndex
            lastTrackIndex = index
            if let previous, previous != index, sleepMode == .endOfSong {
                sleepMode = nil
                pause()
                return
            }
            if playing, let fav = index.flatMap(favorite(for:)) { library.addToHistory(fav) }
            sendMeta()
        }
        if let songs = mixtape, songs.indices.contains(mixtapePos), let end = songs[mixtapePos].end,
           show?.id == songs[mixtapePos].episodeURL, position >= end - 0.5 {
            nextInMixtape()
            return
        }
        if Date().timeIntervalSince(lastSaved) > 15 { saveContinue() }
        if Date().timeIntervalSince(lastMeta) > 20 { sendMeta() }
    }

    private func saveContinue() {
        lastSaved = Date()
        guard let show, duration > 0 else { return }
        library.updateContinue(path: show.id, show: show.shortName, cover: show.cover, t: position, d: duration)
    }

    /// Lock screen: the song, artist and show, with the cover.
    private func sendMeta() {
        lastMeta = Date()
        guard let show else { return }
        let track = currentTrack
        let meta: [String: String] = [
            "title": track.map { $0.isVoiceOver ? $0.artist : $0.title } ?? show.shortName,
            "artist": track.map { $0.isVoiceOver ? "Soulection Radio" : $0.artist } ?? "Soulection Radio",
            "album": show.shortName,
            "artwork": show.cover
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: meta), let json = String(data: data, encoding: .utf8) else { return }
        run("player.meta(\(json))")
    }

    // MARK: Show colors

    private func updateColors(for cover: String) {
        guard !cover.isEmpty, let url = URL(string: cover) else { colors = .standard; return }
        if let cached = colorCache[cover] { colors = cached; return }
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let found = await ShowColors.find(in: data) else { return }
            colorCache[cover] = found
            if self.show?.cover == cover { colors = found }
        }
    }

    // MARK: Inside SoundCloud's player

    private static let frameScript = """
    (function () {
      if (location.hostname !== 'w.soundcloud.com' || window.__srMeta) return;
      window.__srMeta = true;
      var last = null;
      function apply() {
        if (!last || !('mediaSession' in navigator)) return;
        try {
          navigator.mediaSession.metadata = new MediaMetadata({
            title: last.title, artist: last.artist, album: last.album,
            artwork: last.artwork ? [{ src: last.artwork, sizes: '512x512' }] : []
          });
          navigator.mediaSession.setActionHandler('nexttrack', function () { parent.postMessage({ srAction: 'next' }, '*'); });
          navigator.mediaSession.setActionHandler('previoustrack', function () { parent.postMessage({ srAction: 'previous' }, '*'); });
        } catch (e) {}
      }
      window.addEventListener('message', function (e) {
        if (e.data && e.data.srMeta) { last = e.data.srMeta; apply(); }
      });
      // SoundCloud sets its own details when a track loads; ours go back on top.
      setInterval(apply, 5000);
    })();
    """
}

/// Widget events: `webkit.messageHandlers.player.postMessage({ev, ...})`.
@MainActor
private final class PlayerBridge: NSObject, WKScriptMessageHandler {
    static let name = "player"
    weak var player: Player?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any] else { return }
        player?.event(body)
    }
}
