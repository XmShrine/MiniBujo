import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#endif

func pageTurnAnimation(reduceMotion: Bool) -> Animation {
    reduceMotion ? .easeOut(duration: 0.16) : .spring(response: 0.30, dampingFraction: 0.88)
}

private struct PageSlideModifier: ViewModifier {
    let offsetX: CGFloat
    let opacity: Double
    func body(content: Content) -> some View {
        content.offset(x: offsetX).opacity(opacity)
    }
}

private extension AnyTransition {
    static func pageTurn(direction: Int, reduceMotion: Bool) -> AnyTransition {
        if reduceMotion || direction == 0 {
            return .opacity
        }
        let dist: CGFloat = 48
        let enterX: CGFloat = direction > 0 ? dist : -dist
        let exitX: CGFloat = direction > 0 ? -dist : dist
        return .asymmetric(
            insertion: .modifier(
                active: PageSlideModifier(offsetX: enterX, opacity: 0),
                identity: PageSlideModifier(offsetX: 0, opacity: 1)
            ),
            removal: .modifier(
                active: PageSlideModifier(offsetX: exitX, opacity: 0),
                identity: PageSlideModifier(offsetX: 0, opacity: 1)
            )
        )
    }
}

/// 版面宽度：wide = 两页摊开（iPad 横屏 / Mac），narrow = 手机竖屏
struct LayoutInfo {
    var wide = false
    var narrow = false
}

private struct LayoutKey: EnvironmentKey { static let defaultValue = LayoutInfo() }
extension EnvironmentValues {
    var layout: LayoutInfo {
        get { self[LayoutKey.self] }
        set { self[LayoutKey.self] = newValue }
    }
}

/// 让页面上的按钮能打开文件选择器 / 导出 / 显示设置 / iPhone 安装
@MainActor
@Observable
final class FileActions {
    enum Importing { case folder, json }
    var importing: Importing?
    var exporting = false
    var showingAppearance = false
    #if os(macOS)
    var showingIOSInstaller = false
    #endif
}

struct RootView: View {
    @Environment(BujoStore.self) private var store
    @Environment(FileSync.self) private var sync
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var files = FileActions()
    // 观察「显示」设置并拼成视图标识：任一项改动都会强制子视图重读字体 / 纸色 / 纸面，
    // 同时 sheet 挂在外层 RootView 上，不会因为内部刷新而关闭设置弹窗。
    @AppStorage(AppearanceKeys.paperForm) private var paperFormRaw = PaperForm.dots.rawValue
    @AppStorage(AppearanceKeys.font) private var fontRaw = DisplayFont.handwriting.rawValue
    @AppStorage(AppearanceKeys.textSize) private var textSizeRaw = DisplayTextSize.standard.rawValue
    @AppStorage(AppearanceKeys.palette) private var paletteRaw = PaperPalette.classic.rawValue

    private var appearanceID: String {
        "\(paperFormRaw)-\(fontRaw)-\(textSizeRaw)-\(paletteRaw)"
    }

