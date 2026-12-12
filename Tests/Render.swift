import SwiftUI

@main struct Render {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .aqua)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        var lib = try Library(folder)
        let group = try lib.addGroup("森林关卡")
        func render(_ desk: Desk, _ name: String) throws {
            let window = makeWindow(desk)
            window.setContentSize(NSSize(width: name == "dark" ? 850 : 970, height: name == "dark" ? 520 : 625))
            let view = window.contentView!
            window.orderBack(nil)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.6))
            view.layoutSubtreeIfNeeded()
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: rep)
            let png = rep.representation(using: .png, properties: [:])!
            precondition(png.count > 5000 && rep.pixelsWide >= 850)
            try png.write(to: URL(fileURLWithPath: ".build/\(name).png"))
            if name == "batch" || name == "dark" {
                precondition(desk.order.count == 2, "Selection should persist while window is hidden")
                let point = NSPoint(x: 270, y: view.bounds.height - 130)
                let hit = view.hitTest(view.superview!.convert(point, from: nil))
                guard let target = hit as? DragSurface.Source else {
                    fatalError("Gallery failed to deliver clicks to drag surface")
                }
                precondition(target.actions?.files().count == 2)
                for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
                    let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                    if type == .leftMouseDown { target.mouseDown(with: event) }
                    else { target.mouseUp(with: event) }
                }
                precondition(desk.order.count == 1)
                desk.toggle(lib.assets[0])
                print("PASS native hit test, click and batch drag source")
            }
            window.orderOut(nil)
            print("PASS", name, rep.pixelsWide, rep.pixelsHigh)
        }
        try render(Desk(lib, board: board), "empty")
        for i in 0..<7 {
            let image = ImageRenderer(content: Landscape(hue: Double(i) * 0.12).frame(width: 640, height: 400)).nsImage!
            let bytes = NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
            let url = folder.appendingPathComponent("场景设计-0\(i + 1).png")
            try bytes.write(to: url)
            _ = try lib.insert(Input.file(url).prepare(), group: group.id)
        }
        let desk = Desk(lib, board: board)
        desk.scope = .album(group.id)
        desk.toggle(lib.assets[3])
        desk.toggle(lib.assets[0])
        try render(desk, "batch")
        app.appearance = NSAppearance(named: .darkAqua)
        try render(desk, "dark")
        let window = makeWindow(desk)
        window.orderBack(nil)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        window.makeFirstResponder(nil)
        func send(_ key: String, _ code: UInt16, flags: NSEvent.ModifierFlags = []) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)!
            window.sendEvent(event)
        }
        let editor = NSTextView(frame: .init(x: 0, y: 0, width: 100, height: 30))
        window.contentView!.addSubview(editor)
        editor.string = "search"
        editor.setSelectedRange(NSRange(location: 6, length: 0))
        window.makeFirstResponder(editor)
        send("\u{7f}", 51)
        precondition(desk.library.trash.isEmpty && desk.order.count == 2)
        editor.removeFromSuperview()
        window.makeFirstResponder(nil)
        send("\u{7f}", 51)
        precondition(desk.library.trash.count == 2 && desk.order.isEmpty)
        send("z", 6, flags:.command)
        precondition(desk.library.trash.isEmpty && desk.visible.count == 7)
        desk.selectAll()
        send("g", 5, flags:.command)
        precondition(desk.creating)
        desk.creating = false
        send("\u{1b}", 53)
        precondition(desk.order.isEmpty)
        window.orderOut(nil)
        desk.selectAll()
        desk.remove()
        desk.scope = .trash
        desk.selectAll()
        try render(desk, "trash")
        print("PASS Delete, Command-Z, Command-G, Escape")
    }
}
