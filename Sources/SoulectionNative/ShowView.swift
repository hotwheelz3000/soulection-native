import SwiftUI

/// A show: cover, title, Play, and the tracklist with times and hearts. Tap a song to play
/// the show from it.
struct ShowView: View {
    @Environment(AppModel.self) private var app
    let show: Show
    @State private var detail: ShowDetail?
    @State private var failed = false

    var body: some View {
        List {
            VStack(alignment: .leading, spacing: 12) {
                CoverImage(url: cover, radius: 12)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                Text(title)
                    .font(.title2.weight(.bold))
                if let sub = subtitle, !sub.isEmpty {
                    Text(sub).font(.subheadline).foregroundStyle(Theme.text)
                }
                HStack(spacing: 12) {
                    Button { app.player.play(show, from: 0) } label: {
                        Label(isCurrent ? "Playing" : "Play", systemImage: isCurrent && app.player.playing ? "waveform" : "play.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)
                    .glass(cornerRadius: 14)
                    if let t = app.library.position(for: show.id), !isCurrent {
                        Button { app.player.play(show, from: t) } label: {
                            Label("Resume \(clock(t))", systemImage: "gobackward")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)
                        .glass(cornerRadius: 14)
                    }
                }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            if let tracks = detail?.tracks, !tracks.isEmpty {
                Section("Tracklist") {
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { i, track in
                        TrackRow(show: show, cover: cover, tracks: tracks, index: i)
                            .listRowBackground(Color.clear)
                    }
                }
            } else if failed {
                Text("The tracklist couldn't be loaded.")
                    .foregroundStyle(Theme.muted)
                    .listRowBackground(Color.clear)
            } else {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(ShowBackground())
        .navigationTitle(show.shortName)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            detail = await app.catalog.detail(for: show.id)
            failed = detail == nil
            app.library.rebuildSearch(catalog: app.catalog)
        }
    }

    private var title: String {
        if let t = detail?.title, !t.isEmpty { return t }
        return show.title
    }
    private var isCurrent: Bool { app.player.show?.id == show.id }
    private var cover: String { show.cover.isEmpty ? (detail?.cover ?? "") : show.cover }
    private var subtitle: String? { show.subtitle.isEmpty ? detail?.subtitle : show.subtitle }
}

struct TrackRow: View {
    @Environment(AppModel.self) private var app
    let show: Show
    let cover: String
    let tracks: [Track]
    let index: Int

    var body: some View {
        let track = tracks[index]
        let fav = favorite
        let now = app.player.show?.id == show.id && app.player.trackIndex == index
        HStack(spacing: 12) {
            Text(clock(track.start))
                .font(.caption.monospacedDigit())
                .foregroundStyle(now ? app.player.colors.accent.color : Theme.muted)
                .frame(width: 58, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.isVoiceOver ? track.artist : track.title)
                    .font(.subheadline.weight(now ? .bold : .regular))
                    .foregroundStyle(track.isVoiceOver ? Theme.muted : .white)
                    .lineLimit(2)
                if !track.isVoiceOver && !track.artist.isEmpty {
                    Text(track.artist).font(.caption).foregroundStyle(Theme.text).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if let fav {
                Button { app.library.toggleLike(fav) } label: {
                    Image(systemName: app.library.isLiked(fav.id) ? "heart.fill" : "heart")
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.library.isLiked(fav.id) ? "Unlike" : "Like")
            }
        }
        .contentShape(.rect)
        .onTapGesture { app.player.play(show, from: track.start) }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Plays the show from this song")
    }

    private var favorite: Favorite? {
        let t = tracks[index]
        guard !t.isVoiceOver else { return nil }
        let end = index + 1 < tracks.count ? tracks[index + 1].start : nil
        return Favorite(id: Favorite.makeID(path: show.id, start: t.start), song: t.title, artist: t.artist,
                        show: show.shortName, episodeURL: show.id, cover: cover, start: t.start, end: end,
                        favoritedAt: Date.nowMillis)
    }
}
