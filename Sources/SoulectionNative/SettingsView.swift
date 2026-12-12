import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Import 5.3's backup, export this app's, the Log, and the version.
struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var importing = false
    @State private var result: String?
    @State private var exportURL: URL?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { importing = true } label: {
                        Label("Import from Soulection Radio", systemImage: "square.and.arrow.down")
                    }
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("Export a backup", systemImage: "square.and.arrow.up")
                        }
                    }
                    if let result {
                        Text(result).font(.footnote).foregroundStyle(Theme.muted)
                    }
                } header: {
                    Text("Your Likes and History")
                } footer: {
                    Text("In Soulection Radio, export a backup (or use the one in iCloud Drive), then pick Soulection Radio Backup.json here. Nothing here is replaced; only new songs are added.")
                }

                Section("Library") {
                    LabeledContent("Likes", value: "\(app.library.likes.count)")
                    LabeledContent("History", value: "\(app.library.history.count)")
                    LabeledContent("Shows", value: "\(app.catalog.shows.count)")
                    LabeledContent("Tracklists saved", value: "\(app.catalog.details.count)")
                }

                Section {
                    NavigationLink("Log") { LogView() }
                    LabeledContent("Version", value: BuildInfo.label)
                } footer: {
                    Text("Unofficial app, not affiliated with Soulection. Shows play through SoundCloud's own player.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .data]) { picked in
                importBackup(picked)
            }
            .onAppear(perform: writeExport)
        }
    }

    private func importBackup(_ picked: Result<URL, Error>) {
        guard case .success(let url) = picked else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let added = try app.library.importBackup(data)
            result = "Added \(added.likes) Likes and \(added.history) History songs."
            app.log.add(result ?? "")
            writeExport()
        } catch {
            result = "That file couldn't be read as a Soulection Radio backup."
            app.log.add("Import failed: \(error.localizedDescription)")
        }
    }

    private func writeExport() {
        guard let data = app.library.backupData() else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Soulection Radio Backup.json")
        if (try? data.write(to: url, options: .atomic)) != nil { exportURL = url }
    }
}

struct LogView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            Text(app.log.text.isEmpty ? "Nothing yet." : app.log.text)
                .font(.caption.monospaced())
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .textSelection(.enabled)
        }
        .navigationTitle("Log")
        .toolbar {
            Button("Copy") { UIPasteboard.general.string = app.log.text }
        }
    }
}
