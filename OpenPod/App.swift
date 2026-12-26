import SwiftUI
import UIKit
import CoreHaptics

@MainActor final class WheelFeedback: ObservableObject {
    private var tickGenerator: UIImpactFeedbackGenerator?
    private var pressGenerator: UIImpactFeedbackGenerator?
    private var edgeGenerator: UIImpactFeedbackGenerator?

    func attach(to view: UIView) {
        if #available(iOS 17.5, *) {
            tickGenerator = UIImpactFeedbackGenerator(style: .rigid, view: view)
            pressGenerator = UIImpactFeedbackGenerator(style: .heavy, view: view)
            edgeGenerator = UIImpactFeedbackGenerator(style: .medium, view: view)
        } else {
            tickGenerator = UIImpactFeedbackGenerator(style: .rigid)
            pressGenerator = UIImpactFeedbackGenerator(style: .heavy)
            edgeGenerator = UIImpactFeedbackGenerator(style: .medium)
        }
        prepare()
    }

    func prepare() {
        tickGenerator?.prepare()
        pressGenerator?.prepare()
        edgeGenerator?.prepare()
    }

    func tick() {
        if Options.strength > 0 { tickGenerator?.impactOccurred(intensity: 0.85 * Options.strength) }
        tickGenerator?.prepare()
    }

    func press() {
        if Options.strength > 0 { pressGenerator?.impactOccurred(intensity: Options.strength) }
        pressGenerator?.prepare()
    }

    /// Double tap that tells the user the list has reached its end and keeps turning.
    func edge() {
        guard Options.strength > 0 else { return }
        let intensity = 0.9 * Options.strength
        edgeGenerator?.impactOccurred(intensity: intensity)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            self?.edgeGenerator?.impactOccurred(intensity: intensity)
            self?.edgeGenerator?.prepare()
        }
    }
}

private struct FeedbackSurface: UIViewRepresentable {
    let feedback: WheelFeedback
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        feedback.attach(to: view)
        return view
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

typealias ViewState<Value> = SwiftUI.State<Value>
import AVFoundation
import Combine

@main struct OpenPodApp: App {
    @StateObject private var player = Player()
    var body: some Scene { WindowGroup { Deck(player:player) } }
}

@MainActor final class Player: ObservableObject {
    let audio = AVQueuePlayer()
    private var interruptions: AnyCancellable?
    private var resumeAfterInterruption = false

    init() {
        audio.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        interruptions = NotificationCenter.default.publisher(for:AVAudioSession.interruptionNotification)
            .receive(on:DispatchQueue.main)
            .sink { [weak self] notification in
                guard let self,
                      let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue:raw) else { return }
                if type == .began {
                    resumeAfterInterruption = playing
                    if playing { audio.pause(); playing = false; checkpoint() }
                } else if type == .ended {
                    let flags = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                    let resume = resumeAfterInterruption
                    resumeAfterInterruption = false
                    if resume && !playing && AVAudioSession.InterruptionOptions(rawValue:flags).contains(.shouldResume) {
                        toggle()
                    }
                }
            }
    }

    private func activateSession() throws {
        resumeAfterInterruption = false
        let session = AVAudioSession.sharedInstance()
        if session.category != .playback { try session.setCategory(.playback) }
        try session.setActive(true)
    }

