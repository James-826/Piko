import SwiftUI

final class GalleryWindow: NSWindow {
    weak var desk: Desk?
    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown, let desk, attachedSheet == nil,
              !(firstResponder is NSTextView) else { super.sendEvent(event); return }
        let keys = event.modifierFlags.intersection([.command, .control, .option, .shift])
        switch (keys, Int(event.keyCode)) {
        case ([], 51), ([], 117), (.command, 51):
            if !event.isARepeat && !desk.order.isEmpty {
                if desk.scope == .trash { desk.confirmingPurge = true }
                else { desk.remove() }
            }
        case (.command, 6): desk.undoDelete()
        case (.command, 5): if desk.scope != .trash { desk.creating = true }
        case ([], 53): desk.order = []
        case ([], 36), ([], 76): desk.copyAndHide()
        default: super.sendEvent(event)
        }
    }
}

@MainActor func makeWindow(_ desk: Desk) -> NSWindow {
    let window = GalleryWindow(contentRect: NSRect(x: 0, y: 0, width: 970, height: 625),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
    window.desk = desk
    window.title = "Piko"
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: Board(desk: desk).ignoresSafeArea())
    window.minSize = NSSize(width: 850, height: 520)
    window.center()
    return window
}

struct Board: View {
    @ObservedObject var desk: Desk
    @State private var dropScope: Scope?
    @State private var renaming: Album?
    @State private var dissolving: Album?
    @State private var name = ""
    @State private var editing: Asset?
    @State private var note = ""

