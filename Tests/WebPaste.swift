import SwiftUI
import WebKit

// Explicit, opt-in end-to-end test. Never read the user's clipboard contents.
@main struct WebPaste {
    @MainActor static func main() async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var library = try Library(folder)
        for i in 0..<3 {
            let image = ImageRenderer(content: Landscape(hue: Double(i) * 0.2).frame(width: CGFloat(100+i), height: 80)).cgImage!
            let bytes = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
            _ = try library.insert(Input.bitmap(bytes).prepare(), group: nil)
        }
        if CommandLine.arguments.contains("--chromium") {
            let board = NSPasteboard.general
            guard (board.types ?? []).isEmpty else { throw PikoError("Clipboard not empty, skipped test") }
            let desk = Desk(library, board: board)
            desk.selectAll()
            let version = board.changeCount
            defer { if board.changeCount == version { board.clearContents() } }
            let expected = try desk.chosen.map { try Data(contentsOf: library.file($0)).count }
            FileHandle.standardOutput.write(try JSONEncoder().encode(expected) + Data([10]))
            for _ in 0..<100 {
                try await Task.sleep(nanoseconds: 50_000_000)
                if FileManager.default.fileExists(atPath: CommandLine.arguments.last!) { break }
            }
            return
        }
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .init(x: 0, y: 0, width: 360, height: 100), configuration: cfg)
        let window = NSWindow(contentRect: web.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Piko · 粘贴测试"
        window.contentView = web
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        web.loadHTMLString("""
        <meta charset="UTF-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'">
        <div contenteditable="true">Piko · 在本机测试粘贴三张图</div>
        <script>
        window.sizes=null;
        document.addEventListener("paste", e=>{
          e.preventDefault();
          let files = Array.from(e.clipboardData.files);
          window.sizes = files.filter(f=>f.type==="image/png" && f.size>0).map(f=>f.size);
        });
        document.querySelector("div").focus();
        </script>
        """, baseURL: nil)
        for _ in 0..<50 {
            try await Task.sleep(nanoseconds: 50_000_000)
            if !web.isLoading { break }
        }
        window.makeFirstResponder(web)
        _ = try await web.evaluateJavaScript("document.querySelector('div').focus(); true")
        let board = NSPasteboard.general
        guard (board.types ?? []).isEmpty else { throw PikoError("Clipboard not empty, skipped test") }
        let desk = Desk(library, board: board)
        desk.selectAll()
        let version = board.changeCount
        defer { if board.changeCount == version { board.clearContents() } }
        guard board.pasteboardItems?.count == 3 else { throw PikoError("Expected three clipboard items") }
        let expected = try desk.chosen.map { try Data(contentsOf: library.file($0)).count }
        guard app.sendAction(#selector(NSText.paste(_:)), to: web, from: nil) else { throw PikoError("Paste action unavailable") }
        for _ in 0..<20 {
            try await Task.sleep(nanoseconds: 50_000_000)
            if let sizes = try await web.evaluateJavaScript("window.sizes") as? [Int] {
                print("WebKit received", sizes.count, "PNG files after one paste")
                guard sizes == expected else { throw PikoError("Incomplete paste or different order") }
                print("PASS WebKit paste, all 3 sizes match in order")
                return
            }
        }
        throw PikoError("Paste event timed out")
    }
}