    private lazy var lockControls = LockControls(player:self)
    func updateLockScreen() { lockControls.update(self) }
    @Published var repeatOne = false
    @Published var sleepUntil:Date?
    @Published var radio = false
    @Published var radioNowPlaying: String? { didSet { if radio { updateLockScreen() } } }
    private var radioMetadataTask: Task<Void,Never>?
    @Published var outputVolume:Float = 1 { didSet { adjustGain() } }
    var sleeper:Task<Void,Never>?
    var observer:Any?
    var listened = 0.0
    var lastTick = 0.0
    var submitted = false
    var lastSaved = -1
    func checkpoint() {
        guard !finished,recordedStart,!radio,let song = track,let server,seconds.isFinite else { return }
        let mark = ResumePoint(song:song,seconds:seconds)
        if let data = try? JSONEncoder().encode(mark) { Options.store.set(data,forKey:"resume."+server.scope) }
    }
    var pendingSeek = 0.0
    private var scrubTask: Task<Void,Never>?
    var upcoming:AVPlayerItem?
    var generation = UUID()
    func sleep(_ minutes:Int) {
        sleeper?.cancel()
        sleepUntil = minutes > 0 ? Date().addingTimeInterval(Double(minutes*60)) : nil
        guard minutes > 0 else { return }
        sleeper = Task {
            do { try await Task.sleep(for:.seconds(minutes*60)) } catch { return }
            resumeAfterInterruption = false; audio.pause(); playing = false; sleepUntil = nil
        }
    }
    func adjustGain() {
        let factor = Options.enabled("normalize") ? pow(10.0,(track?.replayGain?.trackGain ?? 0)/20) : 1
        audio.volume = min(1,outputVolume * Float(factor))
    }
    private var loadingItem: Task<Void,Never>?
    private var preparingNext: Task<Void,Never>?
    private var finished = false
    func prepareNext() {
        preparingNext?.cancel()
        if let upcoming, audio.currentItem !== upcoming { audio.remove(upcoming) }
        upcoming = nil
        guard Options.enabled("gapless"), !radio, !repeatOne, let server,queue.indices.contains(index+1),let current = audio.currentItem else { return }
        let song = queue[index+1]
        preparingNext = Task { [weak self] in
            guard let item = try? await Media.shared.playbackItem(server,song),
                  !Task.isCancelled, let self, self.audio.currentItem === current,
                  self.audio.canInsert(item,after:current) else { return }
            self.upcoming = item
            self.audio.insert(item,after:current)
        }
    }
    func syncTime() {
        guard !finished, let item = audio.currentItem, item !== upcoming else { return }
        let t = item.currentTime().seconds
        if t.isFinite { seconds = t }
    }
    func progress(_ t:Double) {
        guard !finished, t.isFinite, !radio,let server,let song = track else { return }
        recordStart()
        if recordedStart && Int(t)/5 != lastSaved {
            lastSaved = Int(t)/5
            checkpoint()
        }
        let delta = t-lastTick
        lastTick = t
        if delta > 0 && delta < 3 && playing { listened += delta }
        guard !submitted, listened >= min(240,(song.duration ?? 480)/2),listened > 0 else { return }
        submitted = true
        if Options.enabled("scrobble") {
            Task {
                do { _ = try await server.get("scrobble",["id":song.id,"submission":"true"]) }
                catch { issue = "Could not sync play: " + error.localizedDescription }
            }
        }
        if Options.enabled("cacheAudio") && Media.shared.wifi && Options.number("wifiRate",320) != 0 && !Media.shared.saved(server,song) {
            Task { try? await Media.shared.save(server,song,cache:true) }
        }
    }
    func station(_ station:Reply.Radio,_ s:Server) throws {
        let raw = station.streamUrl.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let url = URL(string:raw), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", let host = url.host, !host.isEmpty else {
            throw ConnectionIssue("Radio station has an invalid stream URL.")
        }
        try activateSession()
        checkpoint()
        reset(keepHistory: true)
        radio = true; server = s; track = Record(id:station.id,title:station.displayName)
        let item = AVPlayerItem(url:url)
        audio.insert(item,after:nil)
        watch(item)
        audio.play(); playing = true
        startRadioMetadata(url, id: station.id)
    }
    private func startRadioMetadata(_ url: URL, id: String) {
        stopRadioMetadata()
        radioMetadataTask = Task { [weak self] in
            var misses = 0
            while !Task.isCancelled {
                let received = await RadioMetadata.stream(for:url) { [weak self] title in
                    Task { @MainActor in
                        guard let self, self.radio, self.track?.id == id else { return }
                        self.radioNowPlaying = title
                    }
                }
                guard !Task.isCancelled else { break }
                if received { misses = 0 } else { misses += 1 }
                if misses >= 3 { break }
                do { try await Task.sleep(for:.seconds(received ? 3 : 15)) } catch { break }
            }
        }
    }
    private func stopRadioMetadata() {
        radioMetadataTask?.cancel()
        radioMetadataTask = nil
    }
    @Published var track: Record?
    @Published var playing = false { didSet { updateLockScreen() } }
    @Published var seconds = 0.0
    @Published var issue = ""
    @Published var queue = [Record]()
    @Published private(set) var shuffle = false
    private var originalPositions = [Int]()

    // Reorder only queue metadata. The current AVPlayerItem and clock stay intact.
    func setShuffle(_ enabled:Bool) {
        guard shuffle != enabled else { return }
        shuffle = enabled
        defer { prepareNext() }
        guard queue.indices.contains(index) else { return }
        if enabled {
            shuffleAroundCurrent()
        } else {
            let current = originalPositions[index]
            let restored = originalPositions.indices.sorted { originalPositions[$0] < originalPositions[$1] }
            queue = restored.map { queue[$0] }
            originalPositions = Array(queue.indices)
            index = current
        }
    }

    private func shuffleAroundCurrent() {
        let order = [index] + queue.indices.filter { $0 != index }.shuffled()
        originalPositions = order.map { originalPositions[$0] }
        queue = order.map { queue[$0] }
        index = 0
    }
    @Published var repeatQueue = false
    @Published var sessionPlays = [String:Record]()
    @Published var playRevision = 0
    var recordedStart = false
    func recordStart() {
        guard !radio, !recordedStart, audio.timeControlStatus == .playing, var song = track else { return }
        recordedStart = true
        song.played = ISO8601DateFormatter().string(from:Date())
        song.resultType = nil
        sessionPlays[song.id] = song
        playRevision &+= 1
    }
    var index = 0
    var server: Server?
    private var transition: AnyCancellable?
    var duration:Double {
        PlaybackTiming.duration(stream:audio.currentItem?.duration.seconds,metadata:track?.duration,elapsed:seconds)
    }
    var end: AnyCancellable?
    var status: AnyCancellable?

    func start(_ list: [Record], _ position: Int, _ source: Server) {
        stopScrub()
        radio = false
        stopRadioMetadata(); radioNowPlaying = nil
        queue = list
        server = source
        index = position
        originalPositions = Array(list.indices)
        if shuffle && queue.indices.contains(index) { shuffleAroundCurrent() }
        load()
    }
    func load() {
        guard let server, queue.indices.contains(index) else { return }
        #if os(iOS)
        do {
            try activateSession()
        } catch { issue = error.localizedDescription; return }
        #endif
        generation = UUID()
        if loadingItem != nil { pendingSeek = 0 }
        loadingItem?.cancel(); loadingItem = nil
        preparingNext?.cancel(); preparingNext = nil
        finished = false
        transition = nil; end = nil; status = nil
        upcoming = nil
        audio.removeAllItems()
        let song = queue[index]
        audio.pause()
        track = song; seconds = pendingSeek; recordedStart = false; playing = true
        loadingItem = Task { [weak self] in
            do {
                let item = try await Media.shared.playbackItem(server,song)
                guard !Task.isCancelled, let self else { return }
                self.loadingItem = nil
                self.audio.insert(item,after:nil)
                self.activate(item)
                if self.pendingSeek > 0 { self.seek(self.pendingSeek); self.pendingSeek = 0 }
                if self.playing { self.audio.play() }
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.loadingItem = nil; self.playing = false
                self.issue = "Stream failed. Check your connection and server transcoding."
            }
        }
    }
    func activate(_ item:AVPlayerItem) {
        recordedStart = false; lastSaved = -1
        track = queue[index]; seconds = 0; listened = 0; lastTick = 0; submitted = false
        adjustGain()
        if observer == nil {
            observer = audio.addPeriodicTimeObserver(forInterval:CMTime(seconds:1,preferredTimescale:600),queue:.main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let item = self.audio.currentItem, item !== self.upcoming else { return }
                    self.progress(item.currentTime().seconds)
                }
            }
        }
        watch(item)
        updateLockScreen()
        prepareNext()
    }
    func watch(_ item:AVPlayerItem) {
        generation = UUID()
        let token = generation
        // Queue advancement and end notifications can arrive in either order.
        transition = audio.publisher(for: \.currentItem, options:[.new])
            .receive(on:DispatchQueue.main).sink { [weak self] _ in
                guard let self, self.generation == token else { return }
                self.adoptNext()
            }
        end = NotificationCenter.default.publisher(for:AVPlayerItem.didPlayToEndTimeNotification,object:item)
            .receive(on:DispatchQueue.main).sink { [weak self] _ in
                guard let self, self.generation == token else { return }
                if self.radio { self.playing = false; return }
                if self.repeatOne { self.load(); return }
                if self.upcoming != nil {
                    self.adoptNext()
                } else { self.skip(1) }
            }
        status = item.publisher(for:\.status).receive(on:DispatchQueue.main).sink { [weak self] state in
            guard self?.generation == token else { return }
            if state == .failed { self?.issue = "Stream failed. Check your connection and server transcoding."; self?.playing = false }
        }
    }
    private func adoptNext() {
        guard let next = upcoming, audio.currentItem === next, queue.indices.contains(index+1) else { return }
        upcoming = nil
        index += 1
        activate(next)
    }
    func skip(_ delta: Int) {
        guard !queue.isEmpty else { return }
        if index + delta >= queue.count && repeatQueue {
            if shuffle && queue.count > 1 {
                shuffleAroundCurrent()
                let first = queue.removeFirst()
                queue.append(first)
                let position = originalPositions.removeFirst()
                originalPositions.append(position)
            }
            index = 0; load(); return
        }
        if index + delta >= queue.count {
            loadingItem?.cancel(); loadingItem = nil; pendingSeek = 0
            stopScrub()
            audio.pause()
            finished = true
            seconds = duration
            playing = false
            if let server { Options.store.removeObject(forKey:"resume."+server.scope) }
            return
        }
        index = max(0,index + delta)
        load()
    }
    func seek(_ value: Double) {
        guard !radio, value.isFinite else { return }
        seconds = max(0,min(duration > 0 ? duration : value,value))
        if loadingItem != nil { pendingSeek = seconds; return }
        if finished && audio.currentItem == nil {
            pendingSeek = seconds
            load()
            playing = false
            return
        }
        finished = false
        audio.seek(to:CMTime(seconds:seconds,preferredTimescale:600))
        updateLockScreen()
    }
    /// Repeatedly seeks the current track forward or backward while a wheel button is held.
    func beginScrub(_ direction: Int) {
        guard !radio, track != nil, duration > 0, duration.isFinite else { return }
        stopScrub()
        scrubTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, !self.radio, self.duration > 0 else { return }
                self.seek(self.seconds + Double(direction * 5))
                do { try await Task.sleep(for:.milliseconds(250)) } catch { break }
            }
        }
    }
    func stopScrub() {
        scrubTask?.cancel()
        scrubTask = nil
    }
    func toggle() {
        guard track != nil else { return }
        if loadingItem != nil { playing.toggle(); return }
        if (finished || audio.currentItem == nil) && !radio { load(); return }
        if playing { audio.pause(); checkpoint() } else {
            do { try activateSession(); audio.play() }
            catch { issue = error.localizedDescription; return }
        }
        playing.toggle()
    }
    func reset(keepHistory: Bool = false) {
        generation = UUID()
        if loadingItem != nil { pendingSeek = 0 }
        loadingItem?.cancel(); loadingItem = nil
        preparingNext?.cancel(); preparingNext = nil
        finished = false
        transition = nil; end = nil; status = nil
        stopRadioMetadata(); radioNowPlaying = nil
        stopScrub()
        resumeAfterInterruption = false
        sleep(0); radio = false; generation = UUID()
        if let observer { audio.removeTimeObserver(observer); self.observer = nil }
        audio.pause(); audio.removeAllItems(); upcoming = nil; pendingSeek = 0; seconds = 0
        track = nil; server = nil; queue = []; playing = false
        if !keepHistory { sessionPlays.removeAll() }
        originalPositions = []; shuffle = false; index = 0
    }
}

