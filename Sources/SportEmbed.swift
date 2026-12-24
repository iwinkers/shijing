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
    /// 补下一批内容；返回是否真的有新增（有则需要重算高度）
    func growIfNeeded() -> Bool
}

/// 嵌入市井中间栏的体育面板宿主：自带滚动区，按 key 切换对应赛程面板。
final class SportPanelHost: NSView {
    private var scroll: NSScrollView!
    private var container: PanelContainer!
    private var currentPanel: NSView?
    /// 持有详情弹层，避免被释放
    private var sheets: [NSWindowController] = []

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

    @objc private func clipResized() {
        container?.relayout(width: scroll.contentSize.width)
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
        if panel.growIfNeeded() {
            container.relayout(width: scroll.contentSize.width)
        }
    }

    func show(key: String) {
        currentPanel?.removeFromSuperview()
        let panel = makePanel(for: key)
        currentPanel = panel
        container.setPanel(panel)
        // 切过来时滚动条复位，避免沿用上一个栏目的偏移
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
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
            return CalendarPanel(onOpenMatch: { [weak self] m in self?.openMatch(m) },
                                 onOpenPp: { [weak self] e in self?.openPp(e) })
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
    private let inset: CGFloat = 28

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        if let w = superview?.bounds.width, abs(w - bounds.width) > 0.5 {
            relayout(width: w)
        }
    }

    func setPanel(_ v: NSView) {
        panel = v
        v.translatesAutoresizingMaskIntoConstraints = true
        addSubview(v)
        relayout(width: bounds.width)
    }

    func relayout(width: CGFloat) {
        guard let p = panel, width > 0 else { return }
        let w = max(width - inset * 2, 320)
        p.frame = NSRect(x: inset, y: 20, width: w, height: 10)
        p.layoutSubtreeIfNeeded()
        let h = p.fittingSize.height

        p.frame = NSRect(x: inset, y: 20, width: w, height: max(h, 10))

        setFrameSize(NSSize(width: width, height: max(h, 10) + 48))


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
