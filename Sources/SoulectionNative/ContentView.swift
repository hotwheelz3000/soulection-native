import SwiftUI
import UIKit

/// Phase 1: a plain list of shows; tap one to play it through the hidden player. The bar at
/// the bottom has play/pause, a jump-to-time slider and the time; Log shows what happened.
struct ContentView: View {
    @State private var log: TestLog
    @State private var store: ShowStore
    @State private var player: HiddenPlayer
    @State private var showLog = false
    @State private var scrub: Double?

    init() {
        let log = TestLog()
        _log = State(initialValue: log)
        _store = State(initialValue: ShowStore(log: log))
        _player = State(initialValue: HiddenPlayer(log: log))
    }

    var body: some View {
        NavigationStack {
            List {
                if let error = store.error {
                    Text("Couldn't load shows: \(error)")
                        .foregroundStyle(.red)
                }
                ForEach(store.shows) { show in
                    Button { play(show) } label: { row(show) }
                }
            }
            .listStyle(.plain)
            .overlay {
                if store.loading && store.shows.isEmpty { ProgressView("Loading shows") }
            }
            .refreshable { await store.load() }
            .navigationTitle("Soulection Test")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Log") { showLog = true }
                }
            }
            .safeAreaInset(edge: .bottom) { playerBar }
        }
        .background(alignment: .topLeading) {
            HiddenPlayerView(player: player)
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .sheet(isPresented: $showLog) { logSheet }
        .task { await store.load() }
    }

    private func row(_ show: Show) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: show.cover) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Color.gray.opacity(0.3)
            }
            .frame(width: 52, height: 52)
            .clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(show.title).font(.body.weight(.semibold)).lineLimit(2)
                if !show.date.isEmpty {
                    Text(show.date).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var playerBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(player.title.isEmpty ? "Nothing playing" : player.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                if player.loading { ProgressView() }
                Button { player.togglePlay() } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .frame(width: 44, height: 44)
                }
                .disabled(!player.ready)
                .accessibilityLabel(player.playing ? "Pause" : "Play")
            }
            Slider(
                value: Binding(get: { scrub ?? player.position }, set: { scrub = $0 }),
                in: 0...max(1, player.duration),
                onEditingChanged: { editing in
                    if !editing, let target = scrub {
                        player.seek(to: target)
                        scrub = nil
                    }
                }
            )
            .disabled(!player.ready || player.duration == 0)
            HStack {
                Text(HiddenPlayer.clock(scrub ?? player.position))
                Spacer()
                Text(HiddenPlayer.clock(player.duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var logSheet: some View {
        NavigationStack {
            ScrollView {
                Text(log.text.isEmpty ? "Nothing yet." : log.text)
                    .font(.caption.monospaced())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .textSelection(.enabled)
            }
            .navigationTitle("Log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Copy") { UIPasteboard.general.string = log.text }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showLog = false }
                }
            }
        }
    }

    private func play(_ show: Show) {
        Task {
            guard let link = await store.soundCloudLink(for: show) else {
                log.add("Can't play \(show.title): no SoundCloud link")
                return
            }
            player.load(link, title: show.title)
        }
    }
}
