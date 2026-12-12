import SwiftUI

/// Tabs (Home, Likes, Songs), the glass mini player above them, the big player, and the two
/// hidden web views (the site reader and the SoundCloud player) kept on screen at 1×1.
struct RootView: View {
    @Environment(AppModel.self) private var app
    @State private var bigPlayer = false

    var body: some View {
        TabView {
            HomeView().miniPlayerInset { bigPlayer = true }
                .tabItem { Label("Home", systemImage: "house") }
            LikesView().miniPlayerInset { bigPlayer = true }
                .tabItem { Label("Likes", systemImage: "heart") }
            SongSearchView().miniPlayerInset { bigPlayer = true }
                .tabItem { Label("Songs", systemImage: "magnifyingglass") }
        }
        .background(alignment: .topLeading) {
            ZStack {
                TinyWebView(webView: app.site.webView)
                TinyWebView(webView: app.player.webView)
            }
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .fullScreenCover(isPresented: $bigPlayer) {
            PlayerView()
        }
        .task {
            await app.catalog.refresh()
            app.library.rebuildSearch(catalog: app.catalog)
        }
    }
}

// MARK: - Show color background

/// The playing show's color behind a screen, fading from the top, changing smoothly.
struct ShowBackground: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        LinearGradient(
            colors: [app.player.colors.background.color, Theme.background],
            startPoint: .top, endPoint: .bottom
        )
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.9), value: app.player.colors)
    }
}

// MARK: - Glass

extension View {
    /// Liquid Glass on iOS 26, a blurred material before.
    @ViewBuilder
    func glass(cornerRadius: CGFloat = Theme.glassRadius) -> some View {
        if #available(iOS 26, *) {
            self.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            self.background(.ultraThinMaterial, in: .rect(cornerRadius: cornerRadius))
        }
    }

    /// The mini player above the tab bar, on every tab.
    func miniPlayerInset(open: @escaping () -> Void) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            MiniPlayer(open: open)
        }
    }
}

// MARK: - Cover

struct CoverImage: View {
    let url: String
    var radius: CGFloat = 6

    var body: some View {
        AsyncImage(url: URL(string: url)) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Theme.border
        }
        .clipShape(.rect(cornerRadius: radius))
        .accessibilityHidden(true)
    }
}

// MARK: - Mini player

struct MiniPlayer: View {
    @Environment(AppModel.self) private var app
    let open: () -> Void

    var body: some View {
        let player = app.player
        if let show = player.show {
            HStack(spacing: 12) {
                CoverImage(url: show.cover, radius: 6)
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(songLine(player))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(subLine(player, show))
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if player.loading {
                    ProgressView()
                } else {
                    Button { player.togglePlay() } label: {
                        Image(systemName: player.playing ? "pause.fill" : "play.fill")
                            .font(.title3)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(player.playing ? "Pause" : "Play")
                    Button { player.nextSong() } label: {
                        Image(systemName: "forward.fill")
                            .font(.body)
                            .frame(width: 36, height: 44)
                    }
                    .accessibilityLabel("Next song")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .overlay(alignment: .bottom) {
                GeometryReader { geo in
                    Capsule()
                        .fill(player.colors.accent.color)
                        .frame(width: geo.size.width * progress(player), height: 2)
                }
                .frame(height: 2)
                .padding(.horizontal, 14)
            }
            .glass()
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
            .contentShape(.rect)
            .onTapGesture(perform: open)
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Open player", open)
        }
    }

    private func songLine(_ p: Player) -> String {
        if let message = p.message { return message }
        guard let t = p.currentTrack else { return p.show?.shortName ?? "" }
        return t.isVoiceOver ? t.artist : t.title
    }

    private func subLine(_ p: Player, _ show: Show) -> String {
        let artist = p.currentTrack.flatMap { $0.isVoiceOver ? nil : $0.artist }
        let mix = p.mixtape != nil ? "Mixtape · " : ""
        return mix + ([artist, show.shortName].compactMap { $0 }.joined(separator: " · "))
    }

    private func progress(_ p: Player) -> CGFloat {
        p.duration > 0 ? CGFloat(min(1, p.position / p.duration)) : 0
    }
}
