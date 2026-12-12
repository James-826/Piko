import AppKit

func sample(_ color: NSColor) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 5, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    for x in 0..<8 { for y in 0..<5 { let pixel = bitmap.bitmapData! + y * bitmap.bytesPerRow + x * 4
        pixel[0] = color == .red ? 255 : 0
        pixel[2] = color == .blue ? 255 : 0
        pixel[3] = 255 } }
    return bitmap.representation(using: .png, properties: [:])!
}

@main struct Checks {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("input")
        try fm.createDirectory(at: source, withIntermediateDirectories: true)
        precondition(Library.location(in: root).path == root.appendingPathComponent("Piko/Library").path)
        let legacy = root.appendingPathComponent("Snip/Library")
        var previous = try Library(legacy)
        _ = try previous.addGroup("已有分组")
        precondition(Library.location(in: root).path == legacy.path)
        print("PASS new and legacy library paths")
        let original = source.appendingPathComponent("森林.png")
        let red = sample(.red), blue = sample(.blue)
        try red.write(to: original)
        var watch = FolderScan(source)
        precondition(watch.poll().isEmpty, "Skip historical files")
        let fresh = source.appendingPathComponent("瀑布.PNG")
        try blue.write(to: fresh)
        precondition(watch.poll().isEmpty)
        precondition(watch.poll().map(\.lastPathComponent) == ["瀑布.PNG"])
        precondition(watch.poll().isEmpty)
        print("PASS folder baseline and stability")

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("ignore", forType: .string)
        precondition(inputs(board).isEmpty)
        board.clearContents()
        board.setData(red, forType: .png)
        precondition(inputs(board).count == 1)
        board.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
        precondition(inputs(board).isEmpty)
        board.clearContents()
        board.writeObjects([original as NSURL, fresh as NSURL])
        precondition(inputs(board).count == 2)
        print("PASS clipboard text, bitmap, sensitive type, multiple files")

        let storage = root.appendingPathComponent("library")
        var library = try Library(storage)
        let group = try library.addGroup(" 森林 ")
        precondition(group.name == "森林")
        let prepared = try inputs(board).map { try $0.prepare() }
        let first = try library.insert(prepared[0], group: group.id)!
        let second = try library.insert(prepared[1], group: group.id)!
        precondition(first.width == 8 && first.height == 5)
        let duplicate = try library.insert(try Input.bitmap(red).prepare(), group: group.id)
        precondition(duplicate == nil)
        precondition((try? Input.bitmap(Data([0,1])).prepare()) == nil)
        try library.annotate(first.id, "前景树木")
        try library.move([second.id], to: nil)
        library = try Library(storage)
        precondition(library.assets.count == 2 && library.groups.count == 1)
        precondition(library.assets.first(where: {$0.id == second.id})!.group == nil)
        let selected = library.assets.sorted { $0.title < $1.title }
        precondition(selected.contains { $0.note == "前景树木" })
        print("PASS decoded files, deduplication, groups, notes and persistence")

