import Foundation
import SwiftData
import SwiftUI

/// Reads and writes the items. Its context works as long as something keeps the model container.
///
/// A change that cannot be saved is undone, and the error is thrown. This uses `rollback()`, which also drops the other
/// unsaved changes of the context.
struct ItemStore {
    private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    func insert(_ item: Item) throws {
        context.insert(item)
        try save()
    }

    func item(id: UUID) throws -> Item? {
        try context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first
    }

    /// All the items, sorted by title. The identifier gives those with the same title a fixed order.
    func items() throws -> [Item] {
        try context.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.title), SortDescriptor(\.id)]))
    }

    func delete(_ item: Item) throws {
        context.delete(item)
        try save()
    }

    private func save() throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}

extension EnvironmentValues {
    /// The store that `MainApp` gives to its views. A view shown without it, as in a preview, has none.
    @Entry var itemStore: ItemStore?
}
