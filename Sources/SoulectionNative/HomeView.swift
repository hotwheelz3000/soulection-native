import SwiftUI

/// Continue listening, then every show, newest first. Dice plays a random show; the gear
/// opens Settings.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @State private var settings = false
    @State private var filter = ""

    var body: some View {
        NavigationStack {
            List {
                if let error = app.catalog.error {
                    Text(error)
                        .foregroundStyle(Theme.muted)
                        .listRowBackground(Color.clear)
                }
                if !app.library.continueListening.isEmpty && filter.isEmpty {
                    Section("Continue listening") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(app.library.continueListening) { entry in
                                    continueCard(entry)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                        .listRowBackground(Color.clear)
                    }
                }
                Section(filter.isEmpty ? "Shows" : "Matching shows") {
                    ForEach(filteredShows) { show in
                        NavigationLink(value: show) { ShowRow(show: show) }
                            .listRowBackground(Color.clear)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(ShowBackground())
            .overlay {
                if app.catalog.shows.isEmpty && app.catalog.loading {
                    ProgressView("Loading shows")
                }
            }
            .searchable(text: $filter, prompt: "Show number or title")
            .refreshable {
                await app.catalog.refresh()
                app.library.rebuildSearch(catalog: app.catalog)
            }
            .navigationTitle("Soulection")
            .navigationDestination(for: Show.self) { ShowView(show: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { settings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { app.player.startMixtape() } label: { Image(systemName: "shuffle") }
                        .accessibilityLabel("Mixtape: play your Likes")
                        .disabled(app.library.likes.isEmpty)
                    Button { app.player.playRandom() } label: { Image(systemName: "dice") }
                        .accessibilityLabel("Play a random show")
                        .disabled(app.catalog.shows.isEmpty)
                }
            }
            .sheet(isPresented: $settings) { SettingsView() }
        }
    }

    private var filteredShows: [Show] {
        let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return app.catalog.shows }
        return app.catalog.shows.filter { "\($0.title) \($0.subtitle)".lowercased().contains(q) }
    }

    private func continueCard(_ entry: ContinueEntry) -> some View {
        Button {
            let show = app.catalog.show(entry.path)
                ?? Show(id: entry.path, title: entry.show, subtitle: "", date: "", cover: entry.cover)
            app.player.play(show, from: entry.t)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                CoverImage(url: entry.cover, radius: 8)
                    .frame(width: 120, height: 120)
                Text(entry.show)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                ProgressView(value: entry.d > 0 ? min(1, entry.t / entry.d) : 0)
                    .tint(.white)
                Text("\(clock(max(0, entry.d - entry.t))) left")
                    .font(.caption2)
                    .foregroundStyle(Theme.muted)
            }
            .frame(width: 120)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(entry.show), \(clock(max(0, entry.d - entry.t))) left")
    }
}

struct ShowRow: View {
    let show: Show

    var body: some View {
        HStack(spacing: 12) {
            CoverImage(url: show.cover, radius: 6)
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(show.title)
                    .font(.body.weight(.semibold))
                    .lineLimit(2)
                if !show.subtitle.isEmpty {
                    Text(show.subtitle)
                        .font(.caption)
                        .foregroundStyle(Theme.text)
                        .lineLimit(2)
                }
                if !show.date.isEmpty {
                    Text(show.date)
                        .font(.caption2)
                        .foregroundStyle(Theme.muted)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

extension Show: Hashable {
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
