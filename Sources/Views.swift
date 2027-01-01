import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - 主题

enum Theme {
    /// 是否深色外观（NSColor 提供的动态色在绘制时解析）
    private static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    /// 主题红：浅色用枣红，深色换成亮珊瑚红，否则深底上几乎看不见
    static let accentNS = NSColor(name: nil) { appearance in
        isDark(appearance)
            ? NSColor(srgbRed: 0.98, green: 0.55, blue: 0.57, alpha: 1)
            : NSColor(srgbRed: 0.60, green: 0.14, blue: 0.17, alpha: 1)
    }
    static let accent = Color(nsColor: accentNS)
    static let accentSoft = Color(nsColor: NSColor(name: nil) { appearance in
        isDark(appearance)
            ? NSColor(srgbRed: 0.95, green: 0.45, blue: 0.47, alpha: 0.22)
            : NSColor(srgbRed: 0.60, green: 0.14, blue: 0.17, alpha: 0.10)
    })

    /// 卡片底：浅色用文本底色；深色提亮成比窗口更浅的浮层，避免成片死黑压在玻璃底上
    static let cardFillNS = NSColor(name: nil) { appearance in
        isDark(appearance)
            ? NSColor(white: 1, alpha: 0.13)
            : NSColor.textBackgroundColor.withAlphaComponent(0.94)
    }
    static let cardFill = Color(nsColor: cardFillNS)
    /// 卡片描边：浅色一圈淡红，深色改成淡淡的高光边
    static let cardStroke = Color(nsColor: NSColor(name: nil) { appearance in
        isDark(appearance)
            ? NSColor(white: 1, alpha: 0.12)
            : NSColor(srgbRed: 0.60, green: 0.14, blue: 0.17, alpha: 0.16)
    })
    /// 卡片投影：深色下要靠阴影把浮层垫起来
    static let cardShadow = Color(nsColor: NSColor(name: nil) { appearance in
        isDark(appearance) ? NSColor(white: 0, alpha: 0.34) : NSColor(white: 0, alpha: 0.05)
    })
    /// 小色块底（脚注框等）：深色用白色微提亮
    static let tintFill = Color(nsColor: NSColor(name: nil) { appearance in
        isDark(appearance) ? NSColor(white: 1, alpha: 0.07) : NSColor(white: 0, alpha: 0.035)
    })

    static let siteURL = URL(string: "https://4kqhmdv8xdwku.doubaoapps.com/app/app_17gjh1j9yke")!
    static let appVersion = "1.77.32"
}

// MARK: - 根视图

struct RootView: View {
    @EnvironmentObject private var store: NewsStore

    @State private var selectedCategory: String? = UserDefaults.standard.string(forKey: "selectedCategory")
        ?? CategoryInfo.all.first?.key
    @State private var selectedItemID: String?
    /// 上一个非「最新消息」的体育栏目 key：宿主常驻时沿用它，新闻↔体育互切不丢面板缓存
    @State private var lastSportKey: String = "foot"
    /// 栏目切换的「新页提亮」：换页一步到位，新内容从 0.72 亮度淡回 1，
    /// 不做先淡出再淡入（中间会透出窗口底色，看着像闪一下）。与四季定稿口径一致。
    @State private var contentFade: Double = 1
    /// 乒乓标题行分组胶囊的选中下标（与 PpPanel 通过通知共享）
    @State private var ppChipIndex: Int = SportPpFilter.index
    /// 「最新消息」标题行分类胶囊下标（与 SportNewsPage 通过 @AppStorage 共享）
    @AppStorage(SportNewsFilter.storageKey) private var newsChipIndex: Int = 0
    @State private var showSyncSheet = false
    @State private var showRSSSheet = false
    @State private var showImporter = false

    /// 选中项：新闻栏目是栏目 key，RSS 订阅源是 "rss:<feedId>"
    private var selectedFeed: RSSFeed? {
        guard let sel = selectedCategory, sel.hasPrefix("rss:") else { return nil }
        let id = String(sel.dropFirst(4))
        return RSSStore.shared.feeds.first { $0.id == id }
    }

    /// 体育栏目："sport:<key>"
    private var selectedSport: String? {
        guard let sel = selectedCategory, sel.hasPrefix("sport:") else { return nil }
        return String(sel.dropFirst(6))
    }

    /// 体育宿主当前是否可见（非「最新消息」的体育栏目）
    private var showSportHost: Bool { selectedSport != nil && selectedSport != "news" }
    /// 宿主常驻用的 key：可见体育栏目用当前 key，否则沿用上一个体育栏目，保住已建好的面板缓存
    private var hostSportKey: String { showSportHost ? (selectedSport ?? lastSportKey) : lastSportKey }

