import Foundation
import Observation
import PeaCore

/// 一条发码记录。留档的意义很实际：给谁装过、什么时候到期，
/// 过半年回头查还能对得上。
struct IssuedCode: Identifiable, Codable, Equatable {
    var id: UUID
    /// nil 表示通用码
    var device: String?
    var expiry: Date
    var code: String
    var createdAt: Date
}

@Observable
final class IssuedCodeStore {

    static let shared = IssuedCodeStore()

    private static let storageKey = "keygen.history"
    private static let limit = 60

    private let defaults = UserDefaults.standard
    private(set) var items: [IssuedCode] = []

    init() {
        load()
    }

    func add(_ item: IssuedCode) {
        items.insert(item, at: 0)
        if items.count > Self.limit {
            items.removeLast(items.count - Self.limit)
        }
        save()
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    func clear() {
        items.removeAll()
        save()
    }

    private func load() {
        guard let data = defaults.data(forKey: Self.storageKey),
              let decoded = try? JSONDecoder().decode([IssuedCode].self, from: data) else { return }
        items = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }
}
