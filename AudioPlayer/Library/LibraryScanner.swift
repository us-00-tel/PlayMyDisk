import Foundation

/// Файл, найденный при обходе Documents.
struct ScannedFile: Sendable {
    let relativePath: String
    let size: Int64
}

/// Обход файловой системы. Функции синхронные и не привязаны к главному потоку —
/// их вызывают из фоновой задачи.
enum LibraryScanner {

    /// Переносит файлы из Documents/Inbox (туда iOS кладёт «Открыть в…») в корень библиотеки.
    static func drainInbox() {
        let fm = FileManager.default
        let inbox = LibraryPaths.inbox
        guard let names = try? fm.contentsOfDirectory(atPath: inbox.path) else { return }
        for name in names {
            let source = inbox.appendingPathComponent(name)
            guard AudioFormats.isSupported(source) else { continue }
            let targetName = LibraryPaths.uniqueName(for: name, inFolder: "")
            let target = LibraryPaths.documents.appendingPathComponent(targetName)
            do {
                try fm.moveItem(at: source, to: target)
            } catch {
                AppLogger.shared.log("scan", "Не удалось перенести из Inbox: \(name) — \(error.localizedDescription)")
            }
        }
    }

    /// Рекурсивно находит все аудиофайлы в Documents и в подключённых папках (со всеми подпапками).
    static func scanDocuments() -> [ScannedFile] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .ubiquitousItemDownloadingStatusKey]

        var result: [ScannedFile] = []
        var roots: [(key: String?, url: URL)] = [(nil, LibraryPaths.documents)]
        roots += LinkedFolders.shared.openRoots.map { (Optional($0.key), $0.url) }

        for root in roots {
            guard let enumerator = fm.enumerator(
                at: root.url,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles]
            ) else { continue }
            let rootPath = root.url.resolvingSymlinksInPath().path
            while let item = enumerator.nextObject() as? URL {
                guard AudioFormats.isSupported(item) else { continue }
                let values = try? item.resourceValues(forKeys: Set(keys))
                guard values?.isRegularFile == true else { continue }
                // Файл в iCloud ещё не скачан — просим iOS скачать его
                // VERIFY: поведение файлов iCloud Drive в подключённой папке проверить на телефоне
                if let status = values?.ubiquitousItemDownloadingStatus, status != .current {
                    try? fm.startDownloadingUbiquitousItem(at: item)
                }
                let relative: String
                if let key = root.key {
                    let full = item.resolvingSymlinksInPath().path
                    guard full.hasPrefix(rootPath + "/") else { continue }
                    relative = key + "/" + String(full.dropFirst(rootPath.count + 1))
                } else {
                    guard let rel = LibraryPaths.relativePath(for: item), !rel.isEmpty else { continue }
                    // Файлы, оставшиеся в Inbox, в библиотеку не берём
                    if rel.hasPrefix("Inbox/") { continue }
                    relative = rel
                }
                result.append(ScannedFile(relativePath: relative, size: Int64(values?.fileSize ?? 0)))
            }
        }
        return result
    }

    /// Подпапки в заданной папке (относительный путь, "" — корень), по алфавиту.
    static func subfolders(of folder: String) -> [String] {
        let fm = FileManager.default
        let dir = LibraryPaths.url(forRelative: folder)
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return [] }
        var result: [String] = []
        // В корне «Музыки» подключённые папки идут первыми
        if folder.isEmpty {
            result += LinkedFolders.shared.openRoots.map(\.key)
        }
        for name in names {
            if name.hasPrefix(".") { continue }
            if folder.isEmpty && name == "Inbox" { continue }
            var isDir: ObjCBool = false
            let path = dir.appendingPathComponent(name).path
            if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                result.append(name)
            }
        }
        let linked = result.filter { LinkedFolders.isLinked($0) }
        let local = result.filter { !LinkedFolders.isLinked($0) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return linked + local
    }
}