    private var trimmedSearch: String {
        store.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool { !trimmedSearch.isEmpty }

    private var listTitle: String {
        if isSearching {
            return "搜索“\(trimmedSearch)”"
        }
        if let feed = selectedFeed { return feed.title }
        if let sport = selectedSport {
            return SportNav.items.first(where: { $0.key == sport })?.title ?? "体育"
        }
        return CategoryInfo.title(for: selectedCategory ?? "")
    }

    private var visibleItems: [NewsItem] {
        if isSearching { return store.searchAll(store.searchText) }
        if let feed = selectedFeed {
            return store.items(sourceName: feed.title, search: store.searchText)
        }
        return store.items(in: selectedCategory, search: store.searchText)
    }

    private var selectedItem: NewsItem? {
        guard let id = selectedItemID else { return nil }
        return store.itemsByID[id]
    }

    private var sidebar: some View {
        SidebarView(selection: $selectedCategory)
            .navigationSplitViewColumnWidth(246)
    }

    /// 栏目主界面左上角的栏目名大标题：与下方内容列左缘对齐。
    /// 新闻 / RSS / 体育所有栏目统一为 840pt 居中内容列，窄屏时外层保留 26pt 边距。
    private var pageHeader: some View {
        Text(listTitle)
            .font(.system(size: 28, weight: .bold))
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: 840, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 26)
            .padding(.top, 8)
            .padding(.bottom, 2)
            // 体育栏目的顶部分组胶囊与左上角大标题同一行：水平仍居中在 840 内容列。
            // 用 overlay 而不是 HStack/ZStack 占高，标题行高度不变，
            // 下方内容（新闻卡片 / 「即将开始」分区头）才能和其它面板保持同一顶部高度。
            .overlay(alignment: .center) {
                if selectedSport == "pp" {
                    GlassTabsBar(titles: SportPpFilter.groups.map(\.name),
                                 selected: ppChipIndex) { i in
                        ppChipIndex = i
                        SportPpFilter.index = i
                    }
                    .frame(maxWidth: 840)
                    .offset(y: 3)
                } else if selectedSport == "news" {
                    GlassTabsBar(titles: SportNewsPage.cats,
                                 selected: newsChipIndex) { i in
                        newsChipIndex = i
                    }
                    .frame(maxWidth: 840)
                    .offset(y: 3)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .sportPpGroupChanged)) { note in
                if let i = note.object as? Int { ppChipIndex = i }
            }
    }

    /// 新闻与体育共用同一个 NavigationSplitView：只切右栏内容，侧栏实例不换。
    /// （旧写法按 news/sport 建两套分栏视图，切栏目时侧栏被整棵重建，滚动位置跟着跳回顶部。）
    private var mainSplit: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                pageHeader
                ZStack(alignment: .topLeading) {
                    // 体育宿主常驻：新闻↔体育互切不再重建宿主、丢面板缓存。
                    // 不可见时仅透明 + 禁命中，实例与已预热的面板缓存都保留，切回即秒开。
                    SportPanelRepresentable(key: hostSportKey)
                        .opacity(showSportHost ? 1 : 0)
                        .allowsHitTesting(showSportHost)
                    if selectedSport == "news" {
                        SportNewsPage()
                    } else if selectedSport == nil {
                        NewsStreamView(items: visibleItems, title: listTitle, showCategory: isSearching)
                    }
                }
            }
            .opacity(contentFade)
            // 大标题再往上一点：把详情区整体向标题栏安全区内收 20pt（标题栏透明、详情左上角无控件，不会遮挡）
            .padding(.top, -20)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .navigationSplitViewColumnWidth(min: 380, ideal: 860, max: 2000)
        }
        .navigationSplitViewStyle(.balanced)
    }

    var body: some View {
        mainSplit
        .background(GlassBackground().ignoresSafeArea())
        .tint(Theme.accent)
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.json, .data],
                      allowsMultipleSelection: false) { result in
            if case let .success(urls) = result, let first = urls.first {
                store.importFile(first)
            }
        }
        .sheet(isPresented: $showSyncSheet) {
            SyncSheet()
                .environmentObject(store)
        }
        .onReceive(NotificationCenter.default.publisher(for: .showSyncSettings)) { _ in
            showSyncSheet = true
        }
        .sheet(isPresented: $showRSSSheet) {
            RSSSheet()
                .environmentObject(store)
        }
        .task {
            await RSSStore.shared.refreshIfStale()
        }
        .onChange(of: store.items) { _, _ in
            if selectedItemID == nil { selectedItemID = visibleItems.first?.id }
        }
        .onAppear {
            if selectedItemID == nil { selectedItemID = visibleItems.first?.id }
            // 首次启用体育未读角标：把内置历史体育消息垫成已读，避免一上来上百条
            store.seedSportReadBaselineIfNeeded(DataStore.shared.news)
        }
        .onChange(of: selectedCategory) { _, newValue in
            selectedItemID = visibleItems.first?.id
            if let newValue { UserDefaults.standard.set(newValue, forKey: "selectedCategory") }
            // 记住上一个非「最新消息」的体育栏目，供宿主常驻沿用（保住面板缓存）
            if let newValue, newValue.hasPrefix("sport:") {
                let k = String(newValue.dropFirst(6))
                if k != "news" { lastSportKey = k }
            }
            // 一步换页 + 新页提亮：内容立即换新，亮度从 0.72 淡回 1（不要低于 0.6，否则等于淡入会露底）。
            // SHIJING_SLOW_ANIM=<秒> 可放慢动画（如 2.5），便于逐帧抓图自检。
            contentFade = 0.72
            let duration = ProcessInfo.processInfo.environment["SHIJING_SLOW_ANIM"]
                .flatMap(Double.init) ?? 0.16
            withAnimation(.easeOut(duration: duration)) { contentFade = 1 }
        }
        .onChange(of: store.searchText) { _, _ in
            selectedItemID = visibleItems.first?.id
        }
        .onChange(of: selectedItemID) { _, _ in
            if let item = selectedItem { store.markRead(item.stableKey) }
        }
    }
}

