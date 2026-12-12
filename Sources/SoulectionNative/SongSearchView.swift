import SwiftUI

/// Songs search: a song or artist across every tracklist the app has read; tap one to play
/// its show from that song.
struct SongSearchView: View {
    @Environment(AppModel.self) private var app
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Search every tracklist").font(.headline)
                        Text(app.library.searchedShowCount == 0
                             ? "Open or play shows and their songs show up here."
                             : "Songs from \(app.library.searchedShowCount) shows. Tap one to play the show from that song.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                    }
                    .listRowBackground(Color.clear)
                } else if results.isEmpty {
                    Text("No songs found for \u{201C}\(query)\u{201D}.")
                        .foregroundStyle(Theme.muted)
                        .listRowBackground(Color.clear)
                }
                ForEach(results) { r in
                    Button { play(r) } label: {
                        HStack(spacing: 12) {
                            CoverImage(url: r.cover, radius: 6).frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.song).font(.body.weight(.semibold)).lineLimit(2)
                                Text(r.artist).font(.subheadline).foregroundStyle(Theme.text).lineLimit(1)
                                Text("\(r.show) · \(clock(r.start))").font(.caption).foregroundStyle(Theme.muted)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(ShowBackground())
            .searchable(text: $query, prompt: "Song or artist")
            .navigationTitle("Songs")
        }
    }

    private var results: [Library.SongResult] { app.library.search(query) }

    private func play(_ r: Library.SongResult) {
        let show = app.catalog.show(r.path) ?? Show(id: r.path, title: r.show, subtitle: "", date: "", cover: r.cover)
        app.player.play(show, from: r.start)
    }
}
