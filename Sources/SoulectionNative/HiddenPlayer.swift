import Foundation
import Observation
import SwiftUI
import UIKit
import WebKit

/// Plays a show through SoundCloud's official embeddable widget, running in a 1×1 web view
/// that stays on screen (fully invisible web views can be paused by iOS). The app controls it
/// with the widget's own API: play, pause, seek, and progress events.
@MainActor
@Observable
final class HiddenPlayer {
    private(set) var title = ""
    private(set) var playing = false
    private(set) var ready = false
    /// Seconds.
    private(set) var position: Double = 0
    private(set) var duration: Double = 0
    private(set) var loading = false

    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored private let bridge: PlayerBridge
    @ObservationIgnored private let log: TestLog
    @ObservationIgnored private var playWhenReady = false
    @ObservationIgnored private var seekWhenReady: Double?

    init(log: TestLog) {
        self.log = log
        let bridge = PlayerBridge()
        self.bridge = bridge
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(bridge, name: PlayerBridge.name)
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.isUserInteractionEnabled = false
        bridge.player = self
    }

    /// Loads a show's SoundCloud track into the widget and plays it (from `start` seconds).
    func load(_ track: URL, title: String, start: Double = 0) {
        self.title = title
        ready = false
        playing = false
        position = start
        duration = 0
        loading = true
        playWhenReady = true
        seekWhenReady = start > 0 ? start : nil
        let encoded = track.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width"></head>
        <body style="margin:0;background:transparent">
        <iframe id="sc" width="300" height="166" allow="autoplay" frameborder="no"
          src="https://w.soundcloud.com/player/?url=\(encoded)&auto_play=false&visual=false"></iframe>
        <script src="https://w.soundcloud.com/player/api.js"></script>
        <script>
        (function () {
          function post(m) { try { webkit.messageHandlers.player.postMessage(m); } catch (e) {} }
          if (!window.SC || !SC.Widget) { post({ ev: 'error', detail: 'widget script did not load' }); return; }
          var w = SC.Widget(document.getElementById('sc'));
          var E = SC.Widget.Events;
          w.bind(E.READY, function () {
            post({ ev: 'ready' });
            w.getDuration(function (d) { post({ ev: 'duration', d: d }); });
          });
          w.bind(E.PLAY_PROGRESS, function (e) { post({ ev: 'progress', t: e.currentPosition }); });
          w.bind(E.PLAY, function () { post({ ev: 'play' }); });
          w.bind(E.PAUSE, function () { post({ ev: 'pause' }); });
          w.bind(E.FINISH, function () { post({ ev: 'finish' }); });
          w.bind(E.ERROR, function () { post({ ev: 'error', detail: 'widget error' }); });
          window.player = {
            play: function () { w.play(); },
            pause: function () { w.pause(); },
            seek: function (ms) { w.seekTo(ms); }
          };
        })();
        </script></body></html>
        """
        log.add("Loading the player for \(title)")
        webView.loadHTMLString(html, baseURL: URL(string: "https://radio.soulection.com/"))
    }

    func togglePlay() {
        guard ready else { return }
        run(playing ? "player.pause()" : "player.play()")
    }

    func seek(to seconds: Double) {
        guard ready else { return }
        position = seconds
        run("player.seek(\(Int(seconds * 1000)))")
        log.add("Jumped to \(Self.clock(seconds))")
    }

    private func run(_ js: String) {
        webView.evaluateJavaScript("window.player && \(js)") { [weak self] _, error in
            guard let error else { return }
            MainActor.assumeIsolated { self?.log.add("Player command failed: \(error.localizedDescription)") }
        }
    }

    // MARK: Widget events

    fileprivate func event(_ body: [String: Any]) {
        guard let ev = body["ev"] as? String else { return }
        switch ev {
        case "ready":
            ready = true
            loading = false
            log.add("Player ready")
            if let start = seekWhenReady {
                run("player.seek(\(Int(start * 1000)))")
                seekWhenReady = nil
            }
            if playWhenReady {
                playWhenReady = false
                run("player.play()")
            }
        case "duration":
            duration = ((body["d"] as? NSNumber)?.doubleValue ?? 0) / 1000
            log.add("Show length \(Self.clock(duration))")
        case "progress":
            position = ((body["t"] as? NSNumber)?.doubleValue ?? 0) / 1000
        case "play":
            if !playing { log.add("Playing") }
            playing = true
        case "pause":
            if playing { log.add("Paused at \(Self.clock(position))") }
            playing = false
        case "finish":
            playing = false
            log.add("Show finished")
        case "error":
            loading = false
            log.add("Player error: \(body["detail"] as? String ?? "unknown")")
        default:
            break
        }
    }

    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Widget events: `webkit.messageHandlers.player.postMessage({ev, ...})`.
@MainActor
private final class PlayerBridge: NSObject, WKScriptMessageHandler {
    static let name = "player"
    weak var player: HiddenPlayer?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        player?.event(body)
    }
}

/// Puts the player's web view on screen at 1×1 point, so iOS keeps it running.
struct HiddenPlayerView: UIViewRepresentable {
    let player: HiddenPlayer

    func makeUIView(context: Context) -> WKWebView {
        player.webView.alpha = 0.02
        return player.webView
    }

    func updateUIView(_ view: WKWebView, context: Context) {}
}
