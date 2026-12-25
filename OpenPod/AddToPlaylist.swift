import SwiftUI

/// Picks an existing playlist or creates a new one for an album or artist.
struct AddToPlaylistView: View {
    let server: Server
    let collection: CollectionScope
    var onAdded: (Record, Int) -> Void = { _,_ in }
    @Environment(\.dismiss) private var dismiss
    @ViewState private var lists = [Record]()
    @ViewState private var songs = [Record]()
    @ViewState private var loading = true
    @ViewState private var working = false
    @ViewState private var name = ""
    @ViewState private var notice = ""
    @ViewState private var added = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(collection.dialogTitle).font(.headline)
                        if loading {
                            Text("Loading songs…").font(.footnote).foregroundStyle(.secondary)
                        } else if songs.isEmpty {
                            Text("No songs found.").font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Text(String(songs.count) + " " + NSLocalizedString(songs.count == 1 ? "Song" : "Songs",comment:"")).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                if loading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading playlists…")
                    }
                } else {
                    Section("Playlists") {
                        if lists.isEmpty {
                            Text("No playlists yet. Create one below.").foregroundStyle(.secondary)
                        }
                        ForEach(lists) { list in
                            Button {
                                add(to: list)
                            } label: {
                                Label(list.label, systemImage: "music.note.list")
                            }
                            .disabled(working || songs.isEmpty)
                        }
                    }
                    Section("New playlist") {
                        TextField("Playlist name", text: $name)
                            .autocorrectionDisabled()
                        Button("Create and add") { create() }
                            .disabled(working || songs.isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if !notice.isEmpty {
                        Section {
                            Text(notice).font(.footnote).foregroundStyle(.red)
                        }
                    }
                }
            }
            .navigationTitle("Add to playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .keepNavigationBarVisible()
            .task { await load() }
            .overlay {
                if working {
                    ProgressView().padding().background(.regularMaterial, in: Capsule())
                } else if !added.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(.green)
                        Text(added).font(.headline).multilineTextAlignment(.center)
                    }
                    .padding(22)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                }
            }
            .disabled(!added.isEmpty)
        }
    }

    func load() async {
        loading = true
        notice = ""
        do {
            async let loadedSongs = Media.shared.songs(server, for: collection)
            async let reply = server.get("getPlaylists")
            let (found, playlists) = try await (loadedSongs, reply)
            guard !Task.isCancelled else { return }
            songs = found
            lists = (playlists.playlists?.playlist ?? []).sorted {
                $0.label.localizedStandardCompare($1.label) == .orderedAscending
            }
        } catch {
            if Task.isCancelled { return }
            notice = error.localizedDescription
        }
        loading = false
    }

    func add(to list: Record) {
        guard !working, !songs.isEmpty else { return }
        working = true
        notice = ""
        Task {
            do {
                let count = try await Media.shared.add(server, songs: songs, toPlaylist: list.id)
                await finish(list: list, count: count)
            } catch {
                working = false
                notice = error.localizedDescription
            }
        }
    }

    func create() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !working, !trimmed.isEmpty, !songs.isEmpty else { return }
        working = true
        notice = ""
        Task {
            do {
                let list = try await Media.shared.createPlaylist(server, name: trimmed, songs: songs)
                await finish(list: list, count: songs.count)
            } catch {
                working = false
                notice = error.localizedDescription
            }
        }
    }

    @MainActor
    func finish(list: Record, count: Int) async {
        working = false
        onAdded(list, count)
        added = "Added \(count == 1 ? "1 song" : "\(count) songs") to “\(list.label)”"
        try? await Task.sleep(for: .milliseconds(750))
        dismiss()
    }
}
