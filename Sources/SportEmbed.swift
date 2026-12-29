import AppKit
import SwiftUI

// MARK: - 体育导航项（与赛程网站栏目一一对应）

enum SportNav {
    static let items: [(key: String, title: String, symbol: String)] = [
        ("news",   "最新消息",   "newspaper"),
        ("foot",   "中国足球队", "soccerball"),
        ("basket", "中国篮球队", "basketball"),
        ("u",      "U系列国家队", "person.3"),
        ("pp",     "中国乒乓球队", "sportscourt"),
        ("rank",   "世界排名",   "trophy"),
        ("cal",    "赛程日历",   "calendar"),
    ]
}

/// 内容较长、按需分批铺卡的面板（如最新消息 160+ 条）
protocol GrowableSportPanel: AnyObject {
    /// 补下一批内容；返回这一批新增的高度（0 表示没有新增）。
    /// 面板自己增量量高，宿主只按差值长高，不再整表重排（整表 fittingSize 会随行数越来越慢）。
    func growIfNeeded() -> CGFloat
}

/// 嵌入市井中间栏的体育面板宿主：自带滚动区，按 key 切换对应赛程面板。
final class SportPanelHost: NSView {
    private var scroll: NSScrollView!
    private var container: PanelContainer!
    private var currentPanel: NSView?
    /// 各栏目面板建一次就留着复用：来回点体育栏目不再反复重建卡片树
    private var panelCache: [String: NSView] = [:]
    /// 正在等待异步构建的栏目 key，用来丢弃过期构建
    private var pendingKey: String?
    /// 当前展示的栏目 key：体育数据在线刷新后要按它原地重建
    private var currentKey: String?
    /// 持有详情弹层，避免被释放
    private var sheets: [NSWindowController] = []
    /// 后台预热版本号：切栏目后先把其它栏目悄悄建好，下次点就秒开
    private var preheatToken = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        buildInterface()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func buildInterface() {
        wantsLayer = true
        scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)

        container = PanelContainer()
        scroll.documentView = container

        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        // 窗口/分栏宽度变化时重新铺满面板
        NotificationCenter.default.addObserver(self, selector: #selector(clipResized),
                                               name: NSView.frameDidChangeNotification,
                                               object: scroll.contentView)

        // 滚到底部附近时给长列表补下一批
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled),
                                               name: NSView.boundsDidChangeNotification,
                                               object: scroll.contentView)

        // 远端体育数据换了，缓存的面板整批作废，按当前栏目原地重建
        NotificationCenter.default.addObserver(self, selector: #selector(sportDataReloaded),
                                               name: .sportDataUpdated, object: nil)
    }

    @objc private func sportDataReloaded() {
        panelCache.removeAll()
        guard let key = currentKey else { return }
        show(key: key)
    }

    override func layout() {
        super.layout()
        container?.relayout(width: scroll.contentSize.width)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.container?.relayout(width: self.scroll.contentSize.width)
        }
    }

    private var resizeWork: DispatchWorkItem?
    @objc private func clipResized() {
        // 拖窗口时 frameDidChange 会连发，合并成一次重排，避免连续量高度把界面拖卡
        resizeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.container?.relayout(width: self.scroll.contentSize.width)
        }
        resizeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: work)
    }

    /// 面板内部换了内容（切分类、换名单）后重算高度
    func panelContentChanged() {
        container?.relayout(width: scroll.contentSize.width)
    }

    @objc private func scrolled() {
        guard let panel = currentPanel as? GrowableSportPanel else { return }
        let clip = scroll.contentView.bounds
        // 内容还没高过可视区（也就没有可滚的余地）时不补，避免刚切进来连补好几批
        let viewport = scroll.contentView.bounds.height
        guard container.bounds.height > viewport + 1 else { return }
        // 离底部 900pt 以内就补一批，避免滚到底才开始加载
        guard clip.maxY > container.bounds.height - 900 else { return }
        // 增量补：只把新铺内容的量好的高度加给容器，避免滚动中整表重排（以前一次卡 100ms 以上）
        let delta = panel.growIfNeeded()
        if delta > 0 { container.grow(by: delta) }
    }

    func show(key: String) {
        pendingKey = key
        currentKey = key
        // 切过来时滚动条复位，避免沿用上一个栏目的偏移
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)

        if let cached = panelCache[key] {
            currentPanel?.removeFromSuperview()
            currentPanel = cached
            container.restorePanel(cached)
            schedulePreheat()
            return
        }

        // 没缓存：先把旧面板撤掉，让侧边栏点击立刻得到反馈，面板在本轮事件结束后再建
        currentPanel?.removeFromSuperview()
        currentPanel = nil
        // 先挂一张极轻的骨架（胶囊位 + 几块灰色占位卡），点击立刻有反馈；
        // 真面板在本轮事件结束后再建，建好直接替换骨架
        container.setPanel(SportSkeletonPanel())
        DispatchQueue.main.async { [weak self] in
            guard let self, self.pendingKey == key else { return }
            let panel = self.makePanel(for: key)
            self.panelCache[key] = panel
            guard self.pendingKey == key else { return }
            self.currentPanel = panel
            self.container.setPanel(panel)
            self.schedulePreheat()
        }
    }

    /// 当前栏目铺好之后，隔一小段空闲时间把还没建过的栏目挨个预热：
    /// 真点过去时直接命中缓存，不用在主线程现建（切栏目卡顿主要来自这里）
    private func schedulePreheat() {
        preheatToken += 1
        let token = preheatToken
        let pending = SportNav.items.map { $0.key }
            .filter { $0 != currentKey && panelCache[$0] == nil }
        guard !pending.isEmpty else { return }
        var delay = 0.28
        for key in pending {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.preheatToken == token, self.panelCache[key] == nil else { return }
                guard let win = self.window, win.isVisible, win.occlusionState.contains(.visible) else { return }
                let panel = self.makePanel(for: key)
                self.panelCache[key] = panel
                DispatchQueue.main.async { self.container.warm(panel) }
            }
            delay += 0.22
        }
    }

    private func makePanel(for key: String) -> NSView {
        switch key {
        case "news":
            return NewsPanel { [weak self] n in self?.openNews(n) }
        case "foot", "basket", "u":
            return SchedulePanel(nav: key) { [weak self] m in self?.openMatch(m) }
        case "pp":
            return PpPanel { [weak self] e in self?.openPp(e) }
        case "rank":
            return RankPanel { [weak self] e in self?.openPp(e) }
        case "cal":
            let cal = CalendarPanel(onOpenMatch: { [weak self] m in self?.openMatch(m) },
                                    onOpenPp: { [weak self] e in self?.openPp(e) })
            // 换日期/翻月后当日赛事条数会变，面板高度要跟着重算，
            // 否则面板被撑到旧高度，多出来的卡片会被压扁（多行文字被裁掉）
            cal.onContentChanged = { [weak self] in self?.panelContentChanged() }
            return cal
        default:
            return NSView()
        }
    }

    private func openMatch(_ m: Match) {
        let wc = DetailSheetController(match: m)
        sheets.append(wc)
        wc.showWindow(nil)
    }

    private func openPp(_ e: PpEvent) {
        let wc = DetailSheetController(pp: e)
        sheets.append(wc)
        wc.showWindow(nil)
    }

    private func openNews(_ n: News) {
        if let url = URL(string: n.url ?? "") { NSWorkspace.shared.open(url) }
    }
}

