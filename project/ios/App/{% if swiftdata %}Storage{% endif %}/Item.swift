import Foundation
import SwiftData

/// A sample entity.
@Model
final class Item {
    @Attribute(.unique) var id: UUID
    var title: String

    init(id: UUID = UUID(), title: String) {
        self.id = id
        self.title = title
    }
}
