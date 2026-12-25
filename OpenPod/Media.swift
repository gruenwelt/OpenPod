import Foundation
import AVFoundation
import Network
import CryptoKit
import Combine

enum Options {
    static let store = UserDefaults.standard
    static func number(_ key:String,_ fallback:Int) -> Int { store.object(forKey:key) as? Int ?? fallback }
    static func enabled(_ key:String) -> Bool { store.bool(forKey:key) }
    static var strength:Double { store.object(forKey:"hapticsEnabled") as? Bool == false ? 0 : Double(number("strength",100))/100 }
}

enum CollectionScope: Identifiable {
    case song(Record)
    case album(id:String,name:String)
    case artist(id:String,name:String)

    var id: String {
        switch self {
        case .song(let track): return "song:" + track.id
        case .album(let id,_): return "album:" + id
        case .artist(let id,_): return "artist:" + id
        }
    }
    var message: String {
        "Download all songs to this phone, or add them to a playlist."
    }
    var actionName: String {
        switch self {
        case .song: return "Download original"
        case .album: return "Download album locally"
        case .artist: return "Download artist locally"
        }
    }
    var name: String {
        switch self {
        case .song(let track): return track.label
        case .album(_,let name), .artist(_,let name): return name
        }
    }
    var dialogTitle: String {
        switch self {
        case .song(let track): return track.label
        case .album(_,let name): return "Album “\(name)”"
        case .artist(_,let name): return "Artist “\(name)”"
        }
    }
    var playlistActionName: String {
        switch self {
        case .song: return "Add to playlist"
        case .album: return "Add album to playlist"
        case .artist: return "Add artist to playlist"
        }
    }
}

@MainActor final class Media: ObservableObject {
    static let shared = Media()
    private let network = NWPathMonitor()
    @Published var working = Set<String>()
    @Published var revision = 0
    @Published var batchName: String?
    @Published var batchDone = 0
    @Published var batchTotal = 0
    init() { network.start(queue:DispatchQueue(label:"OpenPod.network")) }
    var wifi:Bool { network.currentPath.usesInterfaceType(.wifi) && !network.currentPath.isExpensive }
    func directory(_ s:Server,_ cache:Bool) -> URL {
        (cache ? URL.cachesDirectory : URL.applicationSupportDirectory).appending(path:"OpenPod/"+s.scope)
    }
    func base(_ s:Server,_ id:String,_ cache:Bool) -> URL {
        let name = SHA256.hash(data:Data(id.utf8)).map{ String(format:"%02x",$0) }.joined()
        return directory(s,cache).appendingPathComponent(name)
    }
    func file(_ s:Server,_ song:Record,_ cache:Bool) -> URL {
        let suffix = (song.suffix ?? "").lowercased()
        let ext = ["mp3","mp4","m4a","flac","wav","aac","aiff","alac","ogg","opus"].contains(suffix) ? suffix : "audio"
        return base(s,song.id,cache).appendingPathExtension(cache ? "mp3":ext)
    }
    func saved(_ s:Server,_ song:Record) -> Bool { FileManager.default.fileExists(atPath:file(s,song,false).path) }
    func downloads(_ s:Server) -> [Record] {
        let urls = (try? FileManager.default.contentsOfDirectory(at:directory(s,false),includingPropertiesForKeys:nil)) ?? []
        return urls.filter{$0.pathExtension == "json"}.compactMap { url -> Record? in
            guard let data = try? Data(contentsOf:url), let song = try? JSONDecoder().decode(Record.self,from:data), saved(s,song) else { return nil }
            return song
        }.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }
    func remove(_ s:Server,_ song:Record) throws {
        try FileManager.default.removeItem(at:file(s,song,false))
        try? FileManager.default.removeItem(at:base(s,song.id,false).appendingPathExtension("json"))
        revision += 1
    }
    func stream(_ s:Server,_ song:Record) -> URL {
        if saved(s,song) { return file(s,song,false) }
        let rate = wifi ? Options.number("wifiRate",320) : Options.number("mobileRate",160)
        // Keep native timing and byte-range seeking when no conversion is needed.
        let native = ["mp3","m4a","aac","alac","flac","wav"].contains(song.suffix?.lowercased() ?? "")
        if rate == 0 || (native && (song.bitRate ?? 0) > 0 && (song.bitRate ?? 0) <= rate) { return s.url("stream",["id":song.id,"format":"raw"]) }
        let cached = file(s,song,true)
        if Options.enabled("cacheAudio"), FileManager.default.fileExists(atPath:cached.path) { return cached }
        return s.url("stream",["id":song.id,"format":"mp3","maxBitRate":String(rate)])
    }
    // A live transcode may respond to a range request with the entire song again.
    // Give AVFoundation one seekable file for that item. Direct streams stay progressive.
    func playbackItem(_ server:Server,_ song:Record) async throws -> AVPlayerItem {
        let url = stream(server,song)
        guard URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.contains(where:{
            $0.name == "format" && $0.value == "mp3"
        }) == true else { return AVPlayerItem(url:url) }
        let (file,response) = try await Server.session.download(from:url)
        defer { try? FileManager.default.removeItem(at:file) }
        try Task.checkCancellation()
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let type = response.mimeType, type.hasPrefix("audio/") || type == "application/octet-stream" else {
            throw ConnectionIssue("Server did not return an audio file.")
        }
        let local = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp3")
        try FileManager.default.moveItem(at:file,to:local)
        return TemporaryItem(url:local)
    }