/// 手动布局的文档视图：面板按可视宽度铺满，高度取自约束系统，避免 NSStackView 压缩宽度
final class PanelContainer: NSView {
    private var panel: NSView?
    /// 内容列最大宽度，与新闻 / 体育最新消息的 SwiftUI 列（840）一致
    private static let maxContentWidth: CGFloat = 840
    /// 窄窗口时内容列距两侧的最小边距，与 SwiftUI 的 .padding(.horizontal, 26) 一致
    private static let edgePadding: CGFloat = 26
    /// 极窄窗口下保留的最小内容宽度，避免面板内部约束被压垮
    private static let minContentWidth: CGFloat = 320
    /// 面板顶部 / 底部留白（总文档高 = 顶距 + 面板高 + 底距）
    private let topInset: CGFloat = 20
    private let bottomInset: CGFloat = 28
    /// 上次排版结果：宽度和高度都没变就不用重新量高度（Auto Layout 测量很贵）
    private var lastWidth: CGFloat = 0
    private var lastHeight: CGFloat = 0

    override var isFlipped: Bool { true }

    /// 给定容器宽度，返回与新闻列对齐的内容列宽：宽屏封顶 840，窄屏保留 26pt 边距（下限 320）。
    private func contentWidth(for containerWidth: CGFloat) -> CGFloat {
        min(max(containerWidth - Self.edgePadding * 2, Self.minContentWidth),
            Self.maxContentWidth)
    }

    /// 内容列在容器内水平居中；窄屏列宽吃满时等价于左缘 26pt。
    private func contentX(for containerWidth: CGFloat, width w: CGFloat) -> CGFloat {
        (containerWidth - w) / 2
    }

    /// 统一的面板落位矩形：水平居中限宽，顶部留白固定，高度由调用方给定。
    private func panelFrame(containerWidth: CGFloat, height: CGFloat) -> NSRect {
        let w = contentWidth(for: containerWidth)
        return NSRect(x: contentX(for: containerWidth, width: w),
                      y: topInset, width: w, height: height)
    }

    override func layout() {
        super.layout()
        if let w = superview?.bounds.width, abs(w - bounds.width) > 0.5 {
            relayout(width: w)
        }
    }

    func clearPanel() {
        panel?.removeFromSuperview()
        panel = nil
        lastWidth = 0
        lastHeight = 0
        setFrameSize(NSSize(width: bounds.width, height: 0))
    }

