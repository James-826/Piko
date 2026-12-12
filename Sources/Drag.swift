import SwiftUI

// A separate NSURL writer per file lets Finder and browser upload targets see the whole batch.
struct DragSurface: NSViewRepresentable {
    let files: () -> [URL]
    let tap: () -> Void
    let edit: () -> Void
    func makeNSView(context: Context) -> Source { Source() }
    func updateNSView(_ view: Source, context: Context) { view.actions = self }

    final class Source: NSView, NSDraggingSource {
        var actions: DragSurface?
        private var origin: NSPoint?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(nil)
            origin = event.locationInWindow
        }
        override func mouseUp(with event: NSEvent) {
            guard origin != nil else { return }
            origin = nil
            actions?.tap()
        }
        override func rightMouseDown(with event: NSEvent) { actions?.edit() }
        override func mouseDragged(with event: NSEvent) {
            let point = event.locationInWindow
            guard let start = origin, hypot(point.x - start.x, point.y - start.y) > 4, let urls = actions?.files(), !urls.isEmpty else { return }
            origin = nil
            let p = convert(point, from: nil)
            let items = urls.map { url in
                let item = NSDraggingItem(pasteboardWriter: url as NSURL)
                item.setDraggingFrame(NSRect(x: p.x - 32, y: p.y - 24, width: 64, height: 48),
                                      contents: NSImage(contentsOf: url) ?? NSWorkspace.shared.icon(forFile: url.path))
                return item
            }
            let session = beginDraggingSession(with: items, event: event, source: self)
            session.draggingFormation = .stack
        }
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    }
}

struct Thumbnail: View {
    let url: URL
    @State private var image: CGImage?
    var body: some View {
        ZStack {
            Rectangle().fill(Color.secondary.opacity(0.08))
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            }
        }.task(id: url) {
            let sourceURL = url
            image = await Task.detached(priority: .utility) {
                guard let src = CGImageSourceCreateWithURL(sourceURL as CFURL, nil) else { return nil as CGImage? }
                return makeThumb(src, size: 640)
            }.value
        }
    }
}
