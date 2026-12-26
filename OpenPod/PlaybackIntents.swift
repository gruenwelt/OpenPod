import AppIntents
import Foundation

// Only save scoped identifiers in Shortcuts. Resolve the current account and
// fetch the station URL or song metadata again each time a shortcut runs.
private enum Catalog {
    static func account() throws -> Server {
        guard let server = Vault.read() else { throw ConnectionIssue("Connect to Navidrome") }
        return server
    }

    static func songPrefix(_ s: Server) -> String { s.scope + ":" + s.library + ":" }

    @MainActor static func play(_ song: PodSong) async throws {
        let s = try account()
        guard song.id.hasPrefix(songPrefix(s)), let item = try await SongLookup().entities(for:[song.id]).first,
              item.id == song.id, try songPrefix(account()) == songPrefix(s) else { throw ConnectionIssue("No matching songs") }
        Player.shared.start([item.record],0,s)
    }

    @MainActor static func play(_ station: PodStation) async throws {
        let s = try account()
        guard station.id.hasPrefix(s.scope + ":"), let item = try await StationLookup().entities(for:[station.id]).first,
              try account().scope == s.scope else { throw ConnectionIssue("No matching stations") }
        try Player.shared.station(item.station,s)
    }
}

struct PodSong: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Song"
    static let defaultQuery = SongLookup()
    let id: String
    let record: Record
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title:"\(record.label)", subtitle:"\(record.artist ?? record.album ?? "")")
    }
}

struct SongLookup: EntityStringQuery {
    func entities(for identifiers:[String]) async throws -> [PodSong] {
        let s = try Catalog.account()
        let prefix = Catalog.songPrefix(s)
        var songs = [PodSong]()
        for key in identifiers where key.hasPrefix(prefix) {
            let id = String(key.dropFirst(prefix.count))
            if let song = try await s.get("getSong",["id":id]).song, song.id == id {
                songs.append(PodSong(id:key,record:song))
            }
        }
        return songs
    }

    func entities(matching string:String) async throws -> [PodSong] {
        let s = try Catalog.account()
        let query = string.trimmingCharacters(in:.whitespacesAndNewlines)
        let found = try await s.get("search3",["query":query,"songCount":"25","artistCount":"0","albumCount":"0"])
        let rows = found.searchResult3?.song ?? []
        return rows.sorted {
            $0.label.localizedCaseInsensitiveCompare(query) == .orderedSame &&
            $1.label.localizedCaseInsensitiveCompare(query) != .orderedSame
        }.map { PodSong(id:Catalog.songPrefix(s)+$0.id,record:$0) }
    }

    func suggestedEntities() async throws -> [PodSong] {
        guard Vault.read() != nil else { return [] }
        return try await entities(matching:"")
    }
}

struct PodStation: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Radio station"
    static let defaultQuery = StationLookup()
    let id: String
    let station: Reply.Radio
    var displayRepresentation: DisplayRepresentation {
        let country = station.info.code.map(StationName.country) ?? ""
        return DisplayRepresentation(title:"\(station.displayName)",subtitle:"\(country)")
    }
}

struct StationLookup: EntityStringQuery {
    func entities(for identifiers:[String]) async throws -> [PodStation] {
        let s = try Catalog.account()
        let stations = try await s.radioStations()
        let byKey = Dictionary(stations.map { (s.scope+":"+$0.id,$0) },uniquingKeysWith:{ first,_ in first })
        return identifiers.compactMap { id in byKey[id].map { PodStation(id:id,station:$0) } }
    }

    func entities(matching string:String) async throws -> [PodStation] {
        let s = try Catalog.account()
        let favorites = Set(UserDefaults.standard.stringArray(forKey:"radioFavorites."+s.scope) ?? [])
        let query = string.trimmingCharacters(in:.whitespacesAndNewlines)
        return try await s.radioStations().filter {
            query.isEmpty || $0.displayName.localizedStandardContains(query)
        }.sorted { a,b in
            let exact = a.displayName.localizedCaseInsensitiveCompare(query) == .orderedSame
            let other = b.displayName.localizedCaseInsensitiveCompare(query) == .orderedSame
            return exact != other ? exact : favorites.contains(a.id) && !favorites.contains(b.id)
        }.map { PodStation(id:s.scope+":"+$0.id,station:$0) }
    }

    func suggestedEntities() async throws -> [PodStation] {
        guard Vault.read() != nil else { return [] }
        return try await entities(matching:"")
    }
}

struct PlayPodSong: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Song"
    @Parameter(title:"Song") var song: PodSong
    static var parameterSummary: some ParameterSummary { Summary("Play \(\.$song)") }
    func perform() async throws -> some IntentResult {
        try await Catalog.play(song)
        return .result()
    }
}

struct PlayPodStation: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Radio Station"
    @Parameter(title:"Radio station") var station: PodStation
    static var parameterSummary: some ParameterSummary { Summary("Play \(\.$station)") }
    func perform() async throws -> some IntentResult {
        try await Catalog.play(station)
        return .result()
    }
}

struct PodShortcuts: AppShortcutsProvider {
    static func refresh() { updateAppShortcutParameters() }
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent:PlayPodSong(),phrases:[
            "Play a song in \(.applicationName)",
            "Play the song \(\.$song) in \(.applicationName)"
        ], shortTitle:"Play Song",systemImageName:"music.note")
        AppShortcut(intent:PlayPodStation(),phrases:[
            "Play radio in \(.applicationName)",
            "Play \(\.$station) radio in \(.applicationName)"
        ],shortTitle:"Play Radio Station",systemImageName:"radio")
    }
}
