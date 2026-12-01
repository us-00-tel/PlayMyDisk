import Foundation

/// Подключённые папки: музыка играет прямо из папки пользователя, без копирования.
/// Доступ сохраняется закладкой безопасности (security-scoped bookmark) и открывается
/// при запуске приложения на всё время работы — вместе со всеми подпапками.
/// В базе такие треки хранятся с путём вида "@link-<id>/подпапка/файл.mp3".
final class LinkedFolders: @unchecked Sendable {
    static let shared = LinkedFolders()

    /// Префикс пути подключённой папки.
    static let prefix = "@link-"

    struct Folder: Codable, Identifiable, Sendable {
        let id: String
        var name: String
        var bookmark: Data
    }

    private let lock = NSLock()
    private var folders: [Folder] = []
    /// Открытые корни: id → URL (с раскрытыми симлинками).
    private var roots: [String: URL] = [:]
    private let storeURL: URL

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        storeURL = base.appendingPathComponent("linked-folders.json")
        load()
        openAll()
    }

    // MARK: - Список

    var all: [Folder] {
        lock.withLock { folders }
    }

    /// Ключ папки в путях библиотеки: "@link-<id>".
    static func key(for id: String) -> String { prefix + id }

    static func isLinked(_ relative: String) -> Bool { relative.hasPrefix(prefix) }

    /// Имя для показа вместо "@link-<id>".
    func displayName(forKey key: String) -> String? {
        guard key.hasPrefix(Self.prefix) else { return nil }
        let id = String(key.dropFirst(Self.prefix.count))
        return lock.withLock { folders.first { $0.id == id }?.name }
    }

    /// Открытые корни — для обхода при сканировании.
    var openRoots: [(key: String, url: URL)] {
        lock.withLock { roots.map { (Self.key(for: $0.key), $0.value) } }
            .sorted { $0.key < $1.key }
    }

    // MARK: - Пути

    /// Полный путь по относительному "@link-<id>/…"; nil — папка не подключена или недоступна.
    func url(forRelative relative: String) -> URL? {
        guard relative.hasPrefix(Self.prefix) else { return nil }
        let rest = relative.dropFirst(Self.prefix.count)
        let parts = rest.split(separator: "/", maxSplits: 1).map(String.init)
        guard let id = parts.first, let root = lock.withLock({ roots[id] }) else { return nil }
        return parts.count > 1 ? root.appendingPathComponent(parts[1]) : root
    }

    /// Относительный путь "@link-<id>/…" для файла внутри подключённой папки.
    func relativePath(for url: URL) -> String? {
        let full = url.resolvingSymlinksInPath().path
        for (id, root) in lock.withLock({ roots }) {
            let rootPath = root.path
            guard full == rootPath || full.hasPrefix(rootPath + "/") else { continue }
            var rel = String(full.dropFirst(rootPath.count))
            while rel.hasPrefix("/") { rel.removeFirst() }
            return rel.isEmpty ? Self.key(for: id) : Self.key(for: id) + "/" + rel
        }
        return nil
    }

    // MARK: - Подключение

    /// Подключает папку, выбранную пользователем. Возвращает ключ "@link-<id>" или nil.
    func link(_ url: URL) -> String? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            // Та же папка уже подключена — не дублируем
            let resolved = url.resolvingSymlinksInPath()
            if let existing = lock.withLock({ roots.first { $0.value.path == resolved.path }?.key }) {
                return Self.key(for: existing)
            }
            let folder = Folder(id: String(UUID().uuidString.prefix(8)).lowercased(), name: url.lastPathComponent, bookmark: bookmark)
            lock.withLock { folders.append(folder) }
            save()
            open(folder)
            AppLogger.shared.log("folders", "Подключена папка «\(folder.name)»")
            return Self.key(for: folder.id)
        } catch {
            AppLogger.shared.log("folders", "Не удалось подключить папку: \(error.localizedDescription)")
            return nil
        }
    }

    /// Отключает папку. Файлы в ней не трогаются.
    func unlink(key: String) {
        let id = String(key.dropFirst(Self.prefix.count))
        let root = lock.withLock { () -> URL? in
            folders.removeAll { $0.id == id }
            return roots.removeValue(forKey: id)
        }
        root?.stopAccessingSecurityScopedResource()
        save()
    }

    // MARK: - Внутреннее

    private func openAll() {
        for folder in all {
            open(folder)
        }
    }

    private func open(_ folder: Folder) {
        var stale = false
        do {
            let url = try URL(resolvingBookmarkData: folder.bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
            guard url.startAccessingSecurityScopedResource() else {
                AppLogger.shared.log("folders", "Нет доступа к папке «\(folder.name)» — подключите её заново")
                return
            }
            if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                lock.withLock {
                    if let index = folders.firstIndex(where: { $0.id == folder.id }) {
                        folders[index].bookmark = fresh
                    }
                }
                save()
            }
            lock.withLock { roots[folder.id] = url.resolvingSymlinksInPath() }
        } catch {
            AppLogger.shared.log("folders", "Папка «\(folder.name)» недоступна: \(error.localizedDescription)")
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: storeURL),
              let decoded = try? JSONDecoder().decode([Folder].self, from: data) else { return }
        folders = decoded
    }

    private func save() {
        let snapshot = all
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: storeURL, options: .atomic)
    }
}
