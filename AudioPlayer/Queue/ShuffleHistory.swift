import Foundation

/// Что уже прозвучало в текущем круге «честного рандома» — отдельно для каждого списка.
/// Хранится на диске, поэтому переживает закрытие приложения, выбор трека вручную
/// и выключение/включение рандома. Круг сбрасывается, только когда прозвучал весь список.
final class ShuffleHistory {
    private var played: [String: Set<UUID>] = [:]
    private let url: URL
    /// Сколько списков помнить (самые старые забываются).
    private let maxLists = 30
    private var order: [String] = []

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appendingPathComponent("shuffle-history.json")
        load()
    }

    private static func key(_ context: String?) -> String { context ?? "-" }

    func played(in context: String?) -> Set<UUID> {
        played[Self.key(context)] ?? []
    }

    /// Трек зазвучал. Если прозвучал уже весь список — начинается новый круг с этого трека.
    func markPlayed(_ uid: UUID, in context: String?, items: [UUID]) {
        let key = Self.key(context)
        var set = (played[key] ?? []).intersection(items)
        set.insert(uid)
        if set.count >= Set(items).count {
            set = [uid]
        }
        played[key] = set
        order.removeAll { $0 == key }
        order.append(key)
        while order.count > maxLists {
            played[order.removeFirst()] = nil
        }
        save()
    }

    private struct Stored: Codable {
        var played: [String: [UUID]]
        var order: [String]
    }

    private func load() {
        guard let data = try? Data(contentsOf: url),
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return }
        played = stored.played.mapValues { Set($0) }
        order = stored.order
    }

    private func save() {
        let stored = Stored(played: played.mapValues { Array($0) }, order: order)
        guard let data = try? JSONEncoder().encode(stored) else { return }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            AppLogger.shared.log("queue", "История рандома не сохранилась: \(error.localizedDescription)")
        }
    }
}