    var body: some View {
        GeometryReader { g in
            let layout = LayoutInfo(wide: g.size.width >= 900, narrow: g.size.width < 520)
            VStack(spacing: 0) {
                TopBar()
                Divider().overlay(C.line)
                if layout.wide { wideBody } else { narrowBody }
            }
            .id(appearanceID)
            .environment(\.layout, layout)
            .onAppear { store.isWide = layout.wide }
            .onChange(of: layout.wide) { _, w in store.isWide = w }
            .onChange(of: appearanceID) { _, _ in WidgetBridge.sync(from: store) }
        }
        .background(C.desk.ignoresSafeArea())
        // 用户把系统字体开到最大（无障碍级）时，菜单、日期选择器等系统控件会跟着放大，
        // 把日历和表格撑到断行、错位。手帐是固定版面的纸面应用，这里把系统缩放限制在
        // accessibility1 以内；想让字更大 / 更小，用「显示」设置里 App 自己的字号。
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .environment(files)
        .overlay(alignment: .bottom) {
            toast.animation(.easeOut(duration: 0.2), value: store.toast)
        }
        .sheet(isPresented: Binding(get: { files.showingAppearance }, set: { files.showingAppearance = $0 })) {
            NavigationStack { AppearanceSettingsView() }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        #if os(macOS)
        .sheet(isPresented: Binding(get: { files.showingIOSInstaller }, set: { files.showingIOSInstaller = $0 })) {
            NavigationStack { IOSInstallerView() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openIOSInstaller)) { _ in
            files.showingIOSInstaller = true
        }
        #endif
        .alert(store.confirm?.title ?? "", isPresented: Binding(
            get: { store.confirm != nil }, set: { if !$0 { store.confirm = nil } }
        ), presenting: store.confirm) { c in
            Button(c.button, role: .destructive) { c.action() }
            Button("取消", role: .cancel) {}
        } message: { c in
            Text(c.message)
        }
        .fileImporter(isPresented: Binding(get: { files.importing != nil }, set: { if !$0 { files.importing = nil } }),
                      allowedContentTypes: files.importing == .folder ? [.folder] : [.json]) { result in
            handleImport(result)
        }
        .fileExporter(isPresented: Binding(get: { files.exporting }, set: { files.exporting = $0 }),
                      document: JSONFile(data: store.doc.serialized()), contentType: .json,
                      defaultFilename: "my-bujo-\(Dates.today()).json") { result in
            if case .success = result { store.showToast("已导出 .json 文件") }
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        guard case let .success(url) = result else { return }
        if files.importing == .folder || url.hasDirectoryPath {
            sync.link(folder: url)
            return
        }
        guard let d = sync.importDoc(from: url) else { store.showToast("这不是 mini bujo 的数据文件"); return }
        store.confirm = ConfirmRequest(title: "导入 \(url.lastPathComponent)？",
                                       message: "会替换掉现在的全部内容\(sync.isLinked ? "，并同步到 iCloud 文件" : "")。",
                                       button: "替换") {
            store.clearMigrationUndo()
            store.mutate { $0 = d }
            store.showToast("已导入 \(url.lastPathComponent)")
        }
    }

    // MARK: layouts

    private var wideBody: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) {
                    Banner()
                    NavBar().padding(.top, 16)
                    Spread()
                }
                TabStickers(vertical: true).padding(.top, 70 + 16 + 48)
            }
            .frame(maxWidth: 1240)
            .padding(.horizontal, 20)
            .padding(.bottom, 60)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private enum ScrollAnchor { case top }

    private var narrowBody: some View {
        // 标签与滚动容器常驻。切换时只替换书页，不让两份滚动内容交叉淡出。
        VStack(spacing: 0) {
            TabStickers(vertical: false)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        Banner()
                            .padding(.horizontal, 16)
                        NavBar()
                            .padding(.horizontal, 16)
                        Spread()
                            .padding(.horizontal, 20)
                            .keyframeAnimator(initialValue: CGFloat.zero, trigger: store.view) { page, distance in
                                page.offset(y: distance).opacity(1 - Double(distance) / 40)
                            } keyframes: { _ in
                                MoveKeyframe(reduceMotion ? CGFloat.zero : 8)
                                CubicKeyframe(0, duration: 0.22)
                            }
                    }
                    .padding(.bottom, 48)
                    .id(ScrollAnchor.top)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: store.view) {
                    withTransaction(Transaction(animation: nil)) {
                        proxy.scrollTo(ScrollAnchor.top, anchor: .top)
                    }
                }
                .transaction(value: store.view) { $0.animation = nil }
            }
        }
    }

    @ViewBuilder private var toast: some View {
        if let t = store.toast {
            HStack(spacing: 12) {
                Text(t)
                if let undo = store.undoMigration {
                    Button(action: undo) {
                        Text("撤销")
                            .font(.ui(14, .bold))
                            .fixedSize()
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("撤销迁移")
                }
            }
                .font(.ui(13.5))
                .foregroundStyle(C.paper)
                .padding(.horizontal, 16).padding(.vertical, store.undoMigration == nil ? 8 : 2)
                .background(Capsule().fill(C.ink))
                .padding(.bottom, 24)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .animation(.easeOut(duration: 0.2), value: store.toast)
        }
    }
}

struct JSONFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

// MARK: - top bar