struct Page {
    var title: String
    var rows: [Record]
    var action: String
    var stations = [Reply.Radio]()
    var cursor = 0
    var radioFolder: RadioFolder = .root
    static func radio(_ stations:[Reply.Radio],folder:RadioFolder = .root,favorites:Set<String> = []) -> Page {
        let folders = folder == .root ? RadioFolder.folders(stations).map { Record(id:$0.id,name:$0.title) } : []
        let entries = folder.stations(in:stations,favorites:favorites).map {
            Record(id:$0.id,name:$0.displayName,artist:$0.tagLine.isEmpty ? nil : $0.tagLine)
        }
        return Page(title:folder.title,rows:folders+entries,action:"radio",stations:stations,radioFolder:folder)
    }
}
struct Deck: View {
    @ObservedObject var player: Player
    @AppStorage("appearance") private var appearance = PodTheme.system
    @AppStorage("welcomeComplete") private var welcomed = false
    @Environment(\.colorScheme) private var scheme
    private var dark:Bool { scheme == .dark }
    @ViewState private var preferences = false
    @ViewState private var demoTour = false
    @ViewState private var showAirPlay = false
    @ViewState private var prefsRevision = 0
    @ViewState private var toolsFor:Record?
    @ViewState private var pendingCollection: CollectionScope?
    @ViewState private var playlistRequest: CollectionScope?
    @ObservedObject private var media = Media.shared
    @AppStorage("lcd") private var lcd = 0
    @ViewState private var server = Vault.read()
    @ViewState private var signingIn = false
    @ViewState private var loginError = ""
    @ViewState private var address = ""
    @ViewState private var user = ""
    @ViewState private var password = ""
    static func menu(_ title:String,_ items:[String],_ cursor:Int = 0) -> Page {
        Page(title:title,rows:items.map { Record(id:$0,name:$0) },action:"menu",cursor:cursor)
    }
    @ViewState private var pages = [Deck.menu("openPod",["Playlists","Browse","Favorites","Radio","Search","Now playing","AirPlay","Settings"],1)]
    @ViewState private var busy = false
    @ViewState private var searching = false
    @ViewState private var query = ""
    @StateObject private var feedback = WheelFeedback()
    @ObservedObject private var radioFavorites = RadioFavorites.shared
    @ViewState private var angle: Double?
    @ViewState private var volumeUntil: Date?
    @ViewState private var artwork: URL?
    var page: Page { pages.last! }
    var ink:Color { dark ? Color(red:0.81,green:0.87,blue:1) : Color(red:0.19,green:0.17,blue:0.36) }
    @ViewState private var source = "Library"
    var body: some View {
        ZStack {
            LinearGradient(colors:dark ? [Color(white:0.18),Color(white:0.05)] : [Color.white,Color(white:0.89)],startPoint:.top,endPoint:.bottom).ignoresSafeArea()
            if !welcomed || demoTour {
                DemoTour {
                    let firstRun = !welcomed
                    welcomed = true
                    demoTour = false
                    if firstRun && server == nil { signingIn = true }
                }
            } else {
            Group {
                GeometryReader { geo in
                    if DuoLayout.showsLibrary(geo.size) {
                        InsideLibrary(player:player, server:server,
                            connect:{ signingIn = true },
                            preferences:{ preferences = true }, favoriteChanged:applyFavorite).id(prefsRevision)
                            .padding(geo.safeAreaInsets)
                    } else {
                    let landscape = geo.size.width > geo.size.height
                    let layout = landscape ? AnyLayout(HStackLayout(spacing:24)) : AnyLayout(VStackLayout(spacing:13))
                    let scale = landscape ? min(geo.size.width/610,geo.size.height/328) : min(geo.size.width/344,geo.size.height/500)
                    layout {
                        display.padding(6).frame(width:234,height:188)
                            .background(dark ? (lcd == 1 ? Color(red:0.11,green:0.18,blue:0.14) : lcd == 2 ? Color(white:0.13) : Color(red:0.07,green:0.11,blue:0.22)) : lcd == 1 ? Color(red:0.85,green:0.87,blue:0.74) : lcd == 2 ? Color(white:0.89) : Color(red:0.84,green:0.88,blue:1))
                            .clipShape(RoundedRectangle(cornerRadius:8))
                            .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(Color(white:0.46),lineWidth:2.6))
                        wheel.frame(width:272,height:272).colorInvertIfDark(dark)
                    }.offset(y:1).scaleEffect(scale)
                        .frame(width:geo.size.width,height:geo.size.height)
                        .disabled(busy).buttonStyle(.plain)
                    }
                }.ignoresSafeArea()
            }
            .allowsHitTesting(!modalVisible)
            .accessibilityHidden(modalVisible)
            }
            if modalVisible {
                Color.black.opacity(0.20).ignoresSafeArea()
                ViewThatFits(in:.vertical) {
                    panel.fixedSize(horizontal:false,vertical:true)
                    ScrollView { panel }.scrollDismissesKeyboard(.interactively)
                }
                .frame(maxWidth:316)
                .background(.regularMaterial,in:RoundedRectangle(cornerRadius:30))
                .overlay(RoundedRectangle(cornerRadius:30).stroke(.white.opacity(0.75),lineWidth:1))
                .shadow(color:.black.opacity(0.18),radius:18,y:6)
                .padding(16)
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .ignoresSafeArea(.container)
                .accessibilityAddTraits(.isModal)
            }
        }
        #if os(iOS)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        #endif
        .preferredColorScheme(appearance.scheme).tint(.blue)
        .onChange(of: appearance) { _, value in PodTheme.applyToWindows(value) }
        .sheet(isPresented:$showAirPlay) {
            VStack(spacing:12) {
                Text("AirPlay").font(.headline)
                AudioPicker().frame(width:64,height:64)
                Text("Tap the AirPlay icon to choose a speaker.").font(.subheadline)
                Button("Done") { showAirPlay = false }.buttonStyle(.bordered)
            }.presentationDetents([.height(240)])
        }
        .sheet(item:$toolsFor) { song in
            if let server { NavigationStack { TrackTools(player:player,s:server,song:song,showsDone:true,onRating:{ id,score in
                for p in pages.indices {
                    for i in pages[p].rows.indices where pages[p].rows[i].id == id { pages[p].rows[i].userRating = score }
                }
            }) } }
        }
        .sheet(item:$playlistRequest) { request in
            if let server {
                AddToPlaylistView(server:server, collection:request)
                    .preferredColorScheme(appearance.scheme)
            }
        }
        .confirmationDialog("",isPresented:Binding(get:{ pendingCollection != nil },set:{ if !$0 { pendingCollection = nil } }),titleVisibility:.hidden,presenting:pendingCollection) { request in
            Button(NSLocalizedString(request.playlistActionName,comment:"")) {
                pendingCollection = nil
                DispatchQueue.main.async { playlistRequest = request }
            }
            Button("Download locally") { pendingCollection = nil; startDownload(request) }
            Button("Cancel",role:.cancel) { pendingCollection = nil }
        } message: { request in
            Text(request.dialogTitle + "\n" + request.message)
        }
        .sheet(isPresented:$preferences,onDismiss:{
            prefsRevision += 1
            artwork = player.track?.coverArt.flatMap { server?.url("getCoverArt",["id":$0,"size":String(Options.number("art",600))]) }
        }) {
            Preferences(player:player,s:server,connect:{ signingIn = true },disconnect:{ openItem("Disconnect") },showDemo:{ if player.playing { player.toggle() }; demoTour = true })
        }
        .onChange(of:signingIn) { _,open in
            loginError = ""
            password = ""
            if open {
                address = server?.address ?? ""
                user = server?.user ?? ""
            }
        }
        .onReceive(Timer.publish(every:0.5,on:.main,in:.common).autoconnect()) { _ in
            player.recordStart()
            player.syncTime()
        }
        .onChange(of:player.track?.id) { _,_ in
            artwork = player.track?.coverArt.flatMap { server?.url("getCoverArt",["id":$0,"size":String(Options.number("art",600))]) }
        }
        .onAppear { radioFavorites.use(server) }
        .onChange(of:radioFavorites.ids) { _,_ in refreshRadioPages() }
        .onChange(of:server?.scope) { _,_ in radioFavorites.use(server) }
    }
    var modalVisible: Bool { signingIn || searching || !player.issue.isEmpty }

    var panel: some View {
        VStack(spacing:13) {
            if signingIn {
                Text("Navidrome").font(.headline)
                VStack(spacing:8) {
                    TextField("https://music.example.com",text:$address)
                        .keyboardType(.URL).textContentType(.URL).accessibilityLabel("Server address")
                    TextField("Username",text:$user).textContentType(.username)
                    SecureField("Password",text:$password).textContentType(.password)
                }.disabled(busy)
                if !loginError.isEmpty {
                    Text(loginError).font(.footnote).foregroundStyle(.red).textSelection(.enabled)
                } else {
                    Text(address.lowercased().hasPrefix("http:") ? "HTTP exposes login tokens. Use only on a trusted local network." : "Use your server address, including any port or base path.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Cancel") { signingIn = false }.buttonStyle(PanelButton())
                    Button(busy ? "Connecting…" : "Connect",action:connectServer)
                        .buttonStyle(PanelButton(primary:true))
                        .disabled(address.isEmpty || user.isEmpty || password.isEmpty)
                }.disabled(busy)
            } else if searching {
                Text("Search library").font(.headline)
                TextField("Song, artist or album",text:$query).submitLabel(.search)
                    .onSubmit { searching = false; searchLibrary() }
                HStack {
                    Button("Cancel") { searching = false }.buttonStyle(PanelButton())
                    Button("Search") { searching = false; searchLibrary() }.buttonStyle(PanelButton(primary:true))
                }
            } else {
                Text("openPod").font(.headline)
                Text(NSLocalizedString(player.issue,comment:"")).font(.subheadline).foregroundStyle(.secondary)
                Button("OK") { player.issue = "" }.buttonStyle(PanelButton())
            }
        }
        .multilineTextAlignment(.center).textFieldStyle(.roundedBorder)
        .autocorrectionDisabled().textInputAutocapitalization(.never)
        .padding(18).frame(maxWidth:.infinity)
    }

    struct PanelButton: ButtonStyle {
        var primary = false
        func makeBody(configuration:Configuration) -> some View {
            configuration.label.font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth:.infinity,minHeight:44)
                .foregroundStyle(primary ? Color.white : Color.primary)
                .background(primary ? Color.indigo : Color.gray.opacity(0.21),in:Capsule())
                .opacity(configuration.isPressed ? 0.6 : 1)
        }
    }

    func connectServer() {
        loginError = ""; busy = true
        Task {
            defer { busy = false }
            do {
                let s = try Server(address.trimmingCharacters(in:.whitespacesAndNewlines),user,password)
                _ = try await s.get("ping")
                player.reset()
                password = ""; prefsRevision += 1; server = s; signingIn = false; pages = [pages[0]]
                do { try Vault.save(s) }
                catch {
                    player.issue = "Connected for this session. Keychain couldn’t save this login (\((error as NSError).code)). A previous saved login may return on restart."
                }
            } catch { loginError = error.localizedDescription + " (\((error as NSError).code))" }
        }
    }
    @ViewBuilder var display: some View {
        VStack(spacing:0) {
            HStack(spacing:1) {
                TimelineView(.everyMinute) { clock in
                    Text(clock.date,style:.time).font(.system(size:11,weight:.bold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7)
                }.frame(width:51,alignment:.leading)
                Text(NSLocalizedString(page.title,comment:"")).font(.system(size:17,weight:.heavy)).lineLimit(1)
                    .minimumScaleFactor(0.66).frame(maxWidth:.infinity)
                HStack(spacing:3) {
                    if busy || media.batchName != nil { ProgressView() }
                    else if page.action == "playing", let song = player.track {
                        let favorite = player.radio ? radioFavorites.isFavorite(song.id) : song.starred != nil
                        Button { if player.radio { toggleRadioFavorite(song.id) } else { toggleFavorite(song) } } label: {
                            Image(systemName:favorite ? "heart.fill" : "heart").frame(width:23,height:23)
                        }.accessibilityLabel(favorite ? "Remove from favorites" : "Add to favorites")
                    }
                    else if player.track != nil { Button { now() } label:{ Image(systemName:"waveform") } }
                    BatteryGauge()
                }.frame(width:51,alignment:.trailing)
            }.frame(height:23).padding(.horizontal,4)
            Rectangle().frame(height:1)
            if page.action == "playing", let song = player.track {
                AsyncImage(url:artwork) { image in image.resizable().scaledToFit() } placeholder:{ Image(systemName:"music.note").font(.largeTitle) }
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                if player.radio { MovingLabel(value:song.label,size:16,bold:true) }
                else {
                    TrackPress(action:{toolsFor=song},hold:{feedback.press(); toolsFor=song}) {
                        MovingLabel(value:song.label,size:16,bold:true)
                    }
                }
                if player.radio, let now = player.radioNowPlaying {
                    MovingLabel(value:now,size:13).foregroundStyle(.secondary)
                } else {
                    MovingLabel(value:song.credit,size:13).foregroundStyle(.secondary)
                }
                if let deadline = volumeUntil {
                    HStack {
                        Image(systemName:player.outputVolume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        ProgressView(value:player.outputVolume).tint(ink)
                        Text(player.outputVolume.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
                    }.padding(.horizontal,8).frame(height:44)
                    .task(id:deadline) {
                        do { try await Task.sleep(for:.seconds(max(0,deadline.timeIntervalSinceNow))) } catch { return }
                        if volumeUntil == deadline { volumeUntil = nil }
                    }.onDisappear { volumeUntil = nil }
                } else if player.radio { Text("Live radio").font(.caption) } else {
                Slider(value:Binding(get:{player.seconds},set:{player.seek($0)}),in:0...max(1,player.duration))
                Text(String(format:"%d:%02d   /   %d:%02d",Int(player.seconds)/60,Int(player.seconds)%60,Int(player.duration)/60,Int(player.duration)%60)).monospacedDigit()
                }
            } else if page.radioFolder == .favorites && page.rows.isEmpty {
                Spacer()
                Label("Add to favorites",systemImage:"heart").font(.subheadline)
                Spacer()
            } else {
                HStack(spacing:2) {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing:0) {
                            ForEach(page.rows.indices,id:\.self) { i in
                                let item = page.rows[i]
                                let visibleLabel = page.action == "menu" ? NSLocalizedString(item.label,comment:"") : item.label
                                let canOpenTools = item.resultType == "Song" || (page.action == "songs" && item.resultType != "More")
                                TrackPress(action:{
                                    guard let current = page.rows.firstIndex(where:{ $0.id == item.id && $0.resultType == item.resultType }) else { return }
                                    feedback.press();select(current)
                                },hold:{
                                    if page.action == "radio", page.stations.contains(where:{ $0.id == item.id }) {
                                        feedback.press();toggleRadioFavorite(item.id)
                                    } else if let request=collectionTarget(for:item) {
                                        feedback.press();pendingCollection=request
                                    } else if canOpenTools {
                                        feedback.press();toolsFor=item
                                    }
                                }) {
                                    HStack(spacing:4) {
                                        VStack(alignment:.leading) {
                                            if i == page.cursor {
                                                MovingLabel(value:visibleLabel,size:17,heavy:true,tracking:0.6,leading:true)
                                            } else {
                                                Text(visibleLabel).font(.system(size:17,weight:.heavy)).tracking(0.6)
                                            }
                                            if page.action == "radio", player.radio, player.track?.id == item.id, let now = player.radioNowPlaying {
                                                if i == page.cursor {
                                                    MovingLabel(value:now,size:12,leading:true)
                                                } else {
                                                    Text(now).font(.caption)
                                                }
                                            } else if let artist = item.resultType ?? item.artist { Text(artist).font(.caption) }
                                        }.lineLimit(1).frame(maxWidth:.infinity,alignment:.leading)
                                        if item.starred != nil && (page.action == "songs" || item.resultType == "Song") {
                                            Image(systemName:"heart.fill").font(.caption).accessibilityLabel("Favorite")
                                        }
                                        if page.action == "radio", item.id == RadioFolder.favorites.id || radioFavorites.isFavorite(item.id) {
                                            Image(systemName:"heart.fill").font(.caption).accessibilityLabel("Favorite radio station")
                                        }
                                        if page.action == "menu" && item.label == "Shuffle songs" && player.shuffle {
                                            Image(systemName:"shuffle").accessibilityLabel("Shuffle on")
                                        }
                                        Image(systemName:page.action == "songs" && item.resultType != "More" ? "play.fill":"chevron.right").font(.system(size:11,weight:.heavy))
                                    }.padding(.horizontal,7).frame(minHeight:25).background(i == page.cursor ? ink : Color.clear).foregroundStyle(i == page.cursor ? (dark ? Color.black : Color.white) : ink)
                                }.id(i)
                            }
                        }
                    }.scrollIndicators(.hidden).task(id:page.cursor) { await Task.yield(); if !Task.isCancelled { reader.scrollTo(page.cursor,anchor:.center) } }
                }.id(pages.count)
                GeometryReader { bar in
                    let h = bar.size.height
                    let thumb = h * min(0.66,6 / CGFloat(max(1,page.rows.count)))
                    Rectangle().strokeBorder(ink,lineWidth:1.4)
                    Rectangle().fill(ink).frame(width:6,height:thumb)
                        .offset(x:2,y:2 + (h-thumb-4)*CGFloat(max(0,page.cursor-2))/CGFloat(max(1,page.rows.count-3)))
                }.frame(width:10)
                }
            }
        }.foregroundStyle(ink)
    }
    func silver(_ v:Double) -> Color { Color(red:v,green:v+0.02,blue:v+0.035) }
    var wheel: some View {
        GeometryReader { geo in
            let d = min(geo.size.width,geo.size.height)
            ZStack {
                WheelFace()
                Button { feedback.press(); if pages.count > 1 { pages.removeLast() } } label: { WheelMark(kind:.menu) }
                    .offset(y:-d*0.447).accessibilityLabel("Menu")
                HoldButton(action:{ feedback.press(); player.skip(-1) },
                           hold:{ feedback.press(); player.beginScrub(-1) },
                           release:{ player.stopScrub() }) { WheelMark(kind:.previous) }
                    .offset(x:-d*0.447).accessibilityLabel("Previous")
                HoldButton(action:{ feedback.press(); player.skip(1) },
                           hold:{ feedback.press(); player.beginScrub(1) },
                           release:{ player.stopScrub() }) { WheelMark(kind:.next) }
                    .offset(x:d*0.447).accessibilityLabel("Next")
                Button { feedback.press(); player.toggle() } label: { WheelMark(kind:.playPause) }
                    .offset(y:d*0.447).accessibilityLabel("Play or pause")
                HoldButton(action:{ feedback.press(); select(page.cursor) },
                           hold:{
                               guard let target = toolsTarget() else { return }
                               feedback.press()
                               toolsFor = target
                           }) {
                    Circle().fill(.linearGradient(colors:[.white,Color(white:0.94),Color(white:0.86),Color(white:0.75)],startPoint:.topTrailing,endPoint:.bottomLeading))
                        .overlay(Circle().strokeBorder(.white.opacity(0.75),lineWidth:1.1))
                        .overlay(Circle().stroke(Color(white:0.62),lineWidth:0.95))
                        .frame(width:d*0.278,height:d*0.278)
                        .shadow(color:.white,radius:1,y:1)
                }.accessibilityLabel("Select")
                    .accessibilityValue(Text(verbatim: wheelValue))
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: adjustWheel(1)
                        case .decrement: adjustWheel(-1)
                        @unknown default: break
                        }
                    }
                    .accessibilityActions {
                        if let song = toolsTarget() {
                            Button("Track tools") { toolsFor = song }
                        } else if page.action == "radio", page.rows.indices.contains(page.cursor) {
                            let id = page.rows[page.cursor].id
                            if page.stations.contains(where:{ $0.id == id }) {
                                Button(radioFavorites.isFavorite(id) ? "Remove from favorites" : "Add to favorites") {
                                    toggleRadioFavorite(id)
                                }
                            }
                        }
                    }
            }.frame(width:d,height:d).foregroundStyle(Color(red:0.62,green:0.63,blue:0.66)).font(.system(size:12,weight:.bold,design:.rounded))
            .background(FeedbackSurface(feedback:feedback))
            .simultaneousGesture(DragGesture(minimumDistance:6).onChanged { v in
                let x = v.location.x-d/2, y = v.location.y-d/2
                guard hypot(x,y)>d*0.21 else { angle = nil; return }
                let a = Double(atan2(y,x))
                guard let old = angle else { feedback.prepare(); angle = a; return }
                let delta = atan2(sin(a-old),cos(a-old))
                if abs(delta)>Double(Options.number("wheel",26))/100 {
                    angle = a
                    adjustWheel(delta > 0 ? 1 : -1)
                }
            }.onEnded { _ in angle = nil })
            .frame(maxWidth:.infinity,maxHeight:.infinity)
        }.aspectRatio(1,contentMode:.fit)
    }
    private var wheelValue: String {
        if page.action == "playing" {
            return NSLocalizedString("Volume",comment:"") + " " + Double(player.outputVolume).formatted(.percent.precision(.fractionLength(0)))
        }
        guard page.rows.indices.contains(page.cursor) else { return "" }
        let item = page.rows[page.cursor]
        return page.action == "menu" ? NSLocalizedString(item.label,comment:"") : item.label
    }

    private func adjustWheel(_ step: Int) {
        if page.action == "playing" {
            let before = player.outputVolume
            player.outputVolume = min(20,max(0,(before * 20).rounded() + Float(step))) / 20
            volumeUntil = Date().addingTimeInterval(1.5)
            if player.outputVolume != before { feedback.tick() }
        } else {
            let next = max(0,min(page.rows.count-1,page.cursor+step))
            if next != page.cursor {
                pages[pages.count-1].cursor = next
                feedback.tick()
            } else if !page.rows.isEmpty {
                feedback.edge()
            }
        }
    }
    func toolsTarget() -> Record? {
        if page.action == "playing" { return player.radio ? nil : player.track }
        guard page.rows.indices.contains(page.cursor) else { return nil }
        let item = page.rows[page.cursor]
        let canOpenTools = item.resultType == "Song" || (page.action == "songs" && item.resultType != "More")
        return canOpenTools ? item : nil
    }
    func now() {
        guard player.track != nil else { player.issue = "Choose a song first."; return }
        if page.action != "playing" { pages.append(Page(title:"Now playing",rows:[],action:"playing")) }
    }
    func select(_ i:Int) {
        if page.action == "playing" { player.toggle(); return }
        guard page.rows.indices.contains(i) else { return }
        pages[pages.count-1].cursor = i
        let row = page.rows[i]
        switch page.action {
        case "radio":
            if page.radioFolder == .root, let folder = RadioFolder.folders(page.stations).first(where:{ $0.id == row.id }) {
                pages.append(Page.radio(page.stations,folder:folder,favorites:radioFavorites.ids))
                return
            }
            guard let server,let station=page.stations.first(where:{$0.id==row.id}) else { return }
            do { try player.station(station,server); now() }
            catch { player.issue = error.localizedDescription }
        case "menu": openItem(row.label)
        case "artists": fetch("getArtist",row.label,["id":row.id])
        case "genres": fetch("getAlbumList2",row.label,["type":"byGenre","genre":row.id,"size":"500"])
        case "albums": fetch("getAlbum",row.label,["id":row.id])
        case "lists": fetch("getPlaylist",row.label,["id":row.id])
        case "songs","results":
            if row.resultType == "More" {
                fetch("search3","Songs",["query":"","songOffset":row.id,"songCount":"201","albumCount":"0","artistCount":"0"])
                return
            }
            if row.resultType == "Artist" { fetch("getArtist",row.label,["id":row.id]); return }
            if row.resultType == "Album" { fetch("getAlbum",row.label,["id":row.id]); return }
            guard let server else { return }
            let songs = page.rows.filter { $0.resultType == nil || $0.resultType == "Song" }
            player.start(songs,page.action == "results" ? i - (page.rows.count - songs.count) : i,server)
            now()
        default: break
        }
    }

    func applyFavorite(_ id:String,_ stamp:String?) {
        player.sessionPlays[id]?.starred = stamp
        for index in player.queue.indices where player.queue[index].id == id {
            player.queue[index].starred = stamp
        }
        if player.track?.id == id { player.track?.starred = stamp }
        for p in pages.indices where ["songs","results"].contains(pages[p].action) {
            for i in pages[p].rows.indices where pages[p].rows[i].id == id {
                pages[p].rows[i].starred = stamp
            }
        }
    }

    func collectionTarget(for item:Record) -> CollectionScope? {
        guard !item.id.isEmpty else { return nil }
        if page.action == "albums" || item.resultType == "Album" { return .album(id:item.id,name:item.label) }
        if page.action == "artists" || item.resultType == "Artist" { return .artist(id:item.id,name:item.label) }
        return nil
    }
    func startDownload(_ request:CollectionScope) {
        guard let server else { return }
        feedback.press()
        Task {
            do { _ = try await Media.shared.download(server,request) }
            catch { player.issue = error.localizedDescription }
        }
    }

    func toggleRadioFavorite(_ id:String) {
        radioFavorites.toggle(id)
    }

    func refreshRadioPages() {
        for p in pages.indices where pages[p].action == "radio" {
            let current = pages[p].rows.indices.contains(pages[p].cursor) ? pages[p].rows[pages[p].cursor].id : nil
            let sorted = radioFavorites.sorted(pages[p].stations)
            let previous = pages[p].cursor
            pages[p] = Page.radio(sorted,folder:pages[p].radioFolder,favorites:radioFavorites.ids)
            if let current, let index = pages[p].rows.firstIndex(where:{ $0.id == current }) { pages[p].cursor = index }
            else { pages[p].cursor = min(previous,max(0,pages[p].rows.count-1)) }
        }
    }

    func toggleFavorite(_ song:Record) {
        guard let server, !busy else { return }
        busy = true
        let adding = song.starred == nil
        Task {
            defer { busy = false }
            do {
                _ = try await server.get(adding ? "star" : "unstar",["id":song.id])
                let stamp = adding ? ISO8601DateFormatter().string(from:Date()) : nil
                applyFavorite(song.id,stamp)
            } catch { player.issue = error.localizedDescription }
        }
    }

    func searchLibrary() {
        let term = query.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        fetch("search3",term,["query":term,"artistCount":"15","albumCount":"25","songCount":"100"])
    }

    func openItem(_ item:String) {
        switch item {
        case "Library": break
        case "Browse":
            pages.append(Self.menu(item,["Artists","Albums","Songs","Genres","Downloads","Recently added","Recently played","Most played","Shuffle songs"]))
        case "Favorites": pages.append(Self.menu(item,["Favorite songs","Favorite albums","Favorite artists"]))
        case "AirPlay": showAirPlay = true
        case "Settings": preferences = true
        case "Track tools":
            if player.radio { preferences = true } else { toolsFor = player.track }
        case "Disconnect":
            player.reset(); prefsRevision += 1; self.server = nil; query = ""; pages = [pages[0]]; source = "Library"
            do { try Vault.clear() }
            catch { player.issue = "Disconnected, but Keychain couldn’t remove the saved login (\((error as NSError).code)). It may return on restart." }
        case "Now playing":
            if player.radio { now(); return }
            guard player.track != nil else { player.issue = "Choose a song or use Browse → Shuffle songs."; return }
            pages.append(Self.menu(item,["Player","Track tools","Play queue","Shuffle songs"]))
        case "Player": now()
        case "Play queue":
            guard !player.queue.isEmpty else { player.issue = "Choose a song first."; return }
            pages.append(Page(title:item,rows:player.queue,action:"songs",cursor:player.index))
        default:
            guard server != nil else { signingIn = true; return }
            if item == "Recently added" || item == "Recently played" {
                fetch("recentSongs",item,["type":item == "Recently played" ? "recent":"newest"])
                return
            }
            let types = ["Albums":"alphabeticalByName","Most played":"frequent"]
            if let type = types[item] { fetch("getAlbumList2",item,["type":type,"size":"500"]); return }
            switch item {
            case "Radio": fetch("getInternetRadioStations",item)
            case "Downloads":
                guard let server else { return }
                let files = Media.shared.downloads(server)
                if files.isEmpty { player.issue = "Choose Track tools or long-press a song in the inside library to download it." }
                else { pages.append(Page(title:item,rows:files,action:"songs")) }
            case "Artists": fetch("getArtists",item)
            case "Genres": fetch("getGenres",item)
            case "Songs": fetch("search3",item,["query":"","songCount":"201","albumCount":"0","artistCount":"0"])
            case "Playlists": fetch("getPlaylists",item)
            case "Favorite songs","Favorite albums","Favorite artists": fetch("getStarred2",item)
            case "Shuffle songs":
                if player.track == nil && !player.shuffle { fetch("getRandomSongs",item,["size":"50"]) }
                else { player.setShuffle(!player.shuffle) }
            case "Search": searching = true
            default: break
            }
        }
    }
    func fetch(_ method:String,_ title:String,_ args:[String:String] = [:]) {
        guard let server else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                if method == "getInternetRadioStations" {
                    radioFavorites.use(server)
                    let stations = radioFavorites.sorted(try await server.radioStations())
                    guard self.server?.scope == server.scope else { return }
                    guard !stations.isEmpty else { player.issue = "No radio stations configured on Navidrome."; return }
                    pages.append(Page.radio(stations))
                    return
                }
                if method == "recentSongs" {
                    let played = args["type"] == "recent"
                    var tracks = try await server.recentSongs(played:played)
                    if played { tracks = Server.orderedSongs(Array(player.sessionPlays.values) + tracks,played:true) }
                    guard !tracks.isEmpty else { player.issue = "No recent songs found."; return }
                    pages.append(Page(title:title,rows:tracks,action:"songs"))
                    return
                }
                let r = try await server.get(method,args)
                var action = "songs"
                var rows: [Record] = []
                switch method {
                case "ping": player.issue = "Connected to Navidrome."; return
                case "getArtists": action = "artists"; rows = r.artistRows
                case "getArtist": action = "albums"; rows = r.artist?.album ?? []
                case "getGenres": action = "genres"; rows = r.genreRows
                case "getAlbumList2":
                    action = "albums"
                    rows = r.albumList2?.album ?? []
                    while rows.count > 0 && rows.count % 500 == 0 {
                        var next = args
                        next["offset"] = String(rows.count)
                        let more = try await server.get(method,next).albumList2?.album ?? []
                        guard !more.isEmpty, more.first?.id != rows.first?.id else { break }
                        rows += more
                    }
                case "getPlaylists": action = "lists"; rows = r.playlists?.playlist ?? []
                case "getPlaylist": rows = r.playlist?.entry ?? []
                case "getAlbum": rows = r.album?.song ?? []
                case "getStarred2":
                    if title == "Favorite albums" { action = "albums"; rows = r.starred2?.album ?? [] }
                    else if title == "Favorite artists" { action = "artists"; rows = r.starred2?.artist ?? [] }
                    else { rows = r.starred2?.song ?? [] }
                case "search3":
                    if args["query"] == "" {
                        rows = r.searchResult3?.song ?? []
                        if rows.count > 200 {
                            rows = Array(rows.prefix(200))
                            let offset = Int(args["songOffset"] ?? "0") ?? 0
                            rows.append(Record(id:String(offset+200),name:"Next 200 songs",resultType:"More"))
                        }
                    } else { action = "results"; rows = r.searchRows }
                default: rows = r.randomSongs?.song ?? []
                }
                guard !rows.isEmpty else {
                    player.issue = method == "getPlaylist" ? "Browse any track, album or artist and add them to the playlist" : "No results found."
                    return
                }
                if method == "getRandomSongs" { player.setShuffle(true); player.start(rows,0,server); now() }
                else { pages.append(Page(title:title,rows:rows,action:action)) }
            } catch { player.issue = error.localizedDescription }
        }
    }
}


