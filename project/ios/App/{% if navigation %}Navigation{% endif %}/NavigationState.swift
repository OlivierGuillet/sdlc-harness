import Foundation
import Observation

/// The selected destination, and what each destination shows above its first screen.
@Observable
final class NavigationState {
    var selected: Destination = .home
    var paths: [Destination: [String]] = [:]

    init(restoring data: Data?) {
        restore(data)
    }

    /// Takes the state from `restorationData`. Another version of the application may have written it: a destination
    /// that this one does not know is left out, and data that it cannot read gives the first destination.
    func restore(_ data: Data?) {
        let saved = data.flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        selected = saved.flatMap { Destination(rawValue: $0.selected) } ?? .home
        paths = [:]
        for (name, path) in saved?.paths ?? [:] {
            if let destination = Destination(rawValue: name) { paths[destination] = path }
        }
    }

    var restorationData: Data {
        let paths = Dictionary(uniqueKeysWithValues: paths.map { ($0.key.rawValue, $0.value) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys  // the same state always gives the same data
        return (try? encoder.encode(Saved(selected: selected.rawValue, paths: paths))) ?? Data()
    }

    private struct Saved: Codable {
        let selected: String
        let paths: [String: [String]]
    }
}
