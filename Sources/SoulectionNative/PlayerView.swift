import SwiftUI

/// The big player: cover, song, show, time, controls, like, sleep timer, and the show's
/// songs (Up Next). Drag down or tap the chevron to close.
struct PlayerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var scrub: Double?

    var body: some View {
        let player = app.player
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    CoverImage(url: player.show?.cover ?? "", radius: 14)
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: 360)
                        .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
                        .padding(.top, 8)

                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(songTitle)
                                .font(.title3.weight(.bold))
                                .lineLimit(2)
                            Text(songArtist)
                                .font(.body)
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                        }
                        Spacer()
                        if let fav = player.currentFavorite {
                            Button { app.library.toggleLike(fav) } label: {
                                Image(systemName: app.library.isLiked(fav.id) ? "heart.fill" : "heart")
                                    .font(.title2)
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityLabel(app.library.isLiked(fav.id) ? "Unlike this song" : "Like this song")
                        }
                    }

                    VStack(spacing: 4) {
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
                        .tint(player.colors.accent.color)
                        .disabled(!player.ready)
                        .accessibilityLabel("Position")
                        HStack {
                            Text(clock(scrub ?? player.position))
                            Spacer()
                            Text(clock(player.duration))
                        }
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.muted)
                    }

                    HStack(spacing: 36) {
                        Button { player.previousSong() } label: { Image(systemName: "backward.fill").font(.title) }
                            .accessibilityLabel("Previous song")
                        Button { player.togglePlay() } label: {
                            Image(systemName: player.playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 34))
                                .frame(width: 76, height: 76)
                        }
                        .glass(cornerRadius: 38)
                        .accessibilityLabel(player.playing ? "Pause" : "Play")
                        Button { player.nextSong() } label: { Image(systemName: "forward.fill").font(.title) }
                            .accessibilityLabel("Next song")
                    }
                    .disabled(!player.ready)

                    if let message = player.message {
                        Text(message).font(.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                    }

                    upNext
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
            .background(ShowBackground())
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "chevron.down") }
                        .accessibilityLabel("Close player")
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(player.mixtape != nil ? "MIXTAPE" : "PLAYING FROM").font(.caption2).foregroundStyle(Theme.muted)
                        Text(player.show?.shortName ?? "").font(.caption.weight(.semibold))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { sleepMenu }
            }
        }
    }

    private var songTitle: String {
        guard let t = app.player.currentTrack else { return app.player.show?.title ?? "" }
        return t.isVoiceOver ? t.artist : t.title
    }

    private var songArtist: String {
        guard let t = app.player.currentTrack, !t.isVoiceOver else { return app.player.show?.shortName ?? "" }
        return t.artist
    }

    private var sleepMenu: some View {
        let player = app.player
        return Menu {
            if player.sleepMode != nil {
                Button("Turn off sleep timer", role: .destructive) { player.setSleep(nil) }
            }
            ForEach([15, 30, 45, 60], id: \.self) { m in
                Button("\(m) minutes") { player.setSleep(.minutes(m)) }
            }
            Button("End of song") { player.setSleep(.endOfSong) }
            Button("End of show") { player.setSleep(.endOfShow) }
        } label: {
            Image(systemName: player.sleepMode == nil ? "moon.zzz" : "moon.zzz.fill")
        }
        .accessibilityLabel(player.sleepMode.map { "Sleep timer: \($0.label)" } ?? "Sleep timer")
    }

    @ViewBuilder
    private var upNext: some View {
        let player = app.player
        if let show = player.show, !player.tracks.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Songs").font(.headline).padding(.top, 8)
                ForEach(Array(player.tracks.enumerated()), id: \.element.id) { i, _ in
                    TrackRow(show: show, cover: show.cover, tracks: player.tracks, index: i)
                        .padding(.vertical, 4)
                }
            }
            .padding(16)
            .glass(cornerRadius: 18)
        }
    }
}
