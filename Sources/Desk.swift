import AppKit
import Combine

enum Scope: Equatable {
    case all, loose, trash, album(UUID)
    var target: UUID? {
        if case .album(let id) = self { return id }
        return nil
    }
}

final class Desk: ObservableObject {
    @Published private(set) var library: Library
    @Published var scope: Scope = .all { didSet { if oldValue != scope { query = ""; order = [] } } }
    @Published var query = "" { didSet { if oldValue != query { order = [] } } }
    @Published var order: [UUID] = []
    @Published var autoCopy = true
    @Published private(set) var copied: [UUID] = []
    @Published private(set) var collecting = false
    @Published private(set) var watched: URL?
    @Published var notice = ""
    @Published var problem: String?
    @Published var pinned = false
    @Published var shortcut = "⌃ ⌥ S"
    @Published var busy = 0
    @Published var lastPackage: URL?
    @Published private(set) var undoBatches: [Set<UUID>] = []
    @Published var creating = false
    @Published var confirmingPurge = false
    private let board: NSPasteboard
    private var change = 0
    private var clipTimer: Timer?
    private var folderTimer: Timer?
    private var dismiss: DispatchWorkItem?
    private let io = DispatchQueue(label: "piko.decode", qos: .userInitiated)

    init(_ library: Library, board: NSPasteboard = .general) {
        self.library = library
        self.board = board
    }

    var title: String {
        switch scope {
        case .trash: return "最近删除"
        case .all: return "全部图片"
        case .loose: return "未分组"
        case let .album(id): return library.groups.first(where: { $0.id == id })?.name ?? "素材"
        }
    }
    func members(_ filter: Scope) -> [Asset] {
        switch filter {
        case .trash: return library.trash.sorted { ($0.discarded ?? .distantPast) > ($1.discarded ?? .distantPast) }
        case .all: return library.assets
        default: return library.assets.filter { $0.group == filter.target }
        }
    }
    var visible: [Asset] {
        let items = members(scope)
        guard !query.isEmpty else { return items }
        return items.filter { $0.title.localizedCaseInsensitiveContains(query) || $0.note.localizedCaseInsensitiveContains(query) }
    }
    var chosen: [Asset] {
        let pool = scope == .trash ? library.trash : library.assets
        let dict = Dictionary(uniqueKeysWithValues: pool.map { ($0.id, $0) })
        return order.compactMap { dict[$0] }
    }
    func toggle(_ item: Asset, extending: Bool = false) {
        if extending, let last = order.last {
            let ids = visible.map(\.id)
            if let start = ids.firstIndex(of: last), let end = ids.firstIndex(of: item.id) {
                let existing = Set(order)
                order += stride(from: start, through: end, by: start <= end ? 1 : -1).map { ids[$0] }.filter { !existing.contains($0) }
            }
        } else if let i = order.firstIndex(of: item.id) { order.remove(at: i) }
        else { order.append(item.id) }
        if autoCopy && scope != .trash { copyImages() }
    }
    func selectAll() {
        order = visible.map(\.id)
        if autoCopy && scope != .trash { copyImages() }
    }

    func copyGroup(_ filter: Scope) {
        let assets = members(filter)
        if writeImages(assets) { say("已复制整组 \(assets.count) 张 · ⌘V 粘贴") }
    }

    func copyImages() {
        guard !order.isEmpty, scope != .trash else { return }
        let selected = chosen
        guard selected.count == order.count else { problem = "部分图片已移除，请重新选择"; return }
        _ = writeImages(selected)
    }

    private func writeImages(_ assets: [Asset]) -> Bool {
        guard !assets.isEmpty else { return false }
        do {
            let items = try assets.map { try imageClipboardItem(library.file($0)) }
            board.clearContents()
            defer { change = board.changeCount }
            guard board.writeObjects(items) else { throw PikoError("写入剪贴板失败，请重试") }
            copied = assets.map(\.id)
            notice = ""
            return true
        } catch { problem = error.localizedDescription; return false }
    }

    func copyAndHide() {
        guard scope != .trash && !order.isEmpty else { return }
        refreshCopyState()
        if copied != order && !writeImages(chosen) { return }
        NSApp.hide(nil)
    }

