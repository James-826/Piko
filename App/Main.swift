import Combine
import SwiftUI
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate {
    var desk: Desk!
    var window: NSWindow!
    private var hotKey: EventHotKeyRef?
    private var status: NSStatusItem?
    private var listener: AnyCancellable?
    private var smoking = CommandLine.arguments.contains("--smoke-test")

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let root: URL
            if smoking {
                root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            } else {
                let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                root = Library.location(in: support)
            }
            let clipboard = smoking ? NSPasteboard.withUniqueName() : .general
            desk = Desk(try Library(root), board: clipboard)
            if !smoking {
                desk.autoCopy = !UserDefaults.standard.bool(forKey: "manualCopyOnly")
            }
            window = makeWindow(desk)
            installMenus()
            window.initialFirstResponder = window.contentView
            if smoking {
                precondition(window.contentView != nil && NSApp.mainMenu?.items.count == 2 && !desk.collecting)
                var testLibrary = try Library(root)
                for hue in [0.1, 0.4, 0.7] {
                    let image = ImageRenderer(content: Landscape(hue: hue).frame(width: 64, height: 40)).cgImage!
                    let bytes = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
                    _ = try testLibrary.insert(Input.bitmap(bytes).prepare(), group: nil)
                }
                desk = Desk(testLibrary, board: clipboard)
                desk.autoCopy = false
                desk.selectAll()
                let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "c", charactersIgnoringModifiers: "c", isARepeat: false, keyCode: UInt16(kVK_ANSI_C))!
                let handled = NSApp.mainMenu!.performKeyEquivalent(with: event)
                precondition(handled && clipboard.pasteboardItems?.count == 3, "Command-C must copy three images")
                print("PASS Command-C menu shortcut with 3 images")
                clipboard.releaseGlobally()
                try FileManager.default.removeItem(at: root)
                print("PASS launched app, window, menus, defaults")
                NSApp.terminate(nil)
                return
            }
            window.setFrameAutosaveName("PikoMain")
            installShortcut()
            show()
        } catch {
            if smoking { fatalError(error.localizedDescription) }
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
        }
    }
    @objc func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
    @objc func toggle() {
        if window.isKeyWindow { window.orderOut(nil) } else { show() }
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        desk?.refreshCopyState()
    }
    @objc func copySelection() {
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView {
            text.copy(nil)
        } else {
            desk.copyImages()
        }
    }
    @objc func capture() { desk.toggleClipboard() }
    @objc func paste() {
        if NSApp.keyWindow?.firstResponder is NSTextView { NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil) }
        else { desk.paste() }
    }
    @objc func selectAll() {
        if NSApp.keyWindow?.firstResponder is NSTextView { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
        else { desk.selectAll() }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
    private func installMenus() {
        let bar = NSMenu()
        let appMenu = NSMenu(title: "Piko")
        let edit = NSMenu(title: "编辑")
        for menu in [appMenu, edit] {
            let item = NSMenuItem()
            item.submenu = menu
            bar.addItem(item)
        }
        appMenu.addItem(withTitle: "显示 Piko", action: #selector(show), keyEquivalent: "1").target = self
        appMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: "隐藏 Piko", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "退出 Piko", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "拷贝", action: #selector(copySelection), keyEquivalent: "c").target = self
        edit.addItem(withTitle: "粘贴", action: #selector(paste), keyEquivalent: "v").target = self
        edit.addItem(withTitle: "全选", action: #selector(selectAll), keyEquivalent: "a").target = self
        NSApp.mainMenu = bar

        let tray = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status = tray
        let menu = NSMenu()
        menu.addItem(withTitle: "显示 Piko", action: #selector(show), keyEquivalent: "").target = self
        let clip = menu.addItem(withTitle: "收集剪贴板图片", action: #selector(capture), keyEquivalent: "")
        clip.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 Piko", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        tray.menu = menu
        listener = desk.$collecting.combineLatest(desk.$watched).sink { enabled, folder in
            clip.state = enabled ? .on : .off
            let recording = enabled || folder != nil
            tray.button?.image = NSImage(systemSymbolName: recording ? "square.stack.3d.up.fill" : "square.stack.3d.up", accessibilityDescription: "Piko")
            tray.button?.toolTip = recording ? "Piko 正在收集图片" : "Piko"
        }
    }

    private func installShortcut() {
        let signature: OSType = 0x50494B4F
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(GetApplicationEventTarget(), { _,event,_ in
            var key = EventHotKeyID()
            guard let event, GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                  key.signature == 0x50494B4F else { return OSStatus(eventNotHandledErr) }
            DispatchQueue.main.async { (NSApp.delegate as? AppDelegate)?.toggle() }
            return noErr
        }, 1, &event, nil, nil)
        let id = EventHotKeyID(signature: signature, id: 1)
        if result != noErr || RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &hotKey) != noErr {
            desk.shortcut = "快捷键不可用"
        }
    }
}

@main struct Piko {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
