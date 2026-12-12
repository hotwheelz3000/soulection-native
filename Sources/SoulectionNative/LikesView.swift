import SwiftUI

/// Likes and History, with a filter. Tap a song to play its show from it; swipe to remove.
struct LikesView: View {
    @Environment(AppModel.self) private var app
    @State private var mode = 0
    @State private var filter = ""

    var body: some View {
        NavigationStack {
            List {
                Picker("List", selection: $mode) {
                    Text("Likes").tag(0)
                    Text("History").tag(1)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                if items.isEmpty {
                    Text(emptyText)
                        .foregroundStyle(Theme.muted)
                        .listRowBackground(Color.clear)
                }
                ForEach(items) { fav in
                    Button { app.player.play(fav) } label: { SongRow(fav: fav) }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .swipeActions {
                            if mode == 0 {
                                Button("Unlike", role: .destructive) { app.library.toggleLike(fav) }
                            } else {
                                Button(app.library.isLiked(fav.id) ? "Unlike" : "Like") { app.library.toggleLike(fav) }
                                    .tint(.pink)
                            }
                        }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(ShowBackground())
            .searchable(text: $filter, prompt: mode == 0 ? "Search your Likes" : "Search your History")
            .navigationTitle(mode == 0 ? "Likes" : "History")
            .toolbar {
                if mode == 0 && !app.library.likes.isEmpty {
                    Button { app.player.startMixtape() } label: { Label("Mixtape", systemImage: "shuffle") }
                }
                if mode == 1 && !app.library.history.isEmpty {
                    Button("Clear", role: .destructive) { app.library.clearHistory() }
                }
            }
        }
    }

    private var items: [Favorite] {
        let list = mode == 0 ? app.library.likes : app.library.history
        let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return list }
        return list.filter { "\($0.song) \($0.artist) \($0.show)".lowercased().contains(q) }
    }

    private var emptyText: String {
        if !filter.isEmpty { return "Nothing matches." }
        return mode == 0
            ? "Tap the heart next to a song to keep it here. Already have Likes in Soulection Radio? Import them in Settings."
            : "Songs you listen to show up here."
    }
}

struct SongRow: View {
    let fav: Favorite

    var body: some View {
        HStack(spacing: 12) {
            CoverImage(url: fav.cover, radius: 6)
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(fav.song).font(.body.weight(.semibold)).lineLimit(2)
                Text(fav.artist).font(.subheadline).foregroundStyle(Theme.text).lineLimit(1)
                Text("\(fav.show) · \(clock(fav.start))").font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Plays the show from this song")
    }
}