struct TopBar: View {
    @Environment(BujoStore.self) private var store
    @Environment(FileSync.self) private var sync
    @Environment(FileActions.self) private var files
    @Environment(\.layout) private var layout

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2.5).fill(C.cover)
                    .overlay(alignment: .trailing) { Rectangle().fill(Color(hex: 0x555555)).frame(width: 3) }
                    .frame(width: 14, height: 18)
                if !layout.narrow { Text("mini bujo").font(.ui(15, .bold)).foregroundStyle(C.ink) }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 3) {
                HStack(spacing: 6) {
                    if !sync.isLinked {
                        Button("关联 iCloud") { files.importing = .folder }
                            .buttonStyle(.pill(.primary, small: layout.narrow))
                    }
                    Button("显示") { files.showingAppearance = true }
                        .buttonStyle(.pill(.normal, small: layout.narrow))
                        .help("编辑显示：笔记本形态、字体和字体大小、背景颜色")
                    Menu {
                        Button(sync.isLinked ? "更换 iCloud 文件夹…" : "关联 iCloud 文件夹…") { files.importing = .folder }
                        Button("导入 .json…") { files.importing = .json }
                        Button("导出 .json…") { files.exporting = true }
                        #if os(macOS)
                        Divider()
                        Button("安装 / 更新到 iPhone…") { files.showingIOSInstaller = true }
                        #endif
                        if sync.isLinked {
                            Divider()
                            Button("取消关联（只存本机）", role: .destructive) { sync.unlink() }
                        }
                    } label: {
                        Text("文件").font(.ui(layout.narrow ? 12.5 : 13.5)).foregroundStyle(C.ink)
                            .lineLimit(1).minimumScaleFactor(0.75).allowsTightening(true)
                            .padding(.horizontal, layout.narrow ? 9 : 12)
                            .padding(.vertical, layout.narrow ? 4 : 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(C.paper))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(C.line))
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                }
                let st = sync.statusText
                HStack(spacing: 4) {
                    if sync.isLinked && !sync.needsRelink {
                        Image(systemName: "icloud")
                    }
                    Text(st.text)
                }
                .font(.ui(layout.narrow ? 11.5 : 12.5))
                .foregroundStyle(st.warn ? C.red : C.ink2)
                .lineLimit(1).truncationMode(.middle)
            }
        }
        .padding(.horizontal, layout.narrow ? 16 : 20)
        .padding(.vertical, 8)
        .background(C.desk)
    }
}

struct Banner: View {
    @Environment(BujoStore.self) private var store
    @Environment(FileSync.self) private var sync

    var body: some View {
        if !sync.isLinked && !store.hideBanner {
            HStack(alignment: .top, spacing: 12) {
                Text("内容会实时暂存在这台设备上。点 **「关联 iCloud」** 选一个 iCloud 云盘里的文件夹（比如新建一个「Mini Bujo」），手帐会存成里面的 **my-bujo.json**，之后的修改自动写进去。iPhone、iPad、Mac 选同一个文件夹就能同步；网页版也能「打开」这个文件。")
                    .font(.ui(13.5)).foregroundStyle(C.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                XButton(help: "不再提示") { store.hideBanner = true }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 8).fill(C.paper))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(C.ink3, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            .padding(.top, 14)
        }
    }
}

struct NavBar: View {
    @Environment(BujoStore.self) private var store
    @Environment(\.layout) private var layout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let title = store.navTitle {
            HStack(spacing: 8) {
                arrow("‹", -1)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title.main).font(.hand(layout.wide ? 26 : 23)).foregroundStyle(C.ink)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    if let sub = title.sub {
                        Text(sub).font(.ui(layout.wide ? 16 : 14.5, .medium)).foregroundStyle(C.ink2)
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }
                }
                .frame(maxWidth: .infinity)
                arrow("›", 1)
                Button("今天") {
                    withAnimation(pageTurnAnimation(reduceMotion: reduceMotion)) { store.nav(0) }
                }.buttonStyle(.pill)
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 10)
            .frame(minHeight: 48)
        } else {
            Color.clear.frame(height: 12)
        }
    }

    private func arrow(_ s: String, _ dir: Int) -> some View {
        Button {
            withAnimation(pageTurnAnimation(reduceMotion: reduceMotion)) { store.nav(dir) }
        } label: {
            Text(s).font(.ui(18)).foregroundStyle(C.ink)
                .frame(width: 34, height: 34)
                .background(Circle().fill(C.paper))
                .overlay(Circle().stroke(C.line))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(dir < 0 ? "上一页" : "下一页")
    }
}

