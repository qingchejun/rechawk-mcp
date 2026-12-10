import Foundation

/// Reads what RecHawk wrote for AI tools. Never writes anything.
final class Library {
    let root: URL
    private var cache: [String: (stamp: Date, file: AIReadFile)] = [:]

    init(root: URL) { self.root = root }

    static var standardRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RecHawk", isDirectory: true)
    }

    var sessions: URL { root.appendingPathComponent("Sessions", isDirectory: true) }

    /// nil: RecHawk hasn't written it yet (not opened since it was updated)
    func access() -> AIAccessFile? {
        let url = root.appendingPathComponent(AIAccessFile.fileName)
        guard let data = try? Data(contentsOf: url),
              let file = try? AIReadCoding.decoder().decode(AIAccessFile.self, from: data),
              file.version <= AIAccessFile.currentVersion else { return nil }
        return file
    }

    /// Every recording RecHawk has prepared, newest first
    func recordings() -> [AIReadFile] {
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: sessions, includingPropertiesForKeys: nil)) ?? []
        var out: [AIReadFile] = []
        var seen: Set<String> = []
        for folder in folders {
            let url = folder.appendingPathComponent(AIReadFile.fileName)
            guard let stamp = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else { continue }
            let key = folder.lastPathComponent
            seen.insert(key)
            if let hit = cache[key], hit.stamp == stamp {
                out.append(hit.file)
                continue
            }
            guard let data = try? Data(contentsOf: url),
                  let file = try? AIReadCoding.decoder().decode(AIReadFile.self, from: data),
                  file.version <= AIReadFile.currentVersion else { continue }
            cache[key] = (stamp, file)
            out.append(file)
        }
        cache = cache.filter { seen.contains($0.key) }
        return out.sorted { $0.createdAt > $1.createdAt }
    }

    func recording(_ id: String) -> AIReadFile? {
        recordings().first { $0.id == id }
    }
}

extension AIAccessFile {
    /// Pro, and not past the time RecHawk vouched for it
    func isPro(now: Date = Date()) -> Bool { pro && (proUntil.map { now < $0 } ?? true) }
    func canRead(_ id: String, now: Date = Date()) -> Bool { isPro(now: now) || readable.contains(id) }
}
