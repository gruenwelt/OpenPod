import SwiftUI
import AVFoundation
import AVKit

struct AudioPicker: UIViewRepresentable {
    func makeUIView(context:Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.activeTintColor = .systemBlue
        picker.tintColor = .label
        picker.prioritizesVideoDevices = false
        return picker
    }
    func updateUIView(_ picker:AVRoutePickerView, context:Context) {}
}

extension Record {
    var credit: String {
        [artist,album].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator:" · ")
    }
}

struct MovingLabel: View {
    let value:String
    let size:CGFloat
    var bold = false
    var heavy = false
    var tracking:CGFloat = 0
    var leading = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var width:CGFloat = 0
    @ViewState private var start = Date()

    var body: some View {
        let weight:Font.Weight = heavy ? .heavy : bold ? .bold : .regular
        let label = Text(value).font(.system(size:size,weight:weight)).tracking(tracking).lineLimit(1)
        GeometryReader { geo in
            let travel = max(0,width - geo.size.width)
            ZStack {
                label.fixedSize().hidden().background {
                    GeometryReader { measure in
                        Color.clear.onChange(of:measure.size.width,initial:true) { _,w in
                            width = w
                            start = Date()
                        }
                    }
                }
                if travel > 0.5 && !reduceMotion {
                    TimelineView(.animation(minimumInterval:1.0/30)) { tick in
                        let duration = Double(travel)/26
                        let phase = tick.date.timeIntervalSince(start).truncatingRemainder(dividingBy:2*duration+3)
                        let distance = max(0,min(duration,min(phase-1.5,2*duration+3-phase)))
                        label.fixedSize().frame(width:geo.size.width,alignment:.leading)
                            .offset(x:-CGFloat(distance*26))
                    }
                } else {
                    label.frame(width:geo.size.width,alignment:leading ? .leading : .center)
                }
            }.frame(width:geo.size.width,height:geo.size.height).clipped()
        }.frame(height:size+4).id(value)
    }
}


private struct BrushedMetal: View {
    @Environment(\.colorScheme) var scheme
    var body: some View {
        LinearGradient(colors:(scheme == .dark ? [0.12,0.19,0.24,0.19,0.12] : [0.69,0.83,0.92,0.80,0.68]).map { Color(white:$0) },startPoint:.leading,endPoint:.trailing)
            .overlay {
                Canvas { ctx,size in
                    for y in 0..<Int(size.height*2) {
                        let f = sin(Double(y)*172.65)*439.37
                        let x = (f-floor(f))*size.width
                        let shade = (sin(f)>0 ? Color.white : Color.primary).opacity(0.085)
                        ctx.fill(Path(CGRect(x:0,y:Double(y)/2,width:size.width,height:0.5)),
                                 with:.linearGradient(Gradient(colors:[.clear,shade,.clear]),startPoint:CGPoint(x:x-size.width*0.65,y:0),endPoint:CGPoint(x:x+size.width*0.65,y:0)))
                    }
                }
            }
    }
}