    func setPanel(_ v: NSView) {
        panel?.removeFromSuperview()
        panel = v
        lastWidth = 0
        v.translatesAutoresizingMaskIntoConstraints = true
        addSubview(v)
        relayout(width: bounds.width)
    }

    /// 复用一个已经量好高度的缓存面板：尺寸没变就直接挂回去，不再跑 Auto Layout 测量
    func restorePanel(_ v: NSView) {
        panel?.removeFromSuperview()
        panel = v
        v.translatesAutoresizingMaskIntoConstraints = true
        addSubview(v)
        let w = contentWidth(for: bounds.width)
        // 命中缓存：宽度没变就直接按它自己量好的高度挂回去（以前这里错用了上一个面板的容器高度）
        if abs(v.frame.width - w) < 0.5, v.frame.height > 10, bounds.width > 0 {
            let h = v.frame.height
            v.frame = panelFrame(containerWidth: bounds.width, height: h)
            lastWidth = bounds.width
            lastHeight = h + topInset + bottomInset
            setFrameSize(NSSize(width: bounds.width, height: lastHeight))
            return
        }
        lastWidth = 0
        relayout(width: bounds.width)
    }

    /// 滚动中补批：面板自己量好新增高度，这里只做加法，不再整表量高
    func grow(by delta: CGFloat) {
        guard let p = panel, delta > 0, bounds.width > 0 else { return }
        let h = max(p.frame.height, 10) + delta
        p.frame = panelFrame(containerWidth: bounds.width, height: h)
        let total = h + topInset + bottomInset
        lastWidth = bounds.width
        lastHeight = total
        setFrameSize(NSSize(width: bounds.width, height: total))
    }

    /// 后台预热：把面板按当前可视宽度先量一遍高度，真切换时 restorePanel 直接命中
    func warm(_ v: NSView) {
        guard bounds.width > 0 else { return }
        let w = contentWidth(for: bounds.width)
        let x = contentX(for: bounds.width, width: w)
        v.translatesAutoresizingMaskIntoConstraints = true
        v.frame = NSRect(x: x, y: topInset, width: w, height: max(v.frame.height, 10))
        v.layoutSubtreeIfNeeded()
        v.frame = NSRect(x: x, y: topInset, width: w, height: max(v.fittingSize.height, 10))
    }

    func relayout(width: CGFloat) {
        guard let p = panel, width > 0 else { return }
        let w = contentWidth(for: width)
        let x = contentX(for: width, width: w)
        p.frame = NSRect(x: x, y: topInset, width: w, height: max(p.frame.height, 10))
        p.layoutSubtreeIfNeeded()
        let h = max(p.fittingSize.height, 10)
        p.frame = NSRect(x: x, y: topInset, width: w, height: h)

        let total = h + topInset + bottomInset
        guard abs(lastWidth - width) > 0.5 || abs(lastHeight - total) > 0.5 else { return }
        lastWidth = width
        lastHeight = total
        setFrameSize(NSSize(width: width, height: total))
    }
}

// MARK: - 骨架占位（切栏目瞬间先铺这张，真面板建好再换掉）

/// 极轻的占位面板：一枚空的胶囊条 + 4 块灰色圆角占位卡，
/// 只用来让点击立刻有反馈，不做任何数据与文字渲染。
final class SportSkeletonPanel: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let dark = NSApp?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        build(dark: dark)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func build(dark: Bool) {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        let fill = dark ? NSColor.white.withAlphaComponent(0.05) : NSColor.black.withAlphaComponent(0.035)
        let bar = block(width: 288, height: 32, radius: 16, fill: fill)
        bar.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(bar)
        bar.centerXAnchor.constraint(equalTo: stack.centerXAnchor).isActive = true

        for i in 0..<4 {
            let h: CGFloat = i == 0 ? 128 : 108
            let card = block(width: 0, height: h, radius: 14, fill: fill)
            stack.addArrangedSubview(card)
            card.translatesAutoresizingMaskIntoConstraints = false
            card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    private func block(width: CGFloat, height: CGFloat, radius: CGFloat, fill: NSColor) -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.cornerRadius = radius
        v.layer?.backgroundColor = fill.cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        if width > 0 { v.widthAnchor.constraint(equalToConstant: width).isActive = true }
        v.heightAnchor.constraint(equalToConstant: height).isActive = true
        return v
    }
}

// MARK: - SwiftUI 包装

struct SportPanelRepresentable: NSViewRepresentable {
    let key: String

    func makeNSView(context: Context) -> SportPanelHost {
        let host = SportPanelHost()
        context.coordinator.lastKey = key
        host.show(key: key)
        return host
    }

    func updateNSView(_ nsView: SportPanelHost, context: Context) {
        guard context.coordinator.lastKey != key else { return }
        context.coordinator.lastKey = key
        nsView.show(key: key)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var lastKey: String?
    }
}
