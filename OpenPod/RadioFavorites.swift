import Foundation
import Combine

/// Locally stored favorite radio stations, kept per server account.
@MainActor final class RadioFavorites: ObservableObject {
    static let shared = RadioFavorites()
    @Published private(set) var ids = Set<String>()
    private var scope = ""
    private var key: String { "radioFavorites." + scope }

    func use(_ server: Server?) {
        let next = server?.scope ?? ""
        guard next != scope else { return }
        scope = next
        ids = scope.isEmpty ? [] : Set(UserDefaults.standard.stringArray(forKey:key) ?? [])
    }
    func isFavorite(_ id: String) -> Bool { ids.contains(id) }
    func toggle(_ id: String) {
        guard !scope.isEmpty else { return }
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        UserDefaults.standard.set(ids.sorted(), forKey: key)
    }
    func sorted(_ stations: [Reply.Radio]) -> [Reply.Radio] {
        stations.sorted {
            let lhs = ids.contains($0.id), rhs = ids.contains($1.id)
            if lhs != rhs { return lhs }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}
