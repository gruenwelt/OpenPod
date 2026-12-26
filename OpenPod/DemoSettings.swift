import SwiftUI

/// A display-only tour. Every example is local to this view, including the switches.
struct DemoSettings: View {
    private enum Page: String, CaseIterable {
        case overview = "Settings", server = "Server", library = "Server & library"
        case playing = "Playing", track = "Track tools", sync = "Sync"
        case tools = "Library tools", playlist = "Manage playlists", downloads = "Downloads"
        case audio = "Audio", playback = "Playback", player = "Player", theme = "Theme"
        case about = "About", support = "Support"
    }

    static let count = Page.allCases.count
    static func duration(_ step: Int) -> Double {
        switch Page.allCases[step] {
        case .audio, .downloads, .player, .playback, .track: 6
        default: 4.5
        }
    }
    let step: Int

    var body: some View {
        let page = Page.allCases[min(max(step, 0), Self.count - 1)]
        Preview(page: page)
            .id(page) // Reset the example and scroll position when going back, too.
            .background(Color(.systemGroupedBackground))
    }

    private struct Preview: View {
        let page: Page
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.dynamicTypeSize) private var typeSize
        @Environment(\.locale) private var locale
        @SwiftUI.State private var advanced = false

        private func name(_ key: String) -> String {
            NSLocalizedString(key, comment: "")
        }

        private enum Detail {
            case none, link, external, destructive, reorder, check
            case value(String), choice(String, [String] = []), toggle(Bool), swipe(String)
        }

        private struct Row {
            let title: String
            let icon: String
            let detail: Detail
            let focus: Bool

            init(_ key: String, _ icon: String, _ detail: Detail = .none, focus: Bool = false) {
                self.title = NSLocalizedString(key, comment: "")
                self.icon = icon
                self.detail = detail
                self.focus = focus
            }
        }