    @State private var isTarget = false
    @Environment(\.colorScheme) var scheme
    var surface: Color { scheme == .light ? .white : Color(nsColor: .windowBackgroundColor) }
    var active: Color { scheme == .light ? violet : Color(red: 0.68, green: 0.65, blue: 1) }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                header
                Divider()
                gallery
                Divider()
                actions
            }.background(surface)
            .dropDestination(for: URL.self) { urls, _ in
                guard desk.scope != .trash else { return false }
                return desk.drop(urls, into: desk.scope)
            } isTargeted: { isTarget = $0 && desk.scope != .trash }
        }
        .tint(violet)
        .frame(minWidth: 846, minHeight: 490)
        .overlay {
            if isTarget {
                RoundedRectangle(cornerRadius: 14).fill(violet.opacity(0.1))
                    .strokeBorder(violet, style: StrokeStyle(lineWidth: 2, dash: [7,4]))
                    .padding(7).allowsHitTesting(false)
            }
        }
        .alert("解散这个分组？", isPresented: Binding(get: { dissolving != nil }, set: { if !$0 { dissolving = nil } }), presenting: dissolving) { group in
            Button("取消", role: .cancel) {}
            Button("解散", role: .destructive) { desk.ungroup(group) }
        } message: { _ in Text("组内图片会保留在「未分组」中。") }
        .alert("重命名分组", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { group in
            TextField("分组名称", text: $name)
            Button("取消", role: .cancel) {}
            Button("保存") { desk.rename(group, name) }
        }
        .alert("新建分组", isPresented: $desk.creating) {
            TextField("例如：森林关卡", text: $name)
            Button("取消", role: .cancel) {}
            Button("创建") { desk.create(name) }.keyboardShortcut(.defaultAction)
        } message: {
            Text(desk.order.isEmpty || desk.scope == .trash ? "新图片会收集到此分组。" : "将已选的 \(desk.order.count) 张图片移入新分组。")
        }
        .onChange(of: desk.creating) { _, open in if open { name = "" } }
        .alert("永久删除 \(desk.order.count) 张图片？", isPresented: $desk.confirmingPurge) {
            Button("取消", role: .cancel) {}
            Button("永久删除", role: .destructive) { desk.purge() }
        } message: { Text("永久删除后无法恢复。原始文件和已导出的素材包不受影响。") }
        .alert("操作未完成", isPresented: Binding(get: { desk.problem != nil }, set: { if !$0 { desk.problem = nil } })) {
            Button("好") { desk.problem = nil }
        } message: { Text(desk.problem ?? "") }
        .sheet(item: $editing) { item in
            VStack(alignment: .leading, spacing: 15) {
                Text(item.title).font(.headline).lineLimit(1)
                Thumbnail(url: desk.library.file(item)).frame(width: 500, height: 295).clipShape(RoundedRectangle(cornerRadius: 10))
                TextField("写下用途，例如：远景，随镜头缓慢移动", text: $note).textFieldStyle(.roundedBorder)
                HStack {
                    Text("\(item.width) × \(item.height)  ·  \(item.ext.uppercased())").foregroundStyle(.secondary)
                    Spacer()
                    Button("取消") { editing = nil }.keyboardShortcut(.cancelAction)
                    Button("保存用途") { desk.note(note, for: item); editing = nil }.keyboardShortcut(.defaultAction)
                }
            }.padding(22).frame(width: 544)
        }
        .onChange(of: desk.pinned) { _, value in
            NSApp.windows.first(where: { $0.title == "Piko" })?.level = value ? .floating : .normal
        }
    }

    func row(_ text: String, _ icon: String, _ scope: Scope, _ count: Int) -> some View {
        let picked = scope == desk.scope
        return HStack(spacing: 4) {
            Button { desk.scope = scope } label: {
                HStack(spacing: 9) {
                    Image(systemName: icon).frame(width: 17)
                    Text(text).lineLimit(1).fontWeight(picked ? .semibold : .regular)
                    Spacer(minLength: 2)
                    Text(String(count)).font(.system(size: 12).monospacedDigit()).opacity(0.7)
                }.frame(height: 34).contentShape(Rectangle())
            }
            if scope.target != nil && count > 0 {
                Button { desk.copyGroup(scope) } label: {
                    Image(systemName: "doc.on.doc").frame(width: 23, height: 28)
                }.help("复制整组 \(count) 张图片")
            }
        }.buttonStyle(.plain).padding(.horizontal, 9)
        .foregroundStyle(picked ? active : Color.primary)
        .background(picked || dropScope == scope ? violet.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .overlay { if dropScope == scope { RoundedRectangle(cornerRadius: 8).stroke(violet, lineWidth: 1.5) } }
        .dropDestination(for: URL.self) { urls, _ in
            desk.drop(urls, into: scope)
        } isTargeted: { hovering in
            if hovering { dropScope = scope }
            else if dropScope == scope { dropScope = nil }
        }
    }

    var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "square.stack.3d.up.fill").font(.system(size: 19)).foregroundStyle(.white)
                    .frame(width: 31,height: 31).background(violet.gradient, in: RoundedRectangle(cornerRadius: 9))
                Text("Piko").font(.system(size: 23, weight: .bold, design: .rounded))
            }.padding(.leading, 9).padding(.bottom, 19)
            row("全部图片", "square.grid.2x2", .all, desk.library.assets.count)
            row("未分组", "tray", .loose, desk.library.assets.filter { $0.group == nil }.count)
            row("最近删除", "trash", .trash, desk.library.trash.count)
            HStack {
                Text("我的分组").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                Spacer()
                Button { desk.creating = true } label: { Image(systemName: "plus").frame(width: 22,height: 22) }
                    .buttonStyle(.plain).help("新建分组").keyboardShortcut("n")
            }.padding(.horizontal, 9).padding(.top, 17)
            ScrollView {
                VStack(spacing: 3) {
                    ForEach(desk.library.groups) { group in
                        row(group.name, "folder", .album(group.id), desk.library.assets.filter { $0.group == group.id }.count)
                            .contextMenu {
                                Button("复制整组") { desk.copyGroup(.album(group.id)) }
                                Button("重命名…") { name = group.name; renaming = group }
                                Button("解散分组…", role: .destructive) { dissolving = group }
                            }
                    }
                    if desk.library.groups.isEmpty {
                        Button { desk.creating = true } label: {
                            Label("新建分组", systemImage: "folder.badge.plus")
                                .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                        }.buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                }
            }
            if let url = desk.lastPackage {
                Button { NSWorkspace.shared.open(url) } label: { Label("打开最近素材包", systemImage: "shippingbox") }
                    .buttonStyle(.plain).padding(9).foregroundStyle(active)
            }
            Divider().padding(.vertical, 10)
            Toggle(isOn: Binding(get: { desk.autoCopy }, set: { value in
                desk.autoCopy = value
                UserDefaults.standard.set(!value, forKey: "manualCopyOnly")
                if value { desk.copyImages() }
            })) {
                Label("选中即复制", systemImage: "doc.on.doc")
            }.toggleStyle(.switch).controlSize(.small).padding(8)
                .help("选择图片时自动替换系统剪贴板内容，关闭后可用 ⌘C 复制")
            Text("自动收集").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).padding(.leading,9)
            Toggle(isOn: Binding(get: { desk.collecting }, set: { _ in desk.toggleClipboard() })) {
                Label("剪贴板", systemImage: "clipboard")
            }.toggleStyle(.switch).controlSize(.small).padding(8).help("仅在开启后收集新复制的图片")
            Button(action: desk.toggleFolder) {
                HStack {
                    Image(systemName: "folder.badge.gearshape")
                    Text(desk.watched?.lastPathComponent ?? "监听文件夹").lineLimit(1)
                    Spacer()
                    Image(systemName: desk.watched == nil ? "plus.circle" : "stop.circle.fill")
                        .foregroundStyle(desk.watched == nil ? Color.secondary : active)
                }.padding(8).contentShape(Rectangle())
            }.buttonStyle(.plain).help(desk.watched == nil ? "选择一个文件夹，只收集新增和更新的图片" : "停止监听")
            HStack {
                Text("显示 / 隐藏")
                Spacer()
                Text(desk.shortcut).font(.system(size: 12, weight: .medium))
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 9).padding(.top, 14)
        }.padding(.horizontal, 13).padding(.top, 42).padding(.bottom, 20).frame(width: 190)
        .background(scheme == .light ? Color(red: 0.965, green: 0.966, blue: 0.986) : Color.black.opacity(0.12))
    }

    var header: some View {
        HStack(spacing: 13) {
            Text(desk.title).font(.system(size: 21, weight: .semibold)).lineLimit(1)
            Spacer()
            if desk.busy > 0 { ProgressView().controlSize(.small) }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索名称或用途", text: $desk.query).textFieldStyle(.plain)
                if !desk.query.isEmpty {
                    Button { desk.query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 10).frame(width: 177,height: 31)
                .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
            Button { desk.pinned.toggle() } label: {
                Image(systemName: desk.pinned ? "pin.fill" : "pin").foregroundStyle(desk.pinned ? active : Color.secondary)
                    .frame(width: 25,height: 30)
            }.buttonStyle(.plain).help("窗口置顶")
            Button(action: desk.chooseFiles) { Label("导入", systemImage: "plus").padding(.horizontal, 5) }
                .controlSize(.large).keyboardShortcut("o")
        }.padding(.horizontal, 23).padding(.top, 22).padding(.bottom, 16)
    }

    var gallery: some View {
        let items = desk.visible
        return ZStack {
            if items.isEmpty {
                VStack(spacing: 11) {
                    if desk.scope == .trash && desk.query.isEmpty {
                        Image(systemName: "trash").font(.system(size: 38)).foregroundStyle(.secondary)
                        Text("最近删除为空").font(.headline)
                        Text("删除的图片会留在这里，直到手动永久删除。").foregroundStyle(.secondary)
                    } else if desk.query.isEmpty {
                        StackArt().padding(.bottom, 6)
                        Text("把图片拖到这里").font(.system(size: 21,weight: .semibold))
                        Text("开启左侧剪贴板，连续复制的图片就会出现在这里。").foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            Button("选择图片", action: desk.chooseFiles).buttonStyle(PrimaryButton())
                            Button("粘贴图片  ⌘V", action: desk.paste)
                        }.controlSize(.large).padding(.top, 11)
                    } else {
                        Image(systemName: "magnifyingglass").font(.largeTitle).foregroundStyle(.secondary)
                        Text("没有匹配的图片").font(.headline)
                        Button("清除搜索") { desk.query = "" }
                    }
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 178), spacing: 17)], spacing: 18) {
                        ForEach(items) { asset in card(asset) }
                    }.padding(22)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            if !desk.notice.isEmpty {
                Text(desk.notice).padding(.horizontal, 15).padding(.vertical, 9)
                    .background(.regularMaterial, in: Capsule()).shadow(color: .black.opacity(0.1), radius: 6).padding(.bottom, 14)
            }
        }
    }

    func edit(_ item: Asset) { note = item.note; editing = item }

    func card(_ asset: Asset) -> some View {
        let index = desk.order.firstIndex(of: asset.id)
        return VStack(alignment: .leading, spacing: 7) {
            Color.clear.aspectRatio(1.52, contentMode: .fit)
                .overlay { Thumbnail(url: desk.library.file(asset)) }
                .clipShape(RoundedRectangle(cornerRadius: 11))
                .overlay {
                    RoundedRectangle(cornerRadius: 11).strokeBorder(index == nil ? Color.secondary.opacity(0.14) : violet, lineWidth: index == nil ? 1 : 3)
                }
                .overlay(alignment: .topLeading) {
                    if let index {
                        Text(String(index + 1)).font(.system(size: 12,weight: .bold)).foregroundStyle(.white)
                            .frame(width: 24,height: 24).background(violet, in: Circle()).padding(8)
                    }
                }
                .overlay {
                    DragSurface(files: { desk.dragFiles(asset) }, tap: { desk.toggle(asset, extending: NSEvent.modifierFlags.contains(.shift)) }, edit: { edit(asset) })
                }.help("单击多选，Shift 连选，拖到左侧分组，右键预览和标注")
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(asset.note.isEmpty ? asset.title : asset.note).fontWeight(.medium).lineLimit(1)
                    Text("\(String(asset.width)) × \(String(asset.height))  ·  \(asset.ext.uppercased())").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { edit(asset) } label: { Image(systemName: "pencil.line").frame(width: 24, height: 25) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("预览与标注用途")
            }.padding(.horizontal, 3)
        }
    }

    var actions: some View {
        HStack(spacing: 11) {
            if desk.order.isEmpty {
                if !desk.visible.isEmpty { Button("全选", action: desk.selectAll) }
                if desk.scope == .trash {
                    Text("选中图片后可恢复或永久删除").foregroundStyle(.secondary)
                } else {
                    Text(desk.visible.isEmpty ? "图片保存在本机" : "Shift 连选 · 拖到左侧分组 · Delete 删除")
                        .lineLimit(1).foregroundStyle(.secondary)
                }
                Spacer()
                if !desk.undoBatches.isEmpty {
                    Button("撤销删除  ⌘Z") { desk.undoDelete() }
                } else if desk.collecting || desk.watched != nil {
                    Circle().fill(.green).frame(width: 8,height: 8)
                    Text("收集到\(desk.scope.target == nil ? "未分组" : desk.title)").lineLimit(1)
                }
            } else {
                Button { desk.order = [] } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).help("取消选择  Esc")
                if desk.scope == .trash {
                    Text("已选 \(desk.order.count) 张")
                    Spacer()
                    Button("永久删除…", role: .destructive) { desk.confirmingPurge = true }
                    Button("恢复到原分组") { desk.restore() }.buttonStyle(PrimaryButton())
                } else {
                    if desk.copied == desk.order {
                        Label("已复制 \(desk.order.count) 张", systemImage: "checkmark.circle.fill")
                            .fontWeight(.medium).foregroundStyle(active)
                    } else { Text("已选 \(desk.order.count) 张") }
                    Spacer(minLength: 4)
                    Menu {
                        Button("全选", action: desk.selectAll)
                        Button("复制图片  ⌘C", action: desk.copyImages)
                        Button("复制路径", action: desk.copyPaths)
                        Button("复制网页说明", action: desk.copyWeb)
                        Button("导出给 Agent", action: desk.package)
                        Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting(desk.chosen.map(desk.library.file)) }
                    } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize().help("更多操作")
                    Button { desk.remove() } label: { Label("删除", systemImage: "trash") }
                        .help("移到最近删除  ⌫")
                    Menu {
                        Button("用所选图片新建分组  ⌘G") { desk.creating = true }
                        Divider()
                        Button("未分组") { desk.move(to: nil) }
                        ForEach(desk.library.groups) { group in Button(group.name) { desk.move(to: group.id) } }
                    } label: { Label("分组", systemImage: "folder") }.fixedSize()
                    Button("复制并隐藏  ↩", action: desk.copyAndHide).buttonStyle(PrimaryButton())
                }
            }
        }.controlSize(.large).padding(.horizontal, 20).frame(height: 62)
    }
}

struct PrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white).padding(.horizontal, 15).frame(height: 33)
            .background(violet.opacity(configuration.isPressed ? 0.75 : 1), in: Capsule())
            .contentShape(Capsule())
    }
}