struct InsideLibrary: View {
    @ObservedObject var player: Player
    let server: Server?
    let connect: () -> Void
    var preferences:()->Void = {}
    @Environment(\.colorScheme) private var scheme
    private var dark:Bool { scheme == .dark }
    private var paper:Color { Color(.systemBackground) }
    @ObservedObject var media = Media.shared
    @ObservedObject private var radioFavorites = RadioFavorites.shared
    @ViewState private var toolSong:Record?
    @ViewState private var playlistRequest:CollectionScope?
    @AppStorage("defaultSort") var defaultSort = ""
    @AppStorage("interval") var interval = 0
    var favoriteChanged: (String,String?) -> Void = { _,_ in }
    @ViewState private var changing = Set<String>()
    @ViewState private var creating = false
    @ViewState private var playlistName = ""
    @ViewState private var firstSong: Record?
    @ViewState private var savingList = false
    @ViewState var tracks = [Record]()
    @ViewState var playlists = [Record]()
    @ViewState private var selection = "Navidrome"
    @ViewState private var artist = ""
    @ViewState private var album = ""
    @ViewState private var query = ""
    @ViewState private var browsing = true
    @ViewState private var sortKey = ""
    @ViewState private var ascending = true
    @ViewState private var loading = false
    @ViewState private var refresh = 0
    @ViewState private var message = ""
    private let blue = Color(red:0.39,green:0.25,blue:0.76)
    private let edge = Color(white:0.38)
    private var chrome: LinearGradient {
        LinearGradient(colors:dark ? [Color(white:0.32),Color(white:0.19)] : [.white,Color(white:0.95),Color(white:0.82)],startPoint:.top,endPoint:.bottom)
    }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing:6) {
                HStack(spacing:5) {
                    Image("WheelLogo").resizable().scaledToFit().frame(width:14,height:18)
                        .foregroundStyle(dark ? Color.white : blue).accessibilityHidden(true)
                    Text("openPod").font(.system(size:14,weight:.semibold,design:.rounded))
                }.padding(.top,4)
                toolbar
                HStack(spacing:8) {
                    sidebar.frame(width:max(142,geo.size.width*0.19))
                    workspace
                }
                footer.padding(.horizontal,32).padding(.bottom,5)
            }.padding(.horizontal,10).padding(.bottom,8)
                .font(.system(size:13)).buttonStyle(.plain)
        }
        .background(BrushedMetal().ignoresSafeArea())
        .onAppear { sortKey = defaultSort; radioFavorites.use(server) }
        .onChange(of:server?.scope) { _,_ in radioFavorites.use(server) }
        .alert("New Navidrome playlist",isPresented:$creating) {
            TextField("Playlist name",text:$playlistName)
            Button("Cancel",role:.cancel) {}
            Button("Create") { createPlaylist() }.disabled(playlistName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        } message: { Text(firstSong.map { "Start with " + $0.label } ?? "Long-press a song to add it later.") }
        .onChange(of:player.playRevision) { _,_ in
            if selection == "Recently Played" { tracks = Server.orderedSongs(Array(player.sessionPlays.values) + tracks,played:true) }
        }
        .sheet(item:$toolSong,onDismiss:{ refresh += 1 }) { song in
            if let server { NavigationStack { TrackTools(player:player,s:server,song:song,showsDone:true,onRating:{ id,score in
                for i in tracks.indices where tracks[i].id == id { tracks[i].userRating = score }
            }) } }
        }
        .sheet(item:$playlistRequest) { request in
            if let server {
                AddToPlaylistView(server:server, collection:request) { list,_ in
                    if let index = playlists.firstIndex(where:{ $0.id == list.id }) { playlists[index] = list }
                    else { playlists.append(list) }
                    if selection == "list:" + list.id { refresh += 1 }
                }
            }
        }
        .task(id:interval) {
            guard interval > 0 else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(interval*60)) } catch { return }
                if !loading && selection == "Navidrome" { refresh += 1 }
            }
        }
        .onChange(of:media.revision) { _,_ in if selection == "Downloads" { refresh += 1 } }
        .task(id:refresh) { await load() }
    }

    func download(_ scope:CollectionScope) {
        guard let server else { return }
        Task { do { _ = try await media.download(server,scope) } catch { player.issue = error.localizedDescription } }
    }
    func heart(_ song:Record) {
        guard let server, changing.insert(song.id).inserted else { return }
        Task {
            defer { changing.remove(song.id) }
            do {
                let add = song.starred == nil
                _ = try await server.get(add ? "star":"unstar",["id":song.id])
                let stamp = add ? ISO8601DateFormatter().string(from:Date()) : nil
                favoriteChanged(song.id,stamp)
                for i in tracks.indices where tracks[i].id == song.id { tracks[i].starred = stamp }
                if !add && selection == "Favorites" { tracks.removeAll { $0.id == song.id } }
            } catch { player.issue = error.localizedDescription }
        }
    }

    func newList(_ song:Record? = nil) {
        guard server != nil else { connect(); return }
        firstSong = song
        playlistName = ""
        creating = true
    }

    func createPlaylist() {
        guard let server, !savingList else { return }
        let name = playlistName.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var args = ["name":name]
        args["songId"] = firstSong?.id
        savingList = true
        Task {
            defer { savingList = false }
            do {
                _ = try await server.get("createPlaylist",args)
                let updated = try await server.get("getPlaylists")
                playlists = updated.playlists?.playlist ?? []
            } catch { player.issue = error.localizedDescription }
        }
    }

    func appendSong(_ song:Record,to list:Record) {
        guard let server, !savingList else { return }
        savingList = true
        Task {
            defer { savingList = false }
            do {
                _ = try await server.get("updatePlaylist",["playlistId":list.id,"songIdToAdd":song.id])
                if selection == "list:"+list.id { refresh += 1 }
            } catch { player.issue = error.localizedDescription }
        }
    }

    func roundControl(_ icon:String,_ title:String,_ size:CGFloat = 36,hold:(() -> Void)? = nil,release:(() -> Void)? = nil,_ action:@escaping () -> Void) -> some View {
        HoldButton(action:action,hold:hold,release:release) {
            Image(systemName:icon).font(.system(size:size*0.37,weight:.bold)).foregroundStyle(Color(white:0.29))
                .frame(width:size,height:size)
                .background(.linearGradient(colors:[Color(white:0.73),Color(white:0.9),.white],startPoint:.top,endPoint:.bottom),in:Circle())
                .overlay(Circle().stroke(edge,lineWidth:1))
                .padding(4).background(.linearGradient(colors:[edge,.white],startPoint:.top,endPoint:.bottom),in:Circle())
        }.accessibilityLabel(title)
    }

    var toolbar: some View {
        GeometryReader { geo in
            let side = min(226, max(168,geo.size.width * 0.27))
            HStack(spacing:8) {
                VStack(spacing:0) {
                HStack(spacing:-3) {
                    roundControl("backward.fill","Previous",hold:{ player.beginScrub(-1) },release:{ player.stopScrub() }) { player.skip(-1) }
                    roundControl(player.playing ? "pause.fill":"play.fill","Play or pause",44) {
                        if player.track == nil { play(0) } else { player.toggle() }
                    }
                    roundControl("forward.fill","Next",hold:{ player.beginScrub(1) },release:{ player.stopScrub() }) { player.skip(1) }
                }
                HStack(spacing:3) {
                    Image(systemName:"speaker.fill")
                    Slider(value:$player.outputVolume,in:0...1)
                        .tint(.secondary).accessibilityLabel("openPod volume")
                    Image(systemName:"speaker.wave.3.fill")
                }.font(.system(size:10)).frame(width:160,height:28).scaleEffect(0.82).frame(width:134)
                }.frame(width:side,alignment:.leading)
                Spacer(minLength:0)
            VStack(spacing:1) {
                if let song = player.track {
                    if player.radio { MovingLabel(value:song.label,size:13,bold:true) }
                    else {
                        TrackPress(action:{ toolSong=song },hold:{ toolSong=song }) {
                            MovingLabel(value:song.label,size:13,bold:true)
                        }
                    }
                    if player.radio, let now = player.radioNowPlaying {
                        MovingLabel(value:now,size:12)
                    } else if !song.credit.isEmpty { MovingLabel(value:song.credit,size:12) }
                    if player.radio {
                        Text("Live radio").font(.system(size:11))
                    } else {
                    Text(NSLocalizedString("Elapsed Time: ",comment:"") + time(player.seconds)).font(.system(size:11)).monospacedDigit()
                    Slider(value:Binding(get:{player.seconds},set:{player.seek($0)}),in:0...max(1,player.duration))
                        .frame(height:17).scaleEffect(0.72).tint(.secondary).accessibilityLabel("Playback position")
                    }
                } else { Image(systemName:"command").font(.system(size:23,weight:.medium)) }
            }.padding(.horizontal,26).foregroundStyle(.black).frame(maxWidth:460).frame(height:80)
                .background(.linearGradient(colors:[Color(red:0.89,green:0.91,blue:0.78),Color(red:0.79,green:0.81,blue:0.62)],startPoint:.top,endPoint:.bottom),in:Capsule())
                .overlay(Capsule().strokeBorder(.black.opacity(0.4)))
                .overlay(Capsule().stroke(.black.opacity(0.4),lineWidth:5).blur(radius:3).offset(y:2).clipShape(Capsule()))
            Spacer(minLength:0)
            HStack(spacing:4) {
                TextField("",text:$query).textFieldStyle(.plain).padding(.leading,16).overlay(alignment:.leading) { Image(systemName:"magnifyingglass").foregroundStyle(.secondary).allowsHitTesting(false) }.padding(.horizontal,9).frame(height:27)
                    .background(paper,in:Capsule()).overlay(Capsule().stroke(edge))
                    .padding(4).background(.linearGradient(colors:[edge,.white],startPoint:.top,endPoint:.bottom),in:Capsule())
                    .autocorrectionDisabled().accessibilityLabel("Search library")
                    .frame(maxWidth:146).frame(height:44)
                roundControl(browsing ? "eye.fill":"eye.slash","Browse") { browsing.toggle() }
                AudioPicker().frame(width:44,height:44)
                    .background(chrome,in:Circle()).overlay(Circle().stroke(edge).allowsHitTesting(false))
            }.frame(width:side,alignment:.trailing)
            }.frame(width:geo.size.width,height:80)
        }.frame(height:80).font(.system(size:12))
    }

    func choose(_ key:String) {
        radioFolder = .root; selection = key
        query = ""; artist = ""; album = ""; sortKey = key == "Recently Played" ? "Last played" : key == "Navidrome" ? defaultSort : ""; ascending = key != "Recently Played"
        refresh += 1
    }

    func source(_ key:String,_ name:String,_ icon:String,_ color:Color) -> some View {
        Button { choose(key) } label:{
            HStack(spacing:7) {
                Image(systemName:icon).foregroundStyle(color).frame(width:16)
                Text(key.hasPrefix("list:") ? name : NSLocalizedString(name,comment:"")).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength:0)
                if selection == key { Image(systemName:"checkmark").bold() }
            }.padding(.horizontal,7).frame(height:31)
                .foregroundStyle(selection == key ? Color.white : Color.primary)
                .background(selection == key ? blue : paper)
        }
    }

    var sidebar: some View {
        VStack(spacing:0) {
            Text("Source").frame(maxWidth:.infinity).frame(height:24).background(chrome)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    source("Navidrome","Navidrome","music.note.house.fill",.yellow)
                    source("Radio","Radio","antenna.radiowaves.left.and.right",.orange)
                    source("Queue","Play Queue","ipod",.gray)
                    source("Downloads","Downloads","arrow.down.circle.fill",.blue)
                    HStack {
                        Text("PLAYLISTS").font(.caption.bold()).foregroundStyle(.secondary)
                        Spacer()
                        Button { newList() } label: { Image(systemName:"plus").bold().frame(width:32,height:32) }
                            .accessibilityLabel("New playlist").disabled(savingList)
                    }.padding(.horizontal,8)
                    source("Recently Added","Recently Added","sparkles",.orange)
                    source("Favorites","Favorites","heart.fill",.pink)
                    source("Recently Played","Recently Played","clock.arrow.circlepath",.green)
                    source("Most Played","Most Played","chart.bar.fill",.purple)
                    ForEach(playlists) { list in
                        source("list:"+list.id,list.label,"music.note.list",.indigo)
                    }
                }
            }
        }.background(paper).border(edge)
    }

    var matching: [Record] {
        let items = selection == "Queue" ? player.queue : tracks
        guard !query.isEmpty else { return items }
        return items.filter { [$0.label,$0.artist ?? "",$0.album ?? "",$0.genre ?? ""].joined(separator:" ").localizedCaseInsensitiveContains(query) }
    }
    var byArtist: [Record] { artist.isEmpty ? matching : matching.filter { $0.artist == artist } }
    var visible: [Record] {
        let items = album.isEmpty ? byArtist : byArtist.filter { $0.album == album }
        guard !sortKey.isEmpty else { return items }
        if sortKey == "Last played" { return ascending ? Array(items.reversed()) : items }
        return items.sorted { a,b in
            let lhs = ascending ? a : b, rhs = ascending ? b : a
            if sortKey == "Time" { return (lhs.duration ?? 0) < (rhs.duration ?? 0) }
            return value(lhs,sortKey).localizedStandardCompare(value(rhs,sortKey)) == .orderedAscending
        }
    }
    func time(_ seconds:Double) -> String {
        let n = Int(max(0,seconds))
        return n >= 3600 ? String(format:"%d:%02d:%02d",n/3600,n/60%60,n%60) : String(format:"%d:%02d",n/60,n%60)
    }
    func value(_ row:Record,_ column:String) -> String {
        switch column {
        case "Artist": return row.artist ?? ""
        case "Album": return row.album ?? ""
        case "Genre": return row.genre ?? ""
        case "Last played":
            guard let stamp = row.played, let date = Server.playDate(stamp) else { return "—" }
            return date.formatted(.dateTime.month(.abbreviated).day().hour().minute().second())
        case "Time": return time(row.duration ?? 0)
        default: return row.label
        }
    }
    func play(_ index:Int) {
        if selection == "Radio", let first = visibleStations.first { tune(first); return }
        let items = visible
        guard let server,items.indices.contains(index) else { return }
        player.start(items,index,server)
    }
    func browserTarget(_ title:String,_ name:String) -> CollectionScope? {
        guard !name.isEmpty else { return nil }
        if title == "Artist", let id = matching.first(where:{ $0.artist == name })?.artistId { return .artist(id:id,name:name) }
        if title == "Album", let id = matching.first(where:{ $0.album == name })?.albumId { return .album(id:id,name:name) }
        return nil
    }
    func browser(_ title:String,_ values:[String],_ chosen:String) -> some View {
        let names = [""] + Set(values.filter { !$0.isEmpty }).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return VStack(spacing:0) {
            Text(NSLocalizedString(title,comment:"")).frame(maxWidth:.infinity).frame(height:22).background(chrome)
            ScrollView {
                LazyVStack(spacing:0) {
                    ForEach(names,id:\.self) { name in
                        Button {
                            if title == "Artist" { artist = name; album = "" } else { album = name }
                        } label:{
                            Text(name.isEmpty ? NSLocalizedString("All",comment:"") : name).lineLimit(1).padding(.horizontal,6)
                                .frame(maxWidth:.infinity,alignment:.leading).frame(height:25)
                                .foregroundStyle(chosen == name ? Color.white : Color.primary)
                                .background(chosen == name ? Color(white:0.46) : paper)
                        }.contextMenu {
                            if let target = browserTarget(title,name) {
                                Button(target.playlistActionName) { playlistRequest = target }
                                Button(target.actionName) { download(target) }
                            }
                        }
                    }
                }
            }
        }.background(paper).border(edge)
    }

    @ViewState private var stations = [Reply.Radio]()
    @ViewState private var radioFolder:RadioFolder = .root
    private var radioMatches:[Reply.Radio] {
        stations.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || ($0.info.code.map(StationName.country) ?? "").localizedCaseInsensitiveContains(query) }
    }
    private var visibleStations:[Reply.Radio] {
        radioFavorites.sorted(radioFolder.stations(in:radioMatches,favorites:radioFavorites.ids))
    }
    func tune(_ station:Reply.Radio) {
        guard let server else { return }
        do { try player.station(station,server) }
        catch { player.issue = error.localizedDescription }
    }
    var workspace: some View {
        GeometryReader { g in
            if selection == "Radio", server != nil {
                VStack(spacing:0) {
                    HStack {
                        if radioFolder != .root {
                            Button { radioFolder = .root;query="" } label:{ Label("Radio",systemImage:"chevron.left") }
                            Spacer();Text(radioFolder.title);Spacer()
                        } else { Text("Radio") }
                    }.padding(.horizontal,8).frame(maxWidth:.infinity).frame(height:24).background(chrome)
                    if loading { ProgressView().padding() }
                    else if radioFolder == .favorites && visibleStations.isEmpty && query.isEmpty {
                        Label("Add to favorites",systemImage:"heart").padding()
                    } else if radioMatches.isEmpty || (radioFolder != .root && visibleStations.isEmpty) {
                        Text(NSLocalizedString(message.isEmpty ? (stations.isEmpty ? "No radio stations configured on Navidrome." : "No matching stations") : message,comment:"")).padding()
                        Button("Refresh") { refresh += 1 }.buttonStyle(.bordered)
                    } else {
                        ScrollView {
                            LazyVStack(spacing:0) {
                                if radioFolder == .root {
                                    ForEach(RadioFolder.folders(radioMatches)) { folder in
                                        Button { radioFolder=folder;query="" } label:{
                                            HStack {
                                                if folder == .favorites { Image(systemName:"heart.fill").foregroundStyle(.pink) }
                                                else { Image(systemName:"globe") }
                                                Text(folder.title)
                                                Spacer()
                                                Image(systemName:"chevron.right")
                                            }
                                                .padding(.horizontal,12).frame(height:40).contentShape(Rectangle())
                                        }
                                        Divider()
                                    }
                                }
                                ForEach(visibleStations) { station in
                                    let active = player.radio && player.track?.id == station.id
                                    let favorite = radioFavorites.isFavorite(station.id)
                                    HStack(spacing:0) {
                                        Button { tune(station) } label: {
                                            HStack {
                                                Image(systemName:active && player.playing ? "speaker.wave.2.fill" : "play.fill")
                                                VStack(alignment:.leading,spacing:1) {
                                                    if active {
                                                        MovingLabel(value:station.displayName,size:17,leading:true)
                                                    } else {
                                                        Text(station.displayName).lineLimit(1)
                                                    }
                                                    if !station.tagLine.isEmpty { Text(station.tagLine).font(.caption).opacity(0.82) }
                                                    if active, let now = player.radioNowPlaying {
                                                        MovingLabel(value:now,size:12,leading:true).opacity(0.85)
                                                    }
                                                }.frame(maxWidth:.infinity,alignment:.leading)
                                            }.padding(.horizontal,12).frame(minHeight:40).contentShape(Rectangle())
                                        }
                                        Button { radioFavorites.toggle(station.id) } label: {
                                            Image(systemName:favorite ? "heart.fill" : "heart")
                                                .foregroundStyle(active ? Color.white : favorite ? Color.pink : Color.gray)
                                                .frame(width:44,height:44).contentShape(Rectangle())
                                        }.accessibilityLabel((favorite ? "Remove " : "Add ") + station.displayName + (favorite ? " from favorites" : " to favorites"))
                                    }.background(active ? blue : paper).foregroundStyle(active ? Color.white : Color.primary)
                                    Divider()
                                }
                            }
                        }
                    }
                    Spacer(minLength:0)
                }.frame(width:g.size.width,height:g.size.height).background(paper).border(edge)
            } else if server == nil || (!loading && tracks.isEmpty && selection != "Queue") {
                VStack(spacing:14) {
                    Image(systemName:"music.note.list").font(.system(size:34)).foregroundStyle(.secondary)
                    Text(NSLocalizedString(server == nil ? "Connect your Navidrome library" : !message.isEmpty ? message : selection.hasPrefix("list:") ? "Browse any track, album or artist and add them to the playlist" : "No songs here yet",comment:"")).font(.headline)
                    Button(server == nil ? "Connect to Navidrome":"Refresh") {
                        if server == nil { connect() } else { refresh += 1 }
                    }.padding(.horizontal,15).padding(.vertical,8).background(chrome,in:Capsule()).overlay(Capsule().stroke(edge))
                }.multilineTextAlignment(.center).padding().frame(width:g.size.width,height:g.size.height).background(paper).border(edge)
            } else {
                VStack(spacing:5) {
                    if browsing {
                        HStack(spacing:0) {
                            browser("Artist",matching.compactMap(\.artist),artist)
                            browser("Album",byArtist.compactMap(\.album),album)
                        }.frame(height:g.size.height*0.41)
                    }
                    table(width:g.size.width)
                }
            }
        }.onChange(of:query) { _,_ in artist = ""; album = "" }
    }

    func table(width:CGFloat) -> some View {
        let rows = visible
        let columns = selection == "Recently Played" ? (width > 580 ? ["Song","Time","Artist","Album","Last played"] : ["Song","Artist","Last played"]) : width > 580 ? ["Song","Time","Artist","Album","Genre"] : ["Song","Time","Artist","Album"]
        return VStack(spacing:0) {
            HStack(spacing:0) {
                ForEach(columns,id:\.self) { key in
                    Button {
                        ascending = sortKey == key ? !ascending : true
                        sortKey = key
                    } label:{
                        Text(NSLocalizedString(key,comment:"") + (sortKey == key ? (ascending ? " ↑":" ↓") : "")).padding(.leading,5)
                            .frame(maxWidth:.infinity,alignment:.leading).frame(height:23)
                            .background(sortKey == key ? AnyShapeStyle(blue.opacity(0.35)) : AnyShapeStyle(chrome))
                            .border(.gray.opacity(0.3),width:0.5)
                    }.frame(width:key == "Time" ? 52 : key == "Song" ? width*0.33 : nil)
                }
                Image(systemName:"heart").frame(width:42,height:23).background(chrome).accessibilityLabel("Favorites")
            }
            if loading { ProgressView().padding() }
            if rows.isEmpty && !loading { Text("No matching songs").padding() }
            ScrollView {
                LazyVStack(spacing:0) {
                    ForEach(rows.indices,id:\.self) { index in
                        let row = rows[index]
                        let active = row.id == player.track?.id
                        HStack(spacing:0) {
                        TrackPress(action:{ play(index) },hold:{ toolSong=row }){
                            HStack(spacing:0) {
                                ForEach(columns,id:\.self) { key in
                                    HStack(spacing:4) {
                                        if key == "Song" {
                                            if active { Image(systemName:"speaker.wave.2.fill").font(.caption2) }
                                        }
                                        if key == "Song" && active {
                                            MovingLabel(value:value(row,key),size:12,leading:true)
                                        } else {
                                            Text(value(row,key))
                                        }
                                    }.lineLimit(1).padding(.horizontal,5)
                                        .frame(maxWidth:.infinity,alignment:.leading)
                                        .frame(width:key == "Time" ? 52 : key == "Song" ? width*0.33 : nil)
                                }
                            }.frame(height:32).contentShape(Rectangle())
                        }
                        Button { heart(row) } label:{
                            Image(systemName:row.starred == nil ? "heart":"heart.fill")
                                .foregroundStyle(active ? Color.white : row.starred == nil ? Color.gray : Color.pink)
                                .frame(width:42,height:32).contentShape(Rectangle())
                        }.disabled(changing.contains(row.id))
                            .accessibilityLabel((row.starred == nil ? "Favorite " : "Unfavorite ") + row.label)
                        }.foregroundStyle(active ? Color.white : Color.primary)
                            .background(active ? blue : index.isMultiple(of:2) ? (dark ? Color(white:0.14) : Color(red:0.92,green:0.95,blue:1)) : paper)
                    }
                }
            }.id(selection)
        }.font(.system(size:12)).background(paper).border(edge)
    }

    func footerIcon(_ symbol:String, active:Bool = false) -> some View {
        Image(systemName:symbol)
            .foregroundStyle(active ? blue : Color.primary)
            .frame(width:34,height:25)
            .background(chrome,in:RoundedRectangle(cornerRadius:6))
            .overlay(RoundedRectangle(cornerRadius:6).stroke(edge))
            .frame(width:44,height:44).contentShape(Rectangle())
    }

    func key(_ symbol:String,_ title:String,active:Bool = false,_ action:@escaping () -> Void) -> some View {
        Button(action:action) { footerIcon(symbol,active:active) }
            .accessibilityLabel(title)
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    var footer: some View {
        let rows = visible
        return HStack(spacing:2) {
            key("arrow.clockwise","Refresh",active:loading) { refresh += 1 }
            key("shuffle","Shuffle",active:player.shuffle) { player.setShuffle(!player.shuffle) }
                .accessibilityValue(player.shuffle ? "On" : "Off")
            key(player.repeatOne ? "repeat.1":"repeat","Repeat queue",active:player.repeatQueue || player.repeatOne) { if player.repeatOne { player.repeatOne = false; player.prepareNext() } else { player.repeatQueue.toggle() } }
                .accessibilityValue(player.repeatQueue ? "On" : "Off")
            Spacer()
            if let batch = media.batchName {
                Text("Downloading \(batch) · \(media.batchDone)/\(media.batchTotal)").font(.caption).lineLimit(1)
            } else if selection == "Radio" { Text(String(radioFolder == .root ? radioMatches.count : visibleStations.count) + " " + NSLocalizedString("Radio stations",comment:"")).font(.caption) }
            else { Text(String(rows.count) + " " + NSLocalizedString(rows.count == 1 ? "Song" : "Songs",comment:"") + " · " + time(rows.reduce(0){ $0 + ($1.duration ?? 0) })).font(.caption).lineLimit(1) }
            Spacer()
            key("clock.arrow.circlepath","Recently played",active:selection == "Recently Played") { choose("Recently Played") }
            key("music.note.list","Play queue",active:selection == "Queue") { choose("Queue") }
            Button(action:preferences) { footerIcon("gearshape.fill") }
                .accessibilityLabel("Settings")
        }
    }

    func load() async {
        guard let server else { return }
        tracks = []; message = ""; loading = true
        do {
            var items = [Record]()
            if selection == "Radio" {
                stations = []
                radioFavorites.use(server)
                let loaded = try await server.radioStations()
                try Task.checkCancellation()
                stations = loaded
            } else if selection == "Downloads" { items = media.downloads(server) }
            else if selection == "Navidrome" {
                let lists = try? await server.get("getPlaylists")
                try Task.checkCancellation()
                playlists = lists?.playlists?.playlist ?? []
                items = try await server.allSongs()
            } else if selection == "Recently Played" {
                items = try await server.recentSongs(played:true)
                items = Server.orderedSongs(Array(player.sessionPlays.values) + items,played:true)
            } else if selection == "Recently Added" {
                items = try await server.recentSongs(played:false)
            } else if selection == "Favorites" {
                items = try await server.get("getStarred2").starred2?.song ?? []
            } else if selection.hasPrefix("list:") {
                items = try await server.get("getPlaylist",["id":String(selection.dropFirst(5))]).playlist?.entry ?? []
            } else if selection != "Queue" {
                let type = "frequent"
                let albums = try await server.get("getAlbumList2",["type":type,"size":"25"]).albumList2?.album ?? []
                for item in albums {
                    try Task.checkCancellation()
                    var songs = try await server.get("getAlbum",["id":item.id]).album?.song ?? []
                    for i in songs.indices where songs[i].albumId == nil { songs[i].albumId = item.id }
                    items += songs
                }
            }
            try Task.checkCancellation()
            tracks = items
        } catch {
            if Task.isCancelled { return }
            message = error.localizedDescription
        }
        loading = false
    }
}
