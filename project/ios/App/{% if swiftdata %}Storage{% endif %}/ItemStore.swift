import Foundation
import SwiftData
import SwiftUI

/// Reads and writes the items. Its context works as long as something keeps the model container.
struct ItemStore {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func insert(_ item: Item) throws {
        context.insert(item)
        try context.save()
    }

    func item(id: UUID) throws -> Item? {
        try context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first
    }

    /// All the items, sorted by title.
    func items() throws -> [Item] {
        try context.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.title)]))
    }

    func delete(_ item: Item) throws {
        context.delete(item)
        try context.save()
    }
}

extension EnvironmentValues {
    /// The store that `MainApp` gives to its views. A view shown without it, as in a preview, has none.
    @Entry var itemStore: ItemStore?
}
