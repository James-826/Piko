import Foundation

struct Album: Identifiable, Codable {
    let id: UUID
    var name: String
}

struct Asset: Identifiable, Codable {
    let id: UUID
    let hash: String
    let title: String
    let ext: String
    let width: Int
    let height: Int
    var group: UUID?
    var note = ""
    var discarded: Date?
    var filename: String { id.uuidString + "." + ext }
}

struct Package {
    let folder: URL
    let prompt: String
}

struct Library {
    private struct Index: Codable {
        var groups: [Album] = []
        var assets: [Asset] = []
    }
    let root: URL
    private var index: Index
    var assets: [Asset] { index.assets.filter { $0.discarded == nil } }
    var trash: [Asset] { index.assets.filter { $0.discarded != nil } }
    var groups: [Album] { index.groups }
    private var metadata: URL { root.appendingPathComponent("index.json") }
    private let fm = FileManager.default

    static func location(in support: URL) -> URL {
        let current = support.appendingPathComponent("Piko/Library", isDirectory: true)
        let legacy = support.appendingPathComponent("Snip/Library", isDirectory: true)
        let fm = FileManager.default
        if !fm.fileExists(atPath: current.appendingPathComponent("index.json").path),
           fm.fileExists(atPath: legacy.appendingPathComponent("index.json").path) {
            return legacy
        }
        return current
    }

    init(_ root: URL) throws {
        self.root = root
        index = Index()
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        if fm.fileExists(atPath: metadata.path) {
            index = try JSONDecoder().decode(Index.self, from: Data(contentsOf: metadata))
        }
    }

    func file(_ asset: Asset) -> URL { root.appendingPathComponent(asset.filename) }

    private mutating func commit(_ changes: (inout Index) -> Void) throws {
        var next = index
        changes(&next)
        try JSONEncoder().encode(next).write(to: metadata, options: .atomic)
        index = next
    }

    mutating func addGroup(_ text: String, including ids: Set<UUID> = []) throws -> Album {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !groups.contains(where: { $0.name == name }) else {
            throw PikoError("请填写一个未使用的分组名")
        }
        let album = Album(id: UUID(), name: name)
        try commit { state in
            state.groups.append(album)
            for i in state.assets.indices where ids.contains(state.assets[i].id) {
                state.assets[i].group = album.id
            }
        }
        return album
    }

    mutating func rename(_ group: Album, _ text: String) throws {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let idx = groups.firstIndex(where: { $0.id == group.id }) else { return }
        guard !name.isEmpty, !groups.contains(where: { $0.id != group.id && $0.name == name }) else {
            throw PikoError("请填写一个未使用的分组名")
        }
        try commit { $0.groups[idx].name = name }
    }

    mutating func ungroup(_ album: Album) throws {
        try commit { state in
            state.groups.removeAll { $0.id == album.id }
            for i in state.assets.indices where state.assets[i].group == album.id {
                state.assets[i].group = nil
            }
        }
    }

    mutating func insert(_ p: Prepared, group: UUID?) throws -> Asset? {
        let group = groups.first(where: { $0.id == group })?.id
        guard !assets.contains(where: { $0.hash == p.hash && $0.group == group }) else { return nil }
        let item = Asset(id: UUID(), hash: p.hash, title: p.title, ext: p.ext, width: p.width, height: p.height, group: group)
        let url = file(item)
        try p.bytes.write(to: url, options: .atomic)
        do { try commit { $0.assets.insert(item, at: 0) } }
        catch { try? fm.removeItem(at: url); throw error }
        return item
    }

    mutating func move(_ ids: Set<UUID>, to group: UUID?) throws {
        try commit { state in
            for i in state.assets.indices where ids.contains(state.assets[i].id) {
                state.assets[i].group = group
            }
        }
    }

    mutating func annotate(_ id: UUID, _ text: String) throws {
        guard let offset = index.assets.firstIndex(where: { $0.id == id }) else { return }
        try commit { $0.assets[offset].note = text.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    mutating func setDiscarded(_ ids: Set<UUID>, _ value: Bool) throws {
        let time = value ? Date() : nil
        try commit { state in
            for i in state.assets.indices where ids.contains(state.assets[i].id) {
                state.assets[i].discarded = time
            }
        }
    }

    mutating func remove(_ ids: Set<UUID>) throws {
        let files = index.assets.filter { ids.contains($0.id) }.map(file)
        try commit { $0.assets.removeAll { ids.contains($0.id) } }
        for url in files where fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
    }

    func export(_ items: [Asset], into base: URL, title: String) throws -> Package {
        guard !items.isEmpty else { throw PikoError("请先选择图片") }
        func clean(_ name: String) -> String {
            let safe = name.components(separatedBy: CharacterSet(charactersIn: "/:").union(.controlCharacters)).joined(separator: "-")
            return String(safe.prefix(45))
        }
        let folder = base.appendingPathComponent("Piko-\(clean(title))-\(UUID().uuidString.prefix(6))", isDirectory: true)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            var lines = ["请逐张检查以下 \(items.count) 张图片，结合素材用途制作游戏场景。保留原图，另存处理结果。", "素材目录：\(folder.path)", ""]
            for (offset, asset) in items.enumerated() {
                let name = String(format: "%02d", offset + 1) + "-\(clean(asset.title)).\(asset.ext)"
                try fm.copyItem(at: file(asset), to: folder.appendingPathComponent(name))
                lines.append("- \(name)（\(asset.width)×\(asset.height)） \(asset.note)")
            }
            let prompt = lines.joined(separator: "\n")
            try prompt.write(to: folder.appendingPathComponent("AGENT.md"), atomically: true, encoding: .utf8)
            return Package(folder: folder, prompt: prompt)
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }
}