        let pack = try library.export(selected, into: root, title: "../森林/场景")
        let again = try library.export(selected, into: root, title: "../森林/场景")
        precondition(pack.folder != again.folder && pack.folder.deletingLastPathComponent().path == root.path)
        precondition(pack.prompt.contains("前景树木") && pack.prompt.contains(pack.folder.path))
        let files = try fm.contentsOfDirectory(atPath: pack.folder.path)
        precondition(files.count == 3 && files.contains("AGENT.md"))
        for (index, asset) in selected.enumerated() {
            let file = files.first { $0.hasPrefix("0\(index + 1)") }!
            let content = try Data(contentsOf: pack.folder.appendingPathComponent(file))
            precondition(content == (asset.id == first.id ? red : blue))
        }
        var shots = try Library(root.appendingPathComponent("shots"))
        let a = try shots.insert(Input.bitmap(red).prepare(), group: nil)!
        let b = try shots.insert(Input.bitmap(blue).prepare(), group: nil)!
        let black = sample(.black)
        let c = try shots.insert(Input.bitmap(black).prepare(), group: nil)!
        let picker = Desk(shots, board: board)
        picker.toggleClipboard()
        picker.toggle(b)
        picker.toggle(c)
        picker.toggle(a)
        let payloads = board.pasteboardItems ?? []
        precondition(payloads.count == 3, "Selecting three screenshots must immediately put three items on the pasteboard")
        precondition(payloads.compactMap { $0.data(forType: .png) } == [blue,black,red], "Real PNG data in click order")
        precondition(payloads.allSatisfy { !$0.types.contains(.string) })
        let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        precondition(urls == [b,c,a].map(shots.file))
        let images = board.readObjects(forClasses: [NSImage.self]) as? [NSImage]
        precondition(images?.count == 3)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.6))
        precondition(picker.notice.isEmpty && picker.busy == 0 && picker.library.assets.count == 3, "Do not re-import own copy")
        picker.toggleClipboard()
        picker.toggle(c)
        precondition(board.pasteboardItems?.count == 2)
        picker.toggle(a)
        precondition(board.pasteboardItems?.first?.data(forType: .png) == blue)
        print("PASS three ordered images received via PNG, file URLs and NSImage, deselect, no capture loop")
        let work = Desk(shots, board: board)
        work.toggle(b)
        work.toggle(a)
        work.create("森林")
        let forest = work.scope
        precondition(work.visible.count == 2, "Create a group directly from the selected images")
        precondition(work.library.assets.count == 3)
        work.scope = .all
        work.toggle(c)
        work.remove()
        precondition(work.visible.count == 2 && fm.fileExists(atPath: shots.file(c).path), "Recoverable delete")
        let restarted = Desk(try Library(shots.root), board: board)
        restarted.scope = .trash
        precondition(restarted.visible.map(\.id) == [c.id])
        work.undoDelete()
        precondition(work.visible.count == 3)
        precondition(work.drop([shots.file(c)], into: forest))
        precondition(work.library.assets.count == 3 && work.library.assets.allSatisfy { $0.group == forest.target })
        work.copyGroup(forest)
        precondition(work.scope == .all && work.order.isEmpty && board.pasteboardItems?.count == 3)
        work.selectAll()
        work.remove()
        precondition(work.visible.isEmpty && work.library.trash.count == 3)
        work.scope = .trash
        let unchanged = board.changeCount
        work.selectAll()
        precondition(board.changeCount == unchanged)
        work.restore()
        work.scope = forest
        precondition(work.visible.count == 3)
        work.toggle(c)
        work.toggle(a, extending: true)
        precondition(work.chosen.map(\.id) == [c.id,b.id,a.id])
        print("PASS quick grouping, sidebar drop, copy group, range selection, recoverable deletion, restart, undo")
        picker.autoCopy = false
        let stamp = board.changeCount
        picker.selectAll()
        precondition(stamp == board.changeCount)
        picker.copyImages()
        precondition(board.pasteboardItems?.count == 3)
        let saved = board.changeCount
        try fm.removeItem(at: shots.file(b))
        picker.copyImages()
        precondition(picker.problem != nil && board.changeCount == saved, "A missing file must not replace clipboard with partial batch")
        print("PASS manual copy mode and missing file handling")
        let desk = Desk(library, board: board)
        desk.toggle(second)
        desk.toggle(first)
        precondition(desk.chosen.map(\.id) == [second.id, first.id])
        precondition(desk.dragFiles(first).count == 2)
        desk.query = ""
        precondition(desk.chosen.count == 2, "Unchanged search must preserve selection")
        desk.copyWeb()
        let message = board.string(forType: .string)!
        precondition(message.contains("前景树木") && !message.contains(storage.path))
        desk.query = "前景"
        precondition(desk.visible.count == 1 && desk.chosen.isEmpty)
        desk.query = ""
        desk.selectAll()
        precondition(desk.chosen.count == 2)
        desk.scope = .album(group.id)
        precondition(desk.chosen.isEmpty && desk.visible.count == 1)
        precondition(!desk.collecting)
        print("PASS filter, ordered batch drag, web prompt and session privacy")
        precondition(message.contains(first.filename) && message.contains(second.filename), "Web prompt needs the exact upload filenames")
        let tiff = NSBitmapImageRep(data: red)!.tiffRepresentation!
        let bitmap = try Input.bitmap(tiff).prepare()
        precondition(bitmap.ext == "png", "Clipboard TIFF should be web-ready")
        let localTiff = root.appendingPathComponent("原图.tiff")
        try tiff.write(to: localTiff)
        let raw = try Input.file(localTiff).prepare()
        precondition(raw.bytes == tiff)
        let other = try shots.insert(raw, group: nil)!
        let converter = Desk(shots, board: board)
        converter.toggle(other)
        let png = board.pasteboardItems?.first?.data(forType: .png)
        precondition(png?.starts(with: [137,80,78,71]) == true, "File TIFF must also paste as PNG")
        print("PASS web names and clipboard TIFF conversion")
        let collector = Desk(try Library(root.appendingPathComponent("capture")), board: board)
        board.clearContents()
        board.setData(red, forType: .png)
        collector.toggleClipboard()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
        precondition(collector.library.assets.isEmpty)
        for bytes in [blue,red] {
            board.clearContents()
            board.setData(bytes, forType: .png)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.65))
        }
        collector.toggleClipboard()
        precondition(collector.library.assets.count == 2)
        print("PASS live timer collects two new copies and skips previous clipboard")
        desk.rename(group, "山谷")
        precondition(desk.title == "山谷")
        desk.ungroup(group)
        let moved = try Library(storage)
        precondition(moved.assets.count == 2 && moved.assets.allSatisfy { $0.group == nil } && moved.groups.isEmpty)
        precondition(desk.scope == .loose)
        print("PASS rename and dissolve group without deleting images")
        library = moved
        try library.remove([first.id])
        let reloaded = try Library(storage)
        precondition(reloaded.assets.count == 1 && fm.fileExists(atPath: original.path))
        print("PASS unique numbered exports, original bytes, local removal")
    }
}