// MARK: - 侧边栏

struct SidebarView: View {
    @EnvironmentObject private var store: NewsStore
    @Environment(\.controlActiveState) private var controlActiveState
    @Binding var selection: String?
    @FocusState private var searchFocused: Bool

    @ObservedObject private var rss = RSSStore.shared
    @ObservedObject private var appearance = WindowStyle.shared
    @State private var showRSSSheet = false

    private var counts: [String: Int] { store.unreadCounts }

    /// 体育远端数据刷新后跳一下，驱动「最新消息」未读数按新数据重算
    @State private var sportDataTick = 0
    private var sportNewsUnread: Int {
        _ = sportDataTick
        return store.sportUnreadCount(DataStore.shared.news)
    }

    var body: some View {
        ZStack {
            // 与应用搭一致：自己接管侧栏底色——behindWindow 毛玻璃 + 一层可调不透明度的窗口底色。
            // 0% 时只剩玻璃，桌面直接透进来；100% 色板盖满、侧栏最实。
            SidebarGlass()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            Color(nsColor: .windowBackgroundColor)
                .opacity(appearance.sidebarOpacity)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            VStack(spacing: 0) {
                BrandHeader()
                searchField
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                sidebarList
            }
        }
        .sheet(isPresented: $showRSSSheet) {
            RSSSheet()
                .environmentObject(store)
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusSidebarSearch)) { _ in
            searchFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .sportDataUpdated)) { _ in
            sportDataTick &+= 1
        }
        .onAppear {
            // 启动时把键盘焦点直接给搜索框，版本号等纯展示控件不再被系统画焦点框
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                searchFocused = true
            }
        }
    }

    private var sidebarList: some View {
        List(selection: $selection) {
            Section {
                ForEach(CategoryInfo.all) { c in
                    SidebarRow(symbol: c.symbol, title: c.title,
                               count: counts[c.key] ?? 0,
                               isHighlighted: selection == c.key,
                               isWindowKey: controlActiveState == .key)
                        .tag(c.key)
                        .contextMenu {
                            Button("全部标为已读") { store.markAllRead(category: c.key) }
                        }
                }
            } header: {
                Text("新闻").font(.subheadline).fontWeight(.semibold).foregroundStyle(.secondary)
            }

            Section {
                ForEach(SportNav.items, id: \.key) { item in
                    let row = SidebarRow(symbol: item.symbol, title: item.title,
                               count: item.key == "news" ? sportNewsUnread : 0,
                               isHighlighted: selection == "sport:\(item.key)",
                               isWindowKey: controlActiveState == .key)
                        .tag("sport:\(item.key)")
                    if item.key == "news" {
                        row.contextMenu {
                            Button("全部标为已读") {
                                store.markAllSportRead(DataStore.shared.news)
                            }
                        }
                    } else {
                        row
                    }
                }
            } header: {
                Text("体育").font(.subheadline).fontWeight(.semibold).foregroundStyle(.secondary)
            }

            Section {
                if rss.feeds.isEmpty {
                    Text("还没有订阅源")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 31)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button("添加订阅源…") { showRSSSheet = true }
                        }
                } else {
                    ForEach(rss.feeds) { feed in
                        SidebarRow(symbol: "dot.radiowaves.left.and.right",
                                   title: feed.title.isEmpty ? feed.url : feed.title,
                                   count: store.unreadCount(sourceName: feed.title),
                                   isHighlighted: selection == "rss:\(feed.id)",
                                   isWindowKey: controlActiveState == .key)
                            .tag("rss:\(feed.id)")
                            .contextMenu {
                                Button("全部标为已读") { store.markAllRead(source: feed.title) }
                                Divider()
                                Button("在浏览器打开") {
                                    if let url = URL(string: feed.url) { NSWorkspace.shared.open(url) }
                                }
                            }
                    }
                }
            } header: {
                HStack(spacing: 0) {
                    Text("RSS").font(.subheadline).fontWeight(.semibold).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .contextMenu {
                    Button("添加订阅源…") { showRSSSheet = true }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 2, for: .scrollContent)
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("搜索正文与标题", text: $store.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($searchFocused)
            if !store.searchText.isEmpty {
                Button {
                    store.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .focusable(false)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .modifier(GlassCapsule())
    }
}

// MARK: - 原生玻璃卡片与玻璃小胶囊

/// 卡片底：macOS 26 直接用系统液态玻璃，旧系统退回原来的材料卡片
struct GlassCard: ViewModifier {
    var corner: CGFloat = 14
    @Environment(\.colorScheme) private var scheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), scheme == .light {
            // 浅色用系统液态玻璃
            content.glassEffect(.regular, in: .rect(cornerRadius: corner))
        } else if #available(macOS 26.0, *) {
            // 深色不用背后玻璃（会采到亮桌面把卡片洗成浅灰），改用系统 in-window 材料；
            // 再补一条极淡的描边，卡片和窗口底色才分得开
            content
                .background(.thickMaterial, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.8)
                )
        } else {
            content
                .background(RoundedRectangle(cornerRadius: corner, style: .continuous).fill(Theme.cardFill))
                .overlay(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .stroke(Theme.cardStroke, lineWidth: 0.8)
                )
                .shadow(color: Theme.cardShadow, radius: 9, y: 3)
        }
    }
}

