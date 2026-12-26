import SwiftUI
import CoreHaptics
import StoreKit


struct Preferences: View {
    @AppStorage("appearance") private var appearance = PodTheme.system
    @ObservedObject var player:Player
    let s:Server?
    @ObservedObject private var radioFavorites = RadioFavorites.shared
    let connect, disconnect, showDemo: () -> Void
    @Environment(\.dismiss) var dismiss
    @ObservedObject var media = Media.shared
    @AppStorage("wifiRate") var wifi = 320
    @AppStorage("mobileRate") var mobile = 160
    @AppStorage("normalize") var normalize = false
    @AppStorage("gapless") var gapless = false
    @AppStorage("scrobble") var scrobble = false
    @AppStorage("cacheAudio") var cache = false
    @AppStorage("cacheMB") var cap = 512
    @AppStorage("wifiOnly") var wifiOnly = 1
    @AppStorage("lcd") var lcd = 0
    @AppStorage("wheel") var wheel = 26
    @AppStorage("hapticsEnabled") var hapticsEnabled = true
    @AppStorage("strength") var strength = 100
    @AppStorage("art") var art = 600
    @AppStorage("interval") var interval = 0
    @AppStorage("defaultSort") var sort = ""
    @ViewState var folders = [Reply.Folder]()
    @ViewState var folder = ""
    @ViewState var info = ""
    @ViewState var note = ""
    @ViewState var working = false
    @ViewState var confirmUpload = false
    @ViewState var lists = [Record]()
    @ViewState var marks = [Reply.Bookmark]()
    @ViewState var stations = [Reply.Radio]()
    @ViewState var files = [Record]()
    func run(_ operation:@escaping () async throws -> Void) {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do { try await operation() } catch { note = error.localizedDescription }
        }
    }
    var body: some View {
        NavigationStack {
            List {
                if let s {
                    if player.track == nil,let data = Options.store.data(forKey:"resume."+s.scope),
                       let last = try? JSONDecoder().decode(ResumePoint.self,from:data) {
                        Button {
                            player.pendingSeek = last.seconds
                            player.start([last.song],0,s); dismiss()
                        } label: { Label(NSLocalizedString("Resume ",comment:"") + last.song.label,systemImage:"play.circle") }
                    }
                    if let song = player.track, !player.radio {
                        Section("Playing") {
                            NavigationLink { TrackTools(player:player,s:s,song:song,showsDone:true) } label:{
                                Label(song.label,systemImage:"music.note").lineLimit(1)
                            }
                            Button {
                                let position = Int(player.seconds*1000)
                                run {
                                    _ = try await s.get("createBookmark",["id":song.id,"position":String(position)])
                                    note = "Bookmark saved."
                                }
                            } label: { Label("Bookmark current position",systemImage:"bookmark") }
                        }
                    }
                    Section("Library") {
                        NavigationLink { List { serverSection(s) }.navigationTitle("Server").keepNavigationBarVisible() } label:{ Label("Server & library",systemImage:"server.rack") }
                        NavigationLink { List { libraryTools(s) }.navigationTitle("Library tools").keepNavigationBarVisible() } label:{ Label("Sync & playlists",systemImage:"arrow.triangle.2.circlepath") }
                        NavigationLink { List { downloads(s) }.navigationTitle("Downloads").keepNavigationBarVisible() } label:{ Label("Downloads",systemImage:"arrow.down.circle") }
                    }
                } else {
                    Section("Server") { Button { dismiss(); connect() } label: { Label("Connect to Navidrome",systemImage:"server.rack") } }
                }
                Section("Listening") {
                    NavigationLink { List { playback }.navigationTitle("Playback").keepNavigationBarVisible() } label: { Label("Audio & playback",systemImage:"waveform") }
                }
                style
                Section("Theme") {
                    ThemePicker()
                    Link(destination:URL(string:UIApplication.openSettingsURLString)!) {
                        Label("Language",systemImage:"globe")
                    }
                }
                aboutSection
                Section("Support") {
                    Button { dismiss(); showDemo() } label: { Label("Show demo", systemImage:"play.rectangle") }
                    Link(destination:URL(string:"https://open-pod.de/privacy.html")!) { Label("Privacy",systemImage:"lock") }
                    Menu {
                        feedback("Report a bug","ladybug","Bug","What happened? What did you expect? Include steps to reproduce.")
                        feedback("Suggest an idea","lightbulb","Idea","What would you like to do in openPod?")
                        feedback("Something else","bubble.left","Feedback","What would you like to share?")
                    } label:{ Label("Leave feedback",systemImage:"bubble.left.and.bubble.right") }
                }.tint(.primary)
            }.listStyle(.insetGrouped).navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { dismiss() } } }
                .keepNavigationBarVisible()
                .overlay { if working { ProgressView().padding().background(.regularMaterial,in:Capsule()) } }
                .alert("openPod",isPresented:Binding(get:{!note.isEmpty},set:{if !$0 {note = ""}})) { Button("OK") {} } message:{Text(NSLocalizedString(note,comment:""))}
                .preferredColorScheme(appearance.scheme)
                .task {
                    guard let s else { return }
                    folder = s.library
                    files = media.downloads(s)
                    do {
                        let ping = try await s.get("ping")
                        info = "Connected · " + (ping.serverVersion ?? ping.version ?? "Navidrome")
                        folders = try await s.get("getMusicFolders").musicFolders?.musicFolder ?? []
                    } catch { info = error.localizedDescription }
                }
        }
    }
    func serverSection(_ server:Server) -> some View {
        Section("Server") {
            LabeledContent { Text(server.address).font(.footnote).textSelection(.enabled) } label: { Label("Address",systemImage:"link") }
            LabeledContent { Text(server.user) } label: { Label("Account",systemImage:"person") }
            Button { run {
                _ = try await server.get("ping")
                note = "Connected to Navidrome."
            } } label: { Label("Test connection",systemImage:"network") }
            Button { dismiss(); connect() } label: { Label("Change server",systemImage:"arrow.triangle.2.circlepath") }
            Button(role:.destructive) { dismiss(); disconnect() } label: { Label("Disconnect",systemImage:"rectangle.portrait.and.arrow.right") }
            Text(info.isEmpty ? NSLocalizedString("Checking connection…",comment:"") : info).font(.footnote)
            Picker(selection:$folder) {
                Text("All").tag("")
                ForEach(folders) { Text($0.name).tag($0.id) }
            } label: { Label("Music library",systemImage:"folder") }.onChange(of:folder) { _,value in
                UserDefaults.standard.set(value,forKey:"folder."+server.scope)
            }
            Picker(selection:$interval) {
                Text("Manual").tag(0); Text(Duration.seconds(900).formatted(.units(allowed:[.minutes]))).tag(15); Text("Hourly").tag(60)
            } label: { Label("Library refresh",systemImage:"arrow.clockwise") }
            Picker(selection:$sort) {
                Text("Server order").tag("")
                ForEach(["Song","Artist","Album","Genre"],id:\.self) { Text(NSLocalizedString($0,comment:"")) }
            } label: { Label("Default song order",systemImage:"arrow.up.arrow.down") }
        }
    }
    func libraryTools(_ server:Server) -> some View {
        Group {
            Section("Sync") {
                Button { confirmUpload = true } label: { Label("Save queue to Navidrome",systemImage:"square.and.arrow.down") }.disabled(player.queue.isEmpty)
                    .confirmationDialog("Replace the queue saved on Navidrome?",isPresented:$confirmUpload,titleVisibility:.visible) {
                        Button("Replace saved queue") {
                            let ids = player.queue.map(\.id)
                            let args = ["current":player.track?.id ?? "","position":String(Int(player.seconds*1000))]
                            run { try await server.post("savePlayQueue",args,"id",ids); note = "Queue saved." }
                        }
                    }
                Button {
                    run {
                        guard let q = try await server.get("getPlayQueue").playQueue,let songs = q.entry,!songs.isEmpty else { note = "No saved queue."; return }
                        player.setShuffle(false)
                        player.pendingSeek = (q.position ?? 0)/1000
                        player.start(songs,songs.firstIndex { $0.id == q.current } ?? 0,server)
                        dismiss()
                    }
                } label: { Label("Resume saved queue",systemImage:"play.circle") }
                Button { run {
                    marks = try await server.get("getBookmarks").bookmarks?.bookmark ?? []
                    if marks.isEmpty { note = "No bookmarks." }
                } } label: { Label("Load bookmarks",systemImage:"bookmark") }
                ForEach(marks,id:\.entry.id) { mark in
                    Button {
                        player.pendingSeek = mark.position/1000
                        player.start([mark.entry],0,server); dismiss()
                    } label: { Label(mark.entry.label+" · "+String(Int(mark.position/1000))+"s",systemImage:"bookmark.fill") }.swipeActions {
                        Button("Delete",role:.destructive) { run {
                            _ = try await server.get("deleteBookmark",["id":mark.entry.id])
                            marks.removeAll { $0.entry.id == mark.entry.id }
                        } }
                    }
                }
            }
            Section("Library tools") {
                Button { run {
                    lists = try await server.get("getPlaylists").playlists?.playlist ?? []
                    if lists.isEmpty { note = "Create a playlist with + in the inside library." }
                } } label: { Label("Manage playlists",systemImage:"music.note.list") }
                ForEach(lists) { list in
                    NavigationLink { PlaylistEditor(server:server,list:list) { lists = [] } } label: { Label(list.label,systemImage:"music.note.list") }
                }
                Button { run {
                    RadioFavorites.shared.use(server)
                    let loaded = try await server.get("getInternetRadioStations").internetRadioStations?.internetRadioStation ?? []
                    stations = RadioFavorites.shared.sorted(loaded)
                    if stations.isEmpty { note = "No radio stations configured on Navidrome." }
                } } label: { Label("Load internet radio",systemImage:"antenna.radiowaves.left.and.right") }
                if !stations.isEmpty {
                    ForEach(RadioFolder.folders(stations)) { folder in
                        NavigationLink {
                            List {
                                let contents = folder.stations(in:stations,favorites:radioFavorites.ids)
                                if contents.isEmpty { Label("Add to favorites",systemImage:"heart") }
                                radioButtons(contents,server)
                            }.navigationTitle(folder.title)
                        } label: {
                            Label(folder.title,systemImage:folder == .favorites ? "heart.fill" : "globe")
                        }
                    }
                }
                radioButtons(stations.filter { $0.info.code == nil },server)
            }
        }
    }
    func radioButtons(_ items:[Reply.Radio],_ server:Server) -> some View {
        ForEach(items) { station in
            Button { run { try player.station(station,server); dismiss() } } label:{
                VStack(alignment:.leading) { Text(station.displayName); if !station.tagLine.isEmpty { Text(station.tagLine).font(.caption) } }
            }
        }
    }
    func downloads(_ server:Server) -> some View {
        Section(NSLocalizedString("Offline · ",comment:"")+String(files.count)) {
            Toggle(isOn:Binding(get:{wifiOnly == 1},set:{wifiOnly = $0 ? 1:0})) { Label("Wi-Fi only downloads",systemImage:"wifi") }
            Toggle(isOn:$cache) { Label("Cache played songs on Wi-Fi",systemImage:"arrow.down.circle") }
            if cache {
                Picker(selection:$cap) {
                    ForEach([128,512,1024,4096],id:\.self) { Text("\($0) MB").tag($0) }
                } label: { Label("Cache limit",systemImage:"externaldrive") }.onChange(of:cap) { _,_ in media.trim(server) }
            }
            Button { media.trim(server,clear:true); note = "Cache cleared. Downloads kept." } label: { Label("Clear temporary cache",systemImage:"trash") }
            ForEach(files) { song in
                Button { player.start([song],0,server); dismiss() } label: { Label(song.label,systemImage:"music.note") }
                    .swipeActions { Button("Remove",role:.destructive) { run { try media.remove(server,song) } } }
            }
            Text("Long-press a library song to download its original file, or long-press an album or artist to download all of its songs or add them to a playlist. Downloads stay on this phone until removed.").font(.footnote)
        }.onChange(of:media.revision) { _,_ in files = media.downloads(server) }
    }
    func quality(_ title:String,_ icon:String,_ binding:Binding<Int>) -> some View {
        Picker(selection:binding) {
            Text("Original").tag(0)
            ForEach([96,128,160,192,256,320],id:\.self) { Text("\($0) kbps MP3").tag($0) }
        } label: { Label(NSLocalizedString(title,comment:""),systemImage:icon) }
    }
    var playback:some View {
        Group {
            Section("Audio") {
                LabeledContent { Text(media.wifi ? "Wi-Fi":"Cellular / other") } label: { Label("Network profile",systemImage:"wifi") }
                quality("Wi-Fi","wifi",$wifi); quality("Cellular / other","antenna.radiowaves.left.and.right",$mobile)
                Text("Original preserves lossless files when supported by the phone. Downloads take priority over streaming.").font(.footnote)
                Toggle(isOn:$normalize) { Label("ReplayGain normalization",systemImage:"slider.horizontal.3") }.onChange(of:normalize) { _,_ in player.adjustGain() }
                Toggle(isOn:$gapless) { Label("Preload next song for gapless playback",systemImage:"arrow.right.to.line") }.onChange(of:gapless) { _,_ in player.prepareNext() }
            }
            Section("Playback") {
                Toggle(isOn:$scrobble) { Label("Sync play history",systemImage:"clock.arrow.circlepath") }
                Text("Send a play to Navidrome after half a song or four minutes, whichever comes first.").font(.footnote)
                Picker(selection:Binding(get:{player.repeatOne ? 2 : player.repeatQueue ? 1:0},set:{ mode in
                    player.repeatOne = mode == 2; player.repeatQueue = mode == 1; player.prepareNext()
                })) { Text("Off").tag(0); Text("Queue").tag(1); Text("Song").tag(2) } label: { Label("Repeat",systemImage:"repeat") }
                Menu {
                    ForEach([15,30,45,60,90],id:\.self) { m in Button(Duration.seconds(m*60).formatted(.units(allowed:[.minutes]))) { player.sleep(m) } }
                    Button("Cancel timer") { player.sleep(0) }
                } label: { Label("Sleep timer",systemImage:"moon.zzz") }
                if let date = player.sleepUntil { Text(NSLocalizedString("Stops at ",comment:"") + date.formatted(date:.omitted,time:.shortened)) }
            }
        }
    }
    var style: some View {
        Section("Player") {
            Picker(selection:$lcd) { Text("Blue").tag(0); Text("Sage").tag(1); Text("Silver").tag(2) } label: { Label("LCD",systemImage:"rectangle.inset.filled") }
            Picker(selection:$wheel) { Text("Slow").tag(38); Text("Standard").tag(26); Text("Fast").tag(16) } label: { Label("Wheel sensitivity",systemImage:"dial.medium") }
            Toggle(isOn:Binding(get:{ hapticsEnabled && strength > 0 },set:{ enabled in
                hapticsEnabled = enabled
                if enabled && strength == 0 { strength = 100 }
            })) { Label("Haptics",systemImage:"iphone.radiowaves.left.and.right") }
            if hapticsEnabled && strength > 0 {
                Picker(selection:$strength) { Text("Light").tag(45); Text("Strong").tag(100) } label: { Label("Strength",systemImage:"slider.horizontal.3") }
                Button {
                    guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
                        note = "This device does not support haptics."; return
                    }
                    run {
                        let generator = UIImpactFeedbackGenerator(style:.heavy)
                        for _ in 0..<3 {
                            generator.prepare()
                            try await Task.sleep(for:.milliseconds(300))
                            generator.impactOccurred(intensity:Options.strength)
                        }
                        note = "If you didn’t feel three taps, enable Vibration in Settings → Accessibility → Touch and System Haptics in Sounds & Haptics."
                    }
                } label: { Label("Test haptics",systemImage:"waveform") }
            }
            Picker(selection:$art) { Text("Low").tag(200); Text("Standard").tag(600); Text("High").tag(1200) } label: { Label("Artwork",systemImage:"photo") }
        }
    }
    @Environment(\.openURL) private var openURL
    private func rateApp() {
        run {
            let result = try await AppTransaction.shared
            guard case .verified(let purchase) = result,
                  purchase.environment == .production,
                  let id = purchase.appID, id > 0,
                  let url = URL(string:"https://apps.apple.com/app/id\(id)?action=write-review") else {
                note = "Reviews are available in the App Store version of openPod."
                return
            }
            openURL(url)
        }
    }

    private func feedback(_ label:String,_ icon:String,_ category:String,_ question:String) -> some View {
        var url = URLComponents(string:"https://github.com/gruenwelt/openPod/issues/new")!
        url.queryItems = [URLQueryItem(name:"title",value:"[\(category)] "),
                          URLQueryItem(name:"body",value:"This issue will be public. Leave out server addresses, passwords, tokens and personal details.\n\n"+question)]
        return Link(destination:url.url!) { Label(NSLocalizedString(label,comment:""),systemImage:icon) }
    }
    private var aboutSection: some View {
        Section("About") {
            LabeledContent {
                Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
            } label: { Label("Version",systemImage:"info.circle") }
            Link(destination:URL(string:"https://github.com/gruenwelt/openPod")!) { Label("Source on GitHub",systemImage:"chevron.left.forwardslash.chevron.right") }
            NavigationLink {
                ScrollView { Text((try? String(contentsOf:Bundle.main.url(forResource:"License",withExtension:"txt") ?? URL.documentsDirectory,encoding:.utf8)) ?? "MIT License").padding() }.navigationTitle("License").keepNavigationBarVisible()
            } label: { Label("MIT license",systemImage:"doc.text") }
            Button(action:rateApp) { Label("Rate openPod",systemImage:"star") }.tint(.primary)
        }
    }
}

extension View {
    // Keep navigation titles and Done/Back buttons visible while lists scroll on iOS 27+.
    @ViewBuilder func keepNavigationBarVisible() -> some View {
        if #available(iOS 27.0, *) {
            toolbarMinimizationBehavior(.never, for: .navigationBar)
        } else {
            self
        }
    }
}