    func save(_ s:Server,_ song:Record,cache:Bool = false) async throws {
        let target = file(s,song,cache)
        guard !FileManager.default.fileExists(atPath:target.path),working.insert(target.path).inserted else { return }
        defer { working.remove(target.path) }
        if Options.number("wifiOnly",1) == 1 && !wifi { throw ConnectionIssue("Connect to Wi-Fi or change Downloads settings.") }
        var request = URLRequest(url:cache ? s.url("stream",["id":song.id,"format":"mp3","maxBitRate":"320"]) : s.url("download",["id":song.id]))
        request.allowsCellularAccess = Options.number("wifiOnly",1) == 0
        let (temp,response) = try await Server.session.download(for:request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let type = response.mimeType, type.hasPrefix("audio/") || type == "application/octet-stream" || type == "application/ogg" else { throw ConnectionIssue("Server did not return an audio file.") }
        var dir = directory(s,cache)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try dir.setResourceValues(values)
        try FileManager.default.moveItem(at:temp,to:target)
        if !cache {
            do { try JSONEncoder().encode(song).write(to:base(s,song.id,false).appendingPathExtension("json"),options:.atomic) }
            catch { try? FileManager.default.removeItem(at:target); throw error }
        } else { trim(s) }
        revision += 1
    }
    func songs(_ s:Server, for scope:CollectionScope) async throws -> [Record] {
        switch scope {
        case .song(let track): return [track]
        case .album(let id,_):
            return try await s.get("getAlbum",["id":id]).album?.song ?? []
        case .artist(let id,_):
            let albums = try await s.get("getArtist",["id":id]).artist?.album ?? []
            var songs = [Record]()
            for album in albums {
                try Task.checkCancellation()
                songs += try await s.get("getAlbum",["id":album.id]).album?.song ?? []
            }
            return songs
        }
    }
    /// Downloads every song in an album or by an artist, skipping files already saved.
    @discardableResult
    func download(_ s:Server, _ scope:CollectionScope) async throws -> Int {
        let name: String
        switch scope {
        case .song(let track): name = track.label
        case .album(_,let value), .artist(_,let value): name = value
        }
        batchName = name; batchDone = 0; batchTotal = 0
        defer { batchName = nil; batchDone = 0; batchTotal = 0 }
        let songs = try await songs(s, for:scope)
        guard !songs.isEmpty else { throw ConnectionIssue("No songs found to download.") }
        batchTotal = songs.count
        var count = 0
        for song in songs {
            try Task.checkCancellation()
            try await save(s,song)
            count += 1
            batchDone = count
        }
        return count
    }
    /// Creates a playlist with the first song, then appends any remaining songs in chunks.
    @discardableResult
    func createPlaylist(_ s:Server, name:String, songs:[Record]) async throws -> Record {
        guard let first = songs.first else { throw ConnectionIssue("No songs found.") }
        let reply = try await s.get("createPlaylist",["name":name,"songId":first.id])
        var list = reply.playlist?.id.flatMap { id in
            id.isEmpty ? nil : Record(id:id,name:reply.playlist?.name ?? name)
        }
        if list == nil {
            let updated = try await s.get("getPlaylists")
            list = (updated.playlists?.playlist ?? []).first { $0.label == name }
        }
        guard let list else { throw ConnectionIssue("Server did not return the new playlist.") }
        if songs.count > 1 { _ = try await add(s, songs:Array(songs.dropFirst()), toPlaylist:list.id) }
        return list
    }
    /// Adds songs to an existing Navidrome playlist in chunks.
    @discardableResult
    func add(_ s:Server, songs:[Record], toPlaylist listId:String) async throws -> Int {
        let ids = songs.map(\.id)
        guard !ids.isEmpty else { throw ConnectionIssue("No songs found.") }
        var added = 0
        var start = 0
        while start < ids.count {
            let chunk = Array(ids[start..<min(start+200,ids.count)])
            try await s.post("updatePlaylist",["playlistId":listId],"songIdToAdd",chunk)
            added += chunk.count
            start += 200
        }
        return added
    }
    func trim(_ s:Server,clear:Bool = false) {
        let urls = (try? FileManager.default.contentsOfDirectory(at:directory(s,true),includingPropertiesForKeys:[.contentModificationDateKey,.fileSizeKey])) ?? []
        let entries = urls.compactMap { u -> (URL,Date,Int)? in
            guard let v = try? u.resourceValues(forKeys:[.contentModificationDateKey,.fileSizeKey]) else { return nil }
            return (u,v.contentModificationDate ?? .distantPast,v.fileSize ?? 0)
        }.sorted { $0.1 > $1.1 }
        var total = 0
        for e in entries {
            total += e.2
            if clear || total > Options.number("cacheMB",512)*1048576 { try? FileManager.default.removeItem(at:e.0) }
        }
        revision += 1
    }
}

private final class TemporaryItem: AVPlayerItem, @unchecked Sendable {
    private var temporaryURL: URL?
    init(url:URL) {
        temporaryURL = url
        super.init(asset:AVURLAsset(url:url),automaticallyLoadedAssetKeys:nil)
    }
    deinit {
        if let temporaryURL { try? FileManager.default.removeItem(at:temporaryURL) }
    }
}