/// 小胶囊按钮（展开全文 / 查看来源 这类）：原生液态玻璃，可点区域跟着玻璃走
struct GlassChip: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), scheme == .light {
            content
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(Capsule().fill(Theme.tintFill))
        }
    }
}

// MARK: - 玻璃胶囊底

struct GlassCapsule: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: .capsule)
                .overlay(
                    Capsule().strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.07),
                        lineWidth: 0.8
                    )
                )
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.quaternary, lineWidth: 0.8))
        }
    }
}

extension Notification.Name {
    static let focusSidebarSearch = Notification.Name("focusSidebarSearch")
    static let showSyncSettings = Notification.Name("showSyncSettings")
    /// 体育数据被远端刷新后广播，体育面板据此重建
    static let sportDataUpdated = Notification.Name("shijing.sportDataUpdated")
}

struct SidebarRow: View {
    let symbol: String
    let title: String
    var count: Int = 0
    var isHighlighted: Bool = false
    var isWindowKey: Bool = true

    private var iconColor: AnyShapeStyle {
        if isHighlighted {
            return isWindowKey ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.accentColor)
        }
        return AnyShapeStyle(Color.accentColor)
    }

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundStyle(iconColor)
                .frame(width: 22)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 6)
            if count > 0 {
                Text("\(count)")
                    .font(.system(size: 12.5))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.secondary.opacity(0.16)))
            }
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }
}

struct BrandHeader: View {
    @ObservedObject private var cloud = CloudSync.shared

    /// 品牌区右侧的 iCloud 状态图标：正常用实心云，关闭/异常用斜线云
    private var cloudSymbol: String {
        guard cloud.enabled, cloud.folderURL != nil else { return "icloud.slash" }
        return cloud.healthy ? "icloud" : "icloud.slash"
    }