/// 书页边上的彩色贴纸标签
struct TabStickers: View {
    @Environment(BujoStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let vertical: Bool

    var body: some View {
        Group {
            if vertical {
                VStack(alignment: .leading, spacing: 8) { ForEach(Tab.allCases) { sticker($0) } }
            } else {
                HStack(spacing: 6) { ForEach(Tab.allCases) { sticker($0) } }
                    .padding(.vertical, 2)
                    .frame(maxWidth: .infinity)
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.82), value: store.view)
    }

    private func sticker(_ t: Tab) -> some View {
        let on = store.view == t, c = C.tab(t)
        return Button {
            if vertical {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { store.go(t) }
            } else {
                store.go(t)
            }
        } label: {
            HStack(spacing: 6) {
                Text(t.cn).font(.ui(14, .bold)).foregroundStyle(on ? .white : C.ink)
                    .lineLimit(1).minimumScaleFactor(0.7).allowsTightening(true)
                if vertical {
                    Text(t.en).font(.hand(17)).foregroundStyle(on ? .white : C.ink3)
                        .lineLimit(1).minimumScaleFactor(0.6).allowsTightening(true)
                }
            }
            .frame(maxWidth: vertical ? nil : .infinity)
            .padding(.leading, vertical ? 10 : 4).padding(.trailing, vertical ? 12 : 4)
            .padding(.vertical, vertical ? 8 : 6)
            .background(on ? c : C.paper)
            .overlay(alignment: vertical ? .leading : .top) {
                Rectangle().fill(c).frame(width: vertical ? 5 : nil, height: vertical ? nil : 4)
            }
            .clipShape(vertical
                       ? AnyShape(UnevenRoundedRectangle(bottomTrailingRadius: 9, topTrailingRadius: 9))
                       : AnyShape(RoundedRectangle(cornerRadius: 8)))
            .shadow(color: .black.opacity(0.18), radius: 3, x: 2, y: 2)
            .offset(x: vertical && on ? 5 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, vertical ? 2 : 0)
    }
}

// MARK: - spread

extension EnvironmentValues {
    @Entry var isPageSwiping = false
}

struct Spread: View {
    @Environment(BujoStore.self) private var store
    @Environment(\.layout) private var layout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragX: CGFloat = 0
    @GestureState private var dragLocked: Bool?

    var body: some View {
        let key = "\(store.view.rawValue)-\(store.view == .cols ? (store.currentCol?.id ?? "") : store.date)"
        ZStack {
            pages(key: key)
                .environment(\.isPageSwiping, dragLocked == true)
                .id(key)
                .transition(.pageTurn(direction: store.navDirection, reduceMotion: reduceMotion))
                .offset(x: dragX)
        }
        .background(DotPaper())
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .padding(layout.wide ? 6 : 4)
        .background(RoundedRectangle(cornerRadius: 12).fill(C.cover))
        .shadow(color: .black.opacity(0.3), radius: 18, y: 12)
        .simultaneousGesture(swipeGesture)
        .onChange(of: dragLocked) { _, locked in
            if locked == nil && dragX != 0 { dragX = 0 }
        }
    }

    @ViewBuilder private func pages(key: String) -> some View {
        if layout.wide {
            HStack(alignment: .top, spacing: 0) {
                page(left: true).id("L" + key)
                page(left: false).id("R" + key)
            }
            .fixedSize(horizontal: false, vertical: true)
            // Both sheets extend to the taller page, even when one has little content.
            .background(DotPaper())
            .overlay {
                Rectangle().fill(C.line).frame(width: 1)
                    .allowsHitTesting(false)
            }
        } else {
            VStack(spacing: 0) {
                page(left: true).id("L" + key)
                if !(store.view == .day) {
                    DashedLine().frame(height: 1)
                    page(left: false).id("R" + key)
                }
            }
        }
    }

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 20, coordinateSpace: .local)
            .updating($dragLocked) { v, locked, _ in
                let tx = v.translation.width, ty = v.translation.height
                if locked == nil && (abs(tx) > 16 || abs(ty) > 16) {
                    locked = abs(tx) > abs(ty) * 1.5
                }
            }
            .onChanged { v in
                guard dragLocked == true else { return }
                let tx = v.translation.width
                let dir = tx < 0 ? 1 : -1
                if store.canNav(dir: dir) {
                    dragX = max(-72, min(72, tx * 0.35))
                } else {
                    dragX = max(-20, min(20, tx * 0.12))
                }
            }
            .onEnded { v in
                guard dragLocked == true else { return }
                let tx = v.translation.width
                let dir = tx < 0 ? 1 : -1
                let triggered = abs(tx) > 55 || abs(v.predictedEndTranslation.width) > 140
                if triggered && store.canNav(dir: dir) {
                    #if os(iOS)
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    #endif
                    dragX = 0
                    withAnimation(pageTurnAnimation(reduceMotion: reduceMotion)) {
                        store.nav(dir)
                    }
                } else {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        dragX = 0
                    }
                }
            }
    }

    private func page(left: Bool) -> some View {
        pageContent(left: left)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.horizontal, layout.wide ? 30 : 16)
            .padding(.top, layout.wide ? 26 : 20)
            .padding(.bottom, layout.wide ? 34 : 28)
            .frame(minHeight: layout.wide ? 700 : 0, alignment: .top)
            .background(DotPaper())
    }

    @ViewBuilder private func pageContent(left: Bool) -> some View {
        switch store.view {
        case .month: if left { MonthLeft() } else { MonthRight() }
        case .week: if left { WeekLeft() } else { WeekRight() }
        case .day: DayPage(s: left ? store.date : Dates.addDays(store.date, 1))
        case .habits: if left { HabitsLeft() } else { HabitsRight() }
        case .cols: if left { ColsLeft() } else { ColsRight() }
        case .pixels: if left { PixelsLeft() } else { PixelsRight() }
        case .index: if left { IndexLeft() } else { IndexRight() }
        }
    }
}
