import Foundation

/// A tab of the application. The scene stores its raw value: keep it when you rename a case.
enum Destination: String, CaseIterable, Codable, Identifiable {
    case home, favorites, profile

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .home: .homeTitle
        case .favorites: .favoritesTitle
        case .profile: .profileTitle
        }
    }

    /// The name of its SF Symbol.
    var symbol: String {
        switch self {
        case .home: "house"
        case .favorites: "star"
        case .profile: "person"
        }
    }
}