    var body: some View {
        HStack(spacing: 11) {
            // 点左上角 App 图标直接打开设置面板（与菜单「同步设置…」同一入口）
            Button {
                NotificationCenter.default.post(name: .showSyncSettings, object: nil)
            } label: {
                BrandIcon(size: 40)
                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)
            .focusable(false)
            .help("打开设置")
            .accessibilityLabel("打开设置")
            VStack(alignment: .leading, spacing: 2) {
                Text("市井")
                    .font(.system(size: 19.5, weight: .semibold))
                // 版本号仍在「市井」下面；本身不接收焦点，启动时的焦点交给搜索框
                VersionLabel()
            }
            .frame(minHeight: 40)
            Spacer(minLength: 0)
            Button {
                cloud.syncNow()
            } label: {
                Image(systemName: cloudSymbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .disabled(!cloud.enabled || cloud.folderURL == nil)
            .help(cloud.statusLine)
            .accessibilityLabel(cloud.statusLine)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.top, -5)
        .padding(.bottom, 8)
    }
}

/// 搜索框右端的版本号：点一下检查更新。用 focusable(false) 去掉启动时的蓝色焦点框。
struct VersionLabel: View {
    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? Theme.appVersion
        if let build = info?["CFBundleVersion"] as? String, !build.isEmpty {
            return "\(short) (\(build))"
        }
        return short
    }

    var body: some View {
        Button {
            UpdateChecker.check()
        } label: {
            Text(versionText)
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help("点击检查更新")
        .accessibilityLabel("当前版本 \(versionText)，点击检查更新")
    }
}

// MARK: - 列表

struct NewsListView: View {
    @EnvironmentObject private var store: NewsStore
    let items: [NewsItem]
    @Binding var selection: String?
    let categoryTitle: String
    let showCategory: Bool

    private var groups: [(String, [NewsItem])] {
        let grouped = Dictionary(grouping: items) { item -> String in
            guard let d = item.date else { return "更早" }
            return DateParsing.dayHeader.string(from: d)
        }
        // 分组按「本组最新一条的时间」从新到旧，单条无日期时落到最后的「更早」。
        // 每组 max 日期只算一次再排序（旧写法在比较器里反复 compactMap.max，O(n log n) 次日期扫描）
        return grouped
            .map { (key: $0.key, items: $0.value, maxDate: $0.value.compactMap(\.date).max() ?? .distantPast) }
            .sorted { $0.maxDate > $1.maxDate }
            .map { ($0.key, $0.items) }
    }

    @State private var hoveredID: NewsItem.ID?

    private func rowFill(_ id: NewsItem.ID) -> Color {
        if selection == id { return Color(nsColor: .selectedContentBackgroundColor) }
        if hoveredID == id { return Color(nsColor: .labelColor).opacity(0.06) }
        return .clear
    }

    var body: some View {
        List {
            ForEach(groups, id: \.0) { group in
                // 日期头当普通行来排：不用 Section header，系统就不会在它下面画分隔线，
                // 也不会在置顶时额外叠一条（首组曾出现两条细线）
                Text(group.0)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
                    .padding(.top, 10)
                    .padding(.bottom, 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6))
                    .listRowBackground(Color.clear)

                ForEach(group.1) { item in
                    NewsRow(item: item, showCategory: showCategory, isSelected: selection == item.id)
                        .id(item.id)
                        .contentShape(Rectangle())
                        .onTapGesture { selection = item.id }
                        // 悬停给一层极淡的主色底，与体育栏目的行悬停一致
                        .onHover { inside in
                            if inside { hoveredID = item.id }
                            else if hoveredID == item.id { hoveredID = nil }
                        }
                        .listRowSeparator(.hidden)
                        .listRowBackground(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(rowFill(item.id))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                        )
                        .contextMenu {
                            if store.isRead(item.stableKey) {
                                Button("标为未读") { store.markUnread(item.stableKey) }
                            } else {
                                Button("标为已读") { store.markRead(item.stableKey) }
                            }
                        }
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        // 标题栏已清空，列表顶到窗口顶部，不再留一大片空白
        .ignoresSafeArea(.container, edges: .top)
        .contentMargins(.top, 10, for: .scrollContent)
        .overlay {
            if items.isEmpty {
                ContentUnavailableView {
                    Label("暂无内容", systemImage: "newspaper")
                } description: {
                    Text(store.items.isEmpty
                         ? "在侧边栏「RSS」标题上右键，选「添加订阅源…」。"
                         : "这个栏目暂时没有匹配的条目。")
                }
            }
        }
    }
}

struct NewsRow: View {
    let item: NewsItem
    let showCategory: Bool
    // 选中态用系统选中蓝（与 Finder / 列表原生选中同色），选中时文字转白，保证对比度
    var isSelected: Bool = false

    private var titleStyle: AnyShapeStyle {
        AnyShapeStyle(isSelected ? Color.white : Color.primary)
    }

    private var summaryStyle: AnyShapeStyle {
        AnyShapeStyle(isSelected ? Color.white.opacity(0.88) : Color.secondary)
    }

    private var metaStyle: AnyShapeStyle {
        AnyShapeStyle(isSelected ? Color.white.opacity(0.78) : Color.secondary.opacity(0.75))
    }

    private var dotStyle: AnyShapeStyle {
        AnyShapeStyle(isSelected ? Color.white.opacity(0.6) : Color.secondary.opacity(0.4))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(titleStyle)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            if !item.summary.isEmpty {
                Text(item.summary)
                    .font(.system(size: 13))
                    .foregroundStyle(summaryStyle)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }

            HStack(spacing: 5) {
                if showCategory {
                    Text(item.categoryTitle)
                    Text("·").foregroundStyle(dotStyle)
                }
                if !item.sourceName.isEmpty {
                    Text(item.sourceName).lineLimit(1)
                    Text("·").foregroundStyle(dotStyle)
                }
                Text(timeText).monospacedDigit()
                Spacer(minLength: 0)
            }
            .font(.system(size: 12))
            .foregroundStyle(metaStyle)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
    }

    private var timeText: String {
        guard let d = item.date else { return item.publishDate }
        return DateParsing.timeLabel.string(from: d)
    }
}

// MARK: - 详情

struct DetailView: View {
    let item: NewsItem?

    var body: some View {
        Group {
            if let item {
                ItemDetail(item: item)
            } else {
                ContentUnavailableView {
                    Label("未选择内容", systemImage: "doc.text.magnifyingglass")
                } description: {
                    Text("在中间列表里点一条新闻查看全文。")
                }
            }
        }
    }
}

struct ItemDetail: View {
    let item: NewsItem

    private var blocks: [ContentBlock] { HTMLBlockParser.cachedBlocks(id: item.id, html: item.content) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                article
                footer
            }
            .frame(maxWidth: 700, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .scrollContentBackground(.hidden)
    }

    // 头部：栏目、日期、标题、摘要、来源
    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Text(item.categoryTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                Text("·").font(.caption).foregroundStyle(.quaternary)
                if let d = item.date {
                    Text(DateParsing.fullLabel.string(from: d))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }

            Text(item.title)
                .font(.system(size: 34, weight: .bold))
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            if !item.summary.isEmpty {
                Text(item.summary)
                    .font(.system(size: 17))
                    .foregroundStyle(.secondary)
                    .lineSpacing(7.5)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                if let url = item.linkURL {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("打开原文", systemImage: "arrow.up.right")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                if !item.sourceName.isEmpty {
                    Text(item.sourceName)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 38)
        .padding(.top, 30)
        .padding(.bottom, 4)
    }

    // 正文：大节 → 小条目 → 段落，层级只靠字重与留白区分
    private var article: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                BlockView(block: block)
            }
        }
        .padding(.horizontal, 38)
        .padding(.top, 0)
        .padding(.bottom, 20)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text("内容来自公开报道，条目内已标注媒体与日期。")
                .font(.caption)
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
            if let url = item.linkURL {
                Link("原文链接", destination: url)
                    .font(.caption)
            }
        }
        .padding(.horizontal, 38)
        .padding(.bottom, 34)
    }
}

struct BlockView: View {
    let block: ContentBlock
    /// 字号缩放（卡片流里用较小字号复用同一套排版）
    var scale: CGFloat = 1
    /// 是否画大节之间的分隔线
    var showsDividers: Bool = true

    /// 整段只有一个链接（如「App Store 国区，12月23日」）时，渲染成可点的下载/打开按钮
    private var soleLink: (label: String, url: URL, isStore: Bool)? {
        let links = block.runs.compactMap(\.link)
        guard !links.isEmpty, Set(links).count == 1, let raw = links.first,
              let url = URL(string: raw) else { return nil }
        var label = block.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty, label.count <= 44 else { return nil }
        let isStore = raw.contains("apps.apple.com")
        if isStore { label = "在 App Store 打开" }
        return (label, url, isStore)
    }

    private func rich(_ size: CGFloat, _ weight: Font.Weight) -> AttributedString {
        RichText.make(block.runs, size: size, weight: weight, accent: Theme.accent)
    }

    var body: some View {
        Group {
            switch block.kind {
            case .heading2:
                VStack(alignment: .leading, spacing: 0) {
                    if showsDividers {
                        Divider().padding(.top, 10)
                    }
                    Text(rich(24 * scale, .bold))
                        .padding(.top, showsDividers ? 14 : 10)
                        .padding(.bottom, 8)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }

            case .heading3:
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(Theme.accent.opacity(0.75))
                        .frame(width: 3, height: 18.5 * scale + 1)
                        .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 18.5 * scale * 0.9 }
                    Text(rich(18.5 * scale, .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                }
                .padding(.top, 16)
                .padding(.bottom, 5)

            case .paragraph:
                if let sole = soleLink {
                    Button {
                        NSWorkspace.shared.open(sole.url)
                    } label: {
                        Label(sole.label, systemImage: sole.isStore ? "arrow.down.circle" : "arrow.up.right")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .padding(.bottom, 12)
                } else {
                    // 一段正文里常混着【小标题】、1. 2. 3. 条目和裸链接，
                    // 交给 BodyTextView 拆成小标题 / 段落 / 编号 / 链接胶囊
                    BodyTextView(text: block.text, size: 17 * scale)
                }

            case .bullet:
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("•")
                        .font(.system(size: 16 * scale))
                        .foregroundStyle(.tertiary)
                    if let sole = soleLink {
                        Button {
                            NSWorkspace.shared.open(sole.url)
                        } label: {
                            Label(sole.label, systemImage: sole.isStore ? "arrow.down.circle" : "arrow.up.right")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    } else {
                        Text(rich(17 * scale, .regular))
                            .lineSpacing(6)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                .padding(.bottom, 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 同步源设置

struct SyncSheet: View {
    @EnvironmentObject private var store: NewsStore
    @ObservedObject private var cloud = CloudSync.shared
    @ObservedObject private var appearance = WindowStyle.shared
    @Environment(\.dismiss) private var dismiss
    @State private var autoSync = NewsStore.shared.autoSyncEnabled
    /// 体育数据换新后 ticking 一下，让「体育更新至」跟着重算
    @State private var sportTick = 0

    private var newsFreshText: String {
        guard let d = store.freshestDate else { return "暂无内容" }
        return DateParsing.fullLabel.string(from: d)
    }

    private var sportFreshText: String {
        _ = sportTick
        let d = DataStore.shared.newsStamp
        guard d > Date(timeIntervalSince1970: 0) else { return "暂无内容" }
        return DateParsing.fullLabel.string(from: d)
    }

    private var librarySummary: String {
        let last = store.lastSync.map(Self.compactTime.string(from:)) ?? "未拉取"
        return "\(store.items.count) 条 · \(last)"
    }

    private var showsSyncError: Bool {
        let status = store.status
        return status.contains("失败") || status.contains("错误")
            || status.contains("无法") || status.contains("请先")
    }

    private static let compactTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()

    private static let rowFont: Font = .system(size: 13)

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("外观") {
                    HStack(spacing: 10) {
                        Text("侧边栏不透明度")
                            .font(Self.rowFont)
                            .fixedSize()
                        Slider(value: Binding(get: { appearance.sidebarOpacity },
                                              set: { appearance.sidebarOpacity = $0 }),
                               in: 0...1)
                            .controlSize(.small)
                        Text("\(Int((appearance.sidebarOpacity * 100).rounded()))%")
                            .font(Self.rowFont)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 38, alignment: .trailing)
                    }
                }

                Section {
                    LabeledContent("新闻", value: newsFreshText)
                        .font(Self.rowFont)
                    LabeledContent("体育", value: sportFreshText)
                        .font(Self.rowFont)
                    if showsSyncError {
                        Text(store.status)
                            .font(Self.rowFont)
                            .foregroundStyle(.red)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } header: {
                    HStack {
                        Text("数据更新")
                        Spacer()
                        Button("立即刷新") {
                            store.syncFromURL()
                            DataStore.shared.refreshRemote(force: true)
                        }
                        .controlSize(.small)
                    }
                }

                Section("同步") {
                    Toggle("自动同步", isOn: $autoSync)
                        .font(Self.rowFont)
                    LabeledContent("本地库", value: librarySummary)
                        .font(Self.rowFont)
                    HStack(spacing: 10) {
                        Text("iCloud 同步")
                            .font(Self.rowFont)
                            .fixedSize()
                        Spacer(minLength: 8)
                        Text(cloud.statusLine)
                            .font(Self.rowFont)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Toggle("", isOn: Binding(
                            get: { cloud.enabled },
                            set: { cloud.setEnabled($0) }
                        ))
                        .labelsHidden()
                    }
                    .help(cloud.folderURL?.path ?? "未找到 iCloud 云盘")
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("保存并刷新") {
                    store.setAutoSync(autoSync)
                    dismiss()
                    store.syncFromURL()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 460, height: 398)
        .onReceive(NotificationCenter.default.publisher(for: .sportDataUpdated)) { _ in
            sportTick += 1
        }
    }
}

// MARK: - RSS 订阅源

struct RSSSheet: View {
    @EnvironmentObject private var store: NewsStore
    @ObservedObject private var rss = RSSStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var newURL = ""
    @State private var isAdding = false
    @State private var addError: String?
    @FocusState private var urlFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("订阅源")
                    .font(.headline)
                if rss.feeds.isEmpty {
                    Text("还没有订阅源，在下面粘贴一个 RSS / Atom 地址即可。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(rss.feeds) { feed in
                                feedRow(feed)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .frame(maxHeight: 190)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)

            Divider()
                .padding(.vertical, 14)

            VStack(alignment: .leading, spacing: 8) {
                Text("添加订阅源")
                    .font(.headline)
                HStack(spacing: 8) {
                    TextField("地址", text: $newURL,
                              prompt: Text("https://example.com/feed.xml"))
                        .textFieldStyle(.roundedBorder)
                        .focused($urlFocused)
                        .onSubmit { addFeed() }
                        .disabled(isAdding)
                        .onChange(of: newURL) { _, _ in addError = nil }
                    if isAdding { ProgressView().controlSize(.small) }
                    Button("添加并抓取") { addFeed() }
                        .disabled(newURL.trimmingCharacters(in: .whitespaces).isEmpty || isAdding)
                }
                if let addError {
                    Text(addError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                Text("订阅源的内容只放在侧边栏「RSS」分组里，不会混进新闻栏目；按标题 + 发布时间去重。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 18)

            Spacer(minLength: 12)

            Divider()

            HStack(spacing: 10) {
                Button("刷新全部") {
                    Task { await rss.refreshAll() }
                }
                .disabled(rss.feeds.isEmpty || rss.isRefreshing)
                if rss.isRefreshing {
                    ProgressView().controlSize(.small)
                    Text("正在刷新…").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 580, height: 480)
        .onAppear {
            DispatchQueue.main.async { urlFocused = true }
        }
    }

    private func addFeed() {
        guard !isAdding else { return }
        let trimmed = newURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let input = newURL
        Task {
            isAdding = true
            addError = nil
            let err = await rss.add(urlString: input)
            isAdding = false
            if let err {
                // 失败：错误就地显示，地址保留下来方便改
                addError = err
                urlFocused = true
            } else {
                newURL = ""
                urlFocused = true
            }
        }
    }

    private func feedRow(_ feed: RSSFeed) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { feed.enabled },
                set: { rss.setEnabled(feed, $0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)

            VStack(alignment: .leading, spacing: 2) {
                Text(feed.title.isEmpty ? feed.url : feed.title)
                    .lineLimit(1)
                Text(feed.url)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if !feed.lastError.isEmpty {
                    Text(feed.lastError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)

            Button {
                rss.remove(feed)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("移除这个订阅源")
        }
    }
}

// MARK: - App 图标（界面内小图标）

struct BrandIcon: View {
    var size: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    /// 图标按外观缓存：BrandHeader 随云状态重绘，不必每次 body 都从磁盘读 PNG
    private static var iconCache: [String: NSImage] = [:]
    private static var fallbackTrimmed: NSImage?

    private var image: NSImage? {
        let name = colorScheme == .dark ? "AppIconDark" : "AppIconLight"
        if let cached = Self.iconCache[name] { return cached }
        if let url = Bundle.main.url(forResource: name, withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            let trimmed = img.trimmingTransparentBorder()
            Self.iconCache[name] = trimmed
            return trimmed
        }
        if Self.fallbackTrimmed == nil {
            Self.fallbackTrimmed = NSApp.applicationIconImage?.trimmingTransparentBorder()
        }
        return Self.fallbackTrimmed
    }

    var body: some View {
        Image(nsImage: image ?? NSImage())
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous))
    }
}

private extension NSImage {
    /// 裁掉四周完全透明的边距，使不透明内容紧贴显示框；扫不到内容或无 alpha 时原样返回。
    func trimmingTransparentBorder() -> NSImage {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return self }
        let w = cg.width, h = cg.height
        guard w > 0, h > 0,
              let provider = cg.dataProvider,
              let data = provider.data,
              let base = CFDataGetBytePtr(data) else { return self }
        let bpp = cg.bitsPerPixel / 8
        let stride = cg.bytesPerRow
        let hasAlpha = cg.bitsPerPixel > 24
        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            let row = base.advanced(by: y * stride)
            for x in 0..<w {
                let px = row.advanced(by: x * bpp)
                let alpha: UInt8 = hasAlpha ? px[bpp - 1] : 255
                if alpha > 8 {
                    minX = min(minX, x); maxX = max(maxX, x)
                    minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }
        guard maxX >= minX, maxY >= minY else { return self }
        let crop = CGRect(x: minX, y: h - maxY - 1, width: maxX - minX + 1, height: maxY - minY + 1)
        guard let cropped = cg.cropping(to: crop) else { return self }
        return NSImage(cgImage: cropped, size: NSSize(width: cropped.width, height: cropped.height))
    }
}
