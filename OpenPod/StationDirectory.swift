import Foundation

struct StationName: Equatable {
    let code: String?
    let title: String
    let tags: [String]
    static let regions = Set(Locale.Region.isoRegions.map(\.identifier))
    init(_ raw: String) {
        var label = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = String(label.prefix(2)).uppercased()
        let suffix = String(label.dropFirst(3)).trimmingCharacters(in:.whitespaces)
        if label.dropFirst(2).first == "_", !suffix.isEmpty, Self.regions.contains(prefix) {
            code = prefix
            label = suffix
        } else { code = nil }
        var values = [String]()
        while label.last == "]", let start = label.lastIndex(of:"["), start != label.startIndex {
            let group = label[start...].dropFirst().dropLast().split(whereSeparator:{ ",;|".contains($0) })
                .map { $0.trimmingCharacters(in:.whitespaces) }.filter { !$0.isEmpty }
            values = group + values
            label = String(label[..<start]).trimmingCharacters(in:.whitespaces)
        }
        title = label
        var seen = Set<String>()
        tags = values.filter { seen.insert($0.lowercased()).inserted }
    }
    static func country(_ code:String) -> String {
        Locale.current.localizedString(forRegionCode:code) ?? code
    }
}
extension Reply.Radio {
    var info: StationName { StationName(name) }
    var displayName: String { info.title }
    var tagLine: String { info.tags.map { NSLocalizedString($0,comment:"Radio genre") }.joined(separator:" · ") }
    static func countries(_ stations:[Self]) -> [String] {
        Set(stations.compactMap { $0.info.code }).sorted {
            StationName.country($0).localizedStandardCompare(StationName.country($1)) == .orderedAscending
        }
    }
}