private struct BatteryGauge: View {
    @ViewState private var level: Float = -1
    @ViewState private var charging = false
    private func refresh() {
        level = UIDevice.current.batteryLevel
        charging = UIDevice.current.batteryState == .charging
    }
    var body: some View {
        HStack(spacing:1) {
            ForEach(0..<5,id:\.self) { i in
                Rectangle().frame(width:3,height:8)
                    .opacity(Float(i) < level * 5 ? 1:0.12)
            }
        }.padding(1).border(.primary.opacity(0.7))
            .overlay(alignment:.trailing) { Rectangle().frame(width:2,height:5).offset(x:2) }
            .overlay {
                if level < 0 { Text("?").font(.system(size:10,weight:.bold)) }
                else if charging { Image(systemName:"bolt.fill").font(.system(size:10)).foregroundStyle(.yellow).shadow(radius:1) }
            }
            .accessibilityLabel(level < 0 ? "Battery unavailable" : "Battery \(Int(level * 100)) percent" + (charging ? ", charging" : ""))
            .onAppear { UIDevice.current.isBatteryMonitoringEnabled = true; refresh() }
            .onDisappear { UIDevice.current.isBatteryMonitoringEnabled = false }
            .onReceive(NotificationCenter.default.publisher(for:UIDevice.batteryLevelDidChangeNotification)) { _ in refresh() }
            .onReceive(NotificationCenter.default.publisher(for:UIDevice.batteryStateDidChangeNotification)) { _ in refresh() }
            .onReceive(NotificationCenter.default.publisher(for:UIApplication.didBecomeActiveNotification)) { _ in refresh() }
    }
}