    func refreshCopyState() {
        if board.changeCount != change { copied = [] }
    }
    func dragFiles(_ asset: Asset) -> [URL] {
        order.contains(asset.id) ? chosen.map(library.file) : [library.file(asset)]
    }
    func perform(_ block: () throws -> Void) {
        do { try block() } catch { problem = error.localizedDescription }
    }
    func say(_ message: String) {
        notice = message
        dismiss?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.notice = "" }
        dismiss = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5, execute: work)
    }
    func move(to album: UUID?, ids: Set<UUID>? = nil) {
        let chosenIDs = ids ?? Set(order)
        perform {
            try library.move(chosenIDs, to: album)
            order.removeAll { chosenIDs.contains($0) }
            let name = library.groups.first(where: { $0.id == album })?.name ?? "未分组"
            say("已将 \(chosenIDs.count) 张移到「\(name)」")
        }
    }

    @discardableResult
    func drop(_ urls: [URL], into destination: Scope) -> Bool {
        let files = urls.filter { $0.isFileURL && isImage($0) }
        guard !files.isEmpty else { return false }
        let local = Dictionary(uniqueKeysWithValues: library.assets.map { (library.file($0).standardizedFileURL.path, $0.id) })
        let ids = Set(files.compactMap { local[$0.standardizedFileURL.path] })
        if !ids.isEmpty {
            if destination == .trash { remove(ids) }
            else if destination != .all { move(to: destination.target, ids: ids) }
        }
        let external = files.filter { $0.deletingLastPathComponent().standardizedFileURL.path != library.root.standardizedFileURL.path }
        if !external.isEmpty && destination != .trash {
            receive(external.map(Input.file), into: destination)
            return true
        }
        return !ids.isEmpty
    }

    func create(_ name: String) {
        let ids = scope == .trash ? Set<UUID>() : Set(order)
        perform {
            let album = try library.addGroup(name, including: ids)
            scope = .album(album.id)
        }
    }
    func rename(_ album: Album, _ name: String) {
        perform { try library.rename(album, name) }
    }
    func ungroup(_ album: Album) {
        perform {
            try library.ungroup(album)
            if scope.target == album.id { scope = .loose }
            say("分组已解散，图片保留在未分组中")
        }
    }
    func note(_ text: String, for item: Asset) {
        perform { try library.annotate(item.id, text) }
    }
    func remove(_ ids: Set<UUID>? = nil) {
        let batch = ids ?? Set(order)
        guard !batch.isEmpty, scope != .trash else { return }
        perform {
            try library.setDiscarded(batch, true)
            undoBatches.append(batch)
            order.removeAll { batch.contains($0) }
            say("已删除 \(batch.count) 张 · ⌘Z 撤销")
        }
    }
    func undoDelete() {
        guard let ids = undoBatches.last else { return }
        restore(ids)
    }
    private func finishDeletion(_ ids: Set<UUID>) {
        undoBatches = undoBatches.map { $0.subtracting(ids) }.filter { !$0.isEmpty }
        order.removeAll { ids.contains($0) }
    }
    func restore(_ ids: Set<UUID>? = nil) {
        let batch = ids ?? Set(order)
        perform {
            try library.setDiscarded(batch, false)
            finishDeletion(batch)
            say("已恢复 \(batch.count) 张图片")
        }
    }
    func purge() {
        guard scope == .trash && !order.isEmpty else { return }
        let batch = Set(order)
        perform {
            try library.remove(batch)
            finishDeletion(batch)
            say("已永久删除 \(batch.count) 张")
        }
    }

    func receive(_ items: [Input], into destination: Scope? = nil) {
        guard !items.isEmpty else { return }
        let group = (destination ?? scope).target
        busy += items.count
        for input in items {
            io.async {
                let result = Result { try input.prepare() }
                // Serialize index updates with user edits and cap queued image data.
                DispatchQueue.main.sync {
                    self.busy -= 1
                    self.perform {
                        let item = try self.library.insert(result.get(), group: group)
                        if item == nil { self.say("已跳过本组中的重复图片") }
                    }
                }
            }
        }
    }
    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { receive(panel.urls.map(Input.file)) }
    }
    func paste() {
        let batch = inputs(board)
        if batch.isEmpty { say("剪贴板中没有可导入的图片") }
        else { receive(batch) }
    }
    func toggleClipboard() {
        clipTimer?.invalidate()
        collecting.toggle()
        if collecting {
            change = board.changeCount
            clipTimer = Timer.scheduledTimer(withTimeInterval: 0.32, repeats: true) { [weak self] _ in
                guard let self, self.board.changeCount != self.change else { return }
                self.copied = []
                self.change = self.board.changeCount
                self.receive(inputs(self.board))
            }
        }
    }
    func toggleFolder() {
        folderTimer?.invalidate()
        if watched != nil { watched = nil; return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = "监听新增图片"
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard url.standardizedFileURL != library.root.standardizedFileURL else {
            problem = "请选择素材库以外的目录"; return
        }
        var scan = FolderScan(url)
        if let error = scan.error { problem = error; return }
        watched = url
        folderTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let fresh = scan.poll()
            if let error = scan.error {
                timer.invalidate()
                self.watched = nil
                self.problem = error
            } else { self.receive(fresh.map(Input.file)) }
        }
    }

    private func copy(_ text: String) {
        board.clearContents()
        board.setString(text, forType: .string)
        copied = []
        change = board.changeCount
    }
    func copyPaths() {
        copy(chosen.map { library.file($0).path }.joined(separator: "\n"))
        say("已复制 \(order.count) 个文件路径")
    }
    func copyWeb() {
        var lines = ["请根据这 \(order.count) 张图片和下面的用途说明制作游戏场景。请先检查每张图片。"]
        for (i, item) in chosen.enumerated() {
            lines.append("\(i + 1). \(item.filename) — \(item.title)（\(item.width)×\(item.height)） \(item.note)")
        }
        copy(lines.joined(separator: "\n"))
        say("已复制说明，请把选中的图片拖到网页")
    }
    func package() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "在此创建素材包"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        perform {
            let pack = try library.export(chosen, into: url, title: title)
            copy(pack.prompt)
            lastPackage = pack.folder
            say("已导出素材包，指令已复制")
        }
    }
}