        var body: some View {
            GeometryReader { frame in
                let compact = frame.size.height < 440
                ScrollView {
                    VStack(alignment: .leading, spacing: compact ? 9 : 16) {
                        Label {
                            Text(name(page.rawValue))
                                .font(compact ? .headline : .title2.bold())
                        } icon: {
                            Image(systemName: page == .overview ? "gearshape.fill" : "gearshape")
                                .foregroundStyle(.tint)
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .accessibilityAddTraits(.isHeader)
                        sections(compact: compact)
                    }
                    .padding(.horizontal, compact ? 16 : 20)
                    .padding(.vertical, compact ? 10 : 20)
                    .frame(maxWidth: 610)
                    .frame(maxWidth: .infinity, minHeight: frame.size.height, alignment: .center)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .onAppear {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4).delay(0.65)) {
                    advanced = true
                }
            }
        }

        @ViewBuilder private func accessory(_ detail: Detail) -> some View {
            switch detail {
            case .none, .destructive: EmptyView()
            case .link: Image(systemName: "chevron.forward").accessibilityHidden(true)
            case .external: Image(systemName: "arrow.up.forward").accessibilityHidden(true)
            case .reorder: Image(systemName: "line.3.horizontal").accessibilityHidden(true)
            case .check:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green).accessibilityLabel("Done")
            case .value(let text): Text(text)
            case .choice(let text, _):
                HStack(spacing: 5) {
                    Text(text)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2).accessibilityHidden(true)
                }
            case .toggle(let on):
                Toggle("", isOn: .constant(on))
                    .labelsHidden().allowsHitTesting(false)
                    .accessibilityRepresentation { Text(name(on ? "On" : "Off")) }
            case .swipe(let label):
                Text(name(label)).font(.footnote.weight(.medium)).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color(.systemRed), in: RoundedRectangle(cornerRadius: 7))
            }
        }

        private func line(_ row: Row, compact: Bool) -> some View {
            let destructive = if case .destructive = row.detail { true } else { false }
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                : AnyLayout(HStackLayout(spacing: 10))
            return HStack(spacing: 11) {
                Image(systemName: row.icon)
                    .foregroundStyle(destructive ? Color.red : Color.accentColor)
                    .frame(width: 23).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    layout {
                        Text(row.title)
                            .fontWeight(row.focus ? .semibold : .regular)
                            .foregroundStyle(destructive ? Color.red : Color.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        accessory(row.detail)
                            .foregroundStyle(.secondary)
                            .contentTransition(.opacity)
                    }
                    if case .choice(_, let options) = row.detail, !options.isEmpty {
                        Text(options.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .font(compact ? .subheadline : .body)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 2)
            .frame(minHeight: compact ? 34 : 48)
            .padding(.horizontal, 13)
            .background(row.focus ? Color.accentColor.opacity(0.11) : Color.clear)
            .accessibilityElement(children: .combine)
        }

        private func group(_ rows: [Row], _ compact: Bool, title: String = "", note: String = "") -> some View {
            VStack(alignment: .leading, spacing: 5) {
                if !title.isEmpty {
                    Text(title).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                        .padding(.horizontal, 12).accessibilityAddTraits(.isHeader)
                }
                VStack(spacing: 0) {
                    ForEach(rows.indices, id: \.self) { i in
                        if i > 0 { Divider().padding(.leading, 47) }
                        line(rows[i], compact: compact)
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                if !note.isEmpty {
                    Text(note).font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 12)
                }
            }
        }

        private func minutes(_ count: Int) -> String {
            Duration.seconds(count * 60).formatted(.units(allowed: [.minutes]))
        }

        @ViewBuilder private func sections(compact: Bool) -> some View {
            switch page {
            case .overview:
                group([
                    Row("Server & library", "server.rack", .link, focus: true),
                    Row("Sync & playlists", "arrow.triangle.2.circlepath", .link),
                    Row("Downloads", "arrow.down.circle", .link)
                ], compact, title: name("Library"))
                group([Row("Audio & playback", "waveform", .link)], compact, title: name("Listening"))
            case .server:
                group([
                    Row("Address", "link", .value("music.example")),
                    Row("Account", "person", .value(name("Demo"))),
                    Row("Test connection", "network", advanced ? .check : .none, focus: true),
                    Row("Change server", "arrow.triangle.2.circlepath"),
                    Row("Disconnect", "rectangle.portrait.and.arrow.right", .destructive)
                ], compact, title: name("Connect to Navidrome"),
                note: name(advanced ? "Connected to Navidrome." : "Checking connection…"))
            case .library:
                group([
                    Row("Music library", "folder", .choice(name("All"))),
                    Row("Library refresh", "arrow.clockwise", .choice(name(advanced ? "Hourly" : "Manual"),
                        [name("Manual"), minutes(15), name("Hourly")]), focus: true),
                    Row("Default song order", "arrow.up.arrow.down", .choice(name("Artist"),
                        ["Server order", "Song", "Artist", "Album", "Genre"].map(name)))
                ], compact)
            case .playing:
                group([Row(name("Resume ") + "Golden Hour", "play.circle")], compact)
                group([
                    Row("Golden Hour", "music.note", .link),
                    Row("Bookmark current position", "bookmark", advanced ? .check : .none, focus: true)
                ], compact, note: advanced ? name("Bookmark saved.") : "")
            case .track:
                group([
                    Row("Golden Hour", "star.fill", .value("★★★★★")),
                    Row("Add to playlist", "text.badge.plus", .link),
                    Row(advanced ? "Downloaded" : "Download original", advanced ? "checkmark.circle" : "arrow.down.circle", focus: true),
                    Row("openPod Sessions", "square.stack", .link),
                    Row("openPod Studio", "music.mic", .link),
                    Row(advanced ? "Show lyrics" : "Lyrics", "text.quote", .link),
                    Row("Artist biography & similar artists", "person.2", .link),
                    Row("Related songs", "music.note.list", .link)
                ], compact)
            case .sync:
                group([
                    Row("Save queue to Navidrome", "square.and.arrow.down", advanced ? .check : .none, focus: true),
                    Row("Resume saved queue", "play.circle"),
                    Row("Load bookmarks", "bookmark"),
                    Row("Golden Hour · 0:08", "bookmark.fill", .swipe("Delete"))
                ], compact, note: name(advanced ? "Queue saved." : "Replace the queue saved on Navidrome?"))
            case .tools:
                group([
                    Row("Manage playlists", "music.note.list", focus: true),
                    Row("openPod Sessions", "music.note.list", .link)
                ], compact)
                group([
                    Row("Load internet radio", "antenna.radiowaves.left.and.right"),
                    Row("Favorites", "heart.fill", .link),
                    Row("Add to favorites", "heart"),
                    Row(locale.localizedString(forRegionCode: "FR") ?? "FR", "globe", .link),
                    Row("RFI English", "radio", .value(["English", "International", "News"].map(name).joined(separator: " · ")))
                ], compact)
            case .playlist:
                group([Row("Playlist name", "music.note.list", .value("openPod Sessions"))], compact)
                group([
                    Row("Golden Hour", "minus.circle", .reorder),
                    Row("Sea Glass", "minus.circle", .reorder)
                ], compact, title: name("Drag to reorder or remove songs"))
                group([
                    Row("Save changes", "checkmark.circle", advanced ? .check : .none, focus: true),
                    Row("Delete playlist", "trash", .destructive)
                ], compact)
            case .downloads:
                group([
                    Row("Wi-Fi only downloads", "wifi", .toggle(true)),
                    Row("Cache played songs on Wi-Fi", "arrow.down.circle", .toggle(advanced), focus: true),
                    Row("Cache limit", "externaldrive", .choice("512 MB", ["128", "512", "1024", "4096 MB"])),
                    Row("Clear temporary cache", "trash"),
                    Row("Golden Hour", "music.note", .swipe("Remove"))
                ], compact, title: name("Offline · ") + "1",
                note: name("Choose Track tools or long-press a song in the inside library to download it."))
            case .audio:
                let rates = [name("Original"), "96", "128", "160", "192", "256", "320 kbps MP3"]
                group([
                    Row("Network profile", "wifi", .value(name("Wi-Fi"))),
                    Row("Wi-Fi", "wifi", .choice(advanced ? name("Original") : "320 kbps MP3", rates), focus: true),
                    Row("Cellular / other", "antenna.radiowaves.left.and.right", .choice("160 kbps MP3", rates)),
                    Row("ReplayGain normalization", "slider.horizontal.3", .toggle(false)),
                    Row("Preload next song for gapless playback", "arrow.right.to.line", .toggle(true))
                ], compact, note: name("Original preserves lossless files when supported by the phone. Downloads take priority over streaming."))
            case .playback:
                group([
                    Row("Sync play history", "clock.arrow.circlepath", .toggle(advanced), focus: true),
                    Row("Repeat", "repeat", .choice(name("Queue"), ["Off", "Queue", "Song"].map(name)))
                ], compact, note: name("Send a play to Navidrome after half a song or four minutes, whichever comes first."))
                group([
                    Row("Sleep timer", "moon.zzz", .choice(minutes(30), [15, 30, 45, 60, 90].map(minutes))),
                    Row("Cancel timer", "xmark.circle")
                ], compact, note: name("Stops at ") + Date.now.addingTimeInterval(1800).formatted(date: .omitted, time: .shortened))
            case .player:
                group([
                    Row("LCD", "rectangle.inset.filled", .choice(name(advanced ? "Sage" : "Blue"),
                        ["Blue", "Sage", "Silver"].map(name)), focus: true),
                    Row("Wheel sensitivity", "dial.medium", .choice(name("Standard"), ["Slow", "Standard", "Fast"].map(name))),
                    Row("Haptics", "iphone.radiowaves.left.and.right", .toggle(true)),
                    Row("Strength", "slider.horizontal.3", .choice(name("Strong"), ["Light", "Strong"].map(name))),
                    Row("Test haptics", "waveform"),
                    Row("Artwork", "photo", .choice(name("High"), ["Low", "Standard", "High"].map(name)))
                ], compact)
            case .theme:
                group([
                    Row("Appearance", "circle.lefthalf.filled", .choice(name("System")), focus: true),
                    Row("Language", "globe", .external)
                ], compact, note: name("Follow your iPhone’s appearance or choose a look. You can change it anytime in Settings."))
                group([
                    Row("System", "circle.lefthalf.filled", .check),
                    Row("Light", "sun.max"),
                    Row("Dark", "moon")
                ], compact, title: name("Appearance"))
            case .about:
                group([
                    Row("Version", "info.circle", .value(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")),
                    Row("Source on GitHub", "chevron.left.forwardslash.chevron.right", .external, focus: true),
                    Row("MIT license", "doc.text", .link),
                    Row("Rate openPod", "star", .external)
                ], compact)
            case .support:
                group([
                    Row("Show demo", "play.rectangle", focus: true),
                    Row("Privacy", "lock", .external),
                    Row("Leave feedback", "bubble.left.and.bubble.right", .link)
                ], compact)
                group([
                    Row("Report a bug", "ladybug", .external),
                    Row("Suggest an idea", "lightbulb", .external),
                    Row("Something else", "bubble.left", .external)
                ], compact, title: name("Leave feedback"))
            }
        }
    }
}
