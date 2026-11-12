import Foundation
import Observation

struct TodoItem: Codable, Equatable, Identifiable {
    var id = UUID()
    var title: String
    var isDone = false
}

/// The todo list in the open notch and the menu panel, saved to `UserDefaults` as it changes.
@MainActor
@Observable
final class TodoStore {
    private(set) var items: [TodoItem] {
        didSet { defaults.set(try? JSONEncoder().encode(items), forKey: Self.key) }
    }
    var draft: String {
        didSet { defaults.set(draft, forKey: Self.draftKey) }
    }

    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "todos"
    private static let draftKey = "todoDraft"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        items = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([TodoItem].self, from: $0) } ?? []
        draft = defaults.string(forKey: Self.draftKey) ?? ""
    }

    var doneCount: Int { items.filter(\.isDone).count }

    func add(_ title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        items.append(TodoItem(title: title))
    }

    func toggle(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].isDone.toggle()
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
    }

    /// Moves the item at `from` so it ends up at index `to`.
    func move(from: Int, to: Int) {
        guard items.indices.contains(from), items.indices.contains(to), from != to else { return }
        items.insert(items.remove(at: from), at: to)
    }
}
