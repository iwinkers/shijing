import AppKit

// 体育各面板统一排版：按日期分组的纯文本行（与新闻栏目一致），行间细分隔线。
// 最新消息有 160+ 条，一次性全建会让切换栏目/滚动很卡：
// 先铺一屏左右（batch 行），滚动到接近底部再补下一批。

/// 赛程类面板先铺一批、滚到底再补的分批节点（避免一次建几百张卡片拖慢切栏目）
private enum SportListNode {
    case header(String, Int, String?)
    case gap(CGFloat)
    case match(Match)
    case pp(PpEvent)
}

enum SportNode {
    case day(String)      // 原始日期串（yyyy-MM-dd）
    case news(News)
    case match(Match)
    case pp(PpEvent)
}

private func groupedByDay<T>(_ items: [T], date: (T) -> String?) -> [(key: String, items: [T])] {
    var out: [(key: String, items: [T])] = []
    for it in items {
        let key = date(it) ?? ""
        if let last = out.last, last.key == key {
            out[out.count - 1].items.append(it)
        } else {
            out.append((key, [it]))
        }
    }
    return out
}

/// 一行 + 一条分隔线（最后一行由调用方决定是否补线）
private func addRow(_ list: NSStackView, _ view: NSView, last: Bool) {
    list.addFullWidth(view)
    if !last {
        let line = SportList.separator()
        list.addArrangedSubview(line)
        line.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
    }
}

/// 最新消息这类长文本行：固定宽度（宽窗口不再铺满整栏，窄窗口自动收窄）
private func addFixedWidthRow(_ list: NSStackView, _ view: NSView, last: Bool, separator: Bool = true) {
    let w = SportStyle.newsWidth
    view.translatesAutoresizingMaskIntoConstraints = false
    list.addArrangedSubview(view)
    view.widthAnchor.constraint(lessThanOrEqualToConstant: w).isActive = true
    let exact = view.widthAnchor.constraint(equalToConstant: w)
    exact.priority = .defaultHigh
    exact.isActive = true
    let fit = view.widthAnchor.constraint(equalTo: list.widthAnchor)
    fit.priority = .defaultLow
    fit.isActive = true

    if separator, !last {
        let line = SportList.separator()
        list.addArrangedSubview(line)
        line.widthAnchor.constraint(lessThanOrEqualToConstant: w).isActive = true
        let lw = line.widthAnchor.constraint(equalToConstant: w)
        lw.priority = .defaultHigh
        lw.isActive = true
        let lfit = line.widthAnchor.constraint(equalTo: list.widthAnchor)
        lfit.priority = .defaultLow
        lfit.isActive = true
    }
}

/// 给要挂进列表的一行单独量身高：钉一个确定宽度排一次，只量这一行。
/// 直接对整张面板 fittingSize 会随行数越来越慢（滚到后面一次补批要 100ms 以上），
/// 而补批都是往尾部追加，容器高度只需要按增量长高。
/// 在挂进列表之前先单独量：视图还游离在窗口外，求解器只解这一棵小树，
/// 挂进列表后再量会把整条列表（几十行）一起卷进约束求解，越滚越慢。
private func measureDetached(_ v: NSView, width: CGFloat) -> CGFloat {
    guard width > 1 else { return 0 }
    v.translatesAutoresizingMaskIntoConstraints = false
    let tmp = v.widthAnchor.constraint(equalToConstant: width)
    tmp.isActive = true
    // 多行标签要在拿到真实宽度后回写 preferredMaxLayoutWidth 并刷新固有高度，
    // 全文备注行数多，单次布局可能仍按旧宽度算高，连续两遍再取 fittingSize。
    v.layoutSubtreeIfNeeded()
    v.layoutSubtreeIfNeeded()
    let h = v.fittingSize.height
    tmp.isActive = false
    return max(h, 1)
}

/// 长列表专用：按已量好的行高手动排布，不走 Auto Layout 堆栈。
/// NSStackView 每插一行都会把整棵约束树重新求解一次（几十行时单次要几十毫秒），
/// 这里行高由面板增量量好，layout 只做一次 y 累加的 frame 赋值。
final class SportManualList: NSView {
    private struct Row { let view: NSView; let height: CGFloat; let width: CGFloat? }
    private var rows: [Row] = []
    override var isFlipped: Bool { true }

    var contentHeight: CGFloat { rows.reduce(0) { $0 + $1.height } }
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: contentHeight)
    }

    /// 列表尚未布局（bounds 为 0）时的兜底行宽：不能用 0 宽建卡，
    /// 否则卡片内部多行标签/固定列在 0 宽下约束无解，求解器打断约束后拉不回正常宽度。
    private func resolvedWidth(_ explicit: CGFloat?) -> CGFloat {
        let bw = bounds.width > 1 ? bounds.width : SportStyle.panelWidth
        if let explicit { return min(explicit, bw > 1 ? bw : explicit) }
        return bw
    }

    func append(_ v: NSView, height: CGFloat, width: CGFloat? = nil) {
        v.translatesAutoresizingMaskIntoConstraints = true
        rows.append(Row(view: v, height: height, width: width))
        addSubview(v)
        // 先给一个暂定位置，真正的 y 由 layout 统一排
        let w = resolvedWidth(width)
        v.frame = NSRect(x: 0, y: 0, width: w, height: height)
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    func clearRows() {
        for r in rows { r.view.removeFromSuperview() }
        rows = []
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        var y: CGFloat = 0
        let bw = bounds.width > 1 ? bounds.width : SportStyle.panelWidth
        for r in rows {
            let w = r.width.map { min($0, bw) } ?? bw
            r.view.frame = NSRect(x: 0, y: y, width: w, height: r.height)
            y += r.height
        }
    }
}

// MARK: - 新闻面板

final class NewsPanel: NSView, GrowableSportPanel {
    private let onOpen: (News) -> Void
    private var filter = "全部"
    private let list = SportManualList()
    private let cats = ["全部", "男足", "男篮", "女足", "女篮", "U系列", "乒乓球", "海外球员"]
    private var nodes: [SportNode] = []
    private var rendered = 0
    /// 首屏一次铺 18 条（骨架先出，真面板建好直接换上）；往下滚动每次只补 3 条，
    /// 补齐代价拆到多帧，避免滚到补批位置时整帧卡 50ms 以上
    private var batch = 18
    private var chunk = 3

    init(onOpen: @escaping (News) -> Void) {
        self.onOpen = onOpen
        super.init(frame: .zero)
        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 12
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor),
            root.trailingAnchor.constraint(equalTo: trailingAnchor),
            root.topAnchor.constraint(equalTo: topAnchor),
            root.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        let seg = GlassChipsBar(titles: cats, selected: 0)
        seg.onSelect = { [weak self] i in self?.chipChanged(i) }
        centerChips(seg, in: root)

        list.translatesAutoresizingMaskIntoConstraints = false
        root.addArrangedSubview(list)
        list.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        render()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func chipChanged(_ index: Int) {
        guard index >= 0, index < cats.count else { return }
        filter = cats[index]
        render()
        notifyHost()
    }

    private func filtered() -> [News] {
        DataStore.shared.news.filter { n in
            if filter == "全部" { return true }
            if filter == "海外球员" { return n.cat == "海外球员" }
            return n.cat == filter
        }.sorted { ($0.date ?? "") > ($1.date ?? "") }
    }

    private func render() {
        list.clearRows()
        let items = filtered()
        rendered = 0
        nodes = []
        guard !items.isEmpty else {
            let v = UI.label(text: "该分类暂无最新消息", color: .secondaryLabelColor)
            let h = measureDetached(v, width: SportStyle.newsWidth)
            list.append(v, height: h)
            return
        }
        for g in groupedByDay(items, date: { $0.date }) {
            nodes.append(.day(g.key))
            g.items.forEach { nodes.append(.news($0)) }
        }
        appendBatch()
    }

    @discardableResult
    private func appendBatch() -> CGFloat {
        let start = rendered
        let step = batch > 0 ? batch : chunk
        let end = min(rendered + step, nodes.count)
        batch = 0
        guard start < end else { return 0 }
        let rowW = list.frame.width > 1 ? list.frame.width : max(bounds.width, SportStyle.newsWidth)
        var added: CGFloat = 0
        for i in start..<end {
            switch nodes[i] {
            case .day(let key):
                let v = SportList.sectionHeader(SportList.dayTitle(key.isEmpty ? nil : key))
                let h = measureDetached(v, width: rowW)
                list.append(v, height: h)
                added += h
            case .news(let n):
                let cardW = min(rowW, SportStyle.newsWidth)
                let v = NewsCardView(news: n, hero: i == start && rendered == 0) { self.onOpen(n) }
                let h = measureDetached(v, width: cardW)
                list.append(v, height: h, width: SportStyle.newsWidth)
                added += h
            default:
                break
            }
        }
        rendered = end
        return added
    }

    /// 滚动到接近底部时补一批：返回这一批新增的高度
    func growIfNeeded() -> CGFloat {
        guard rendered < nodes.count else { return 0 }
        return appendBatch()
    }

    private func notifyHost() {
        (enclosingScrollView?.superview as? SportPanelHost)?.panelContentChanged()
    }
}

// MARK: - 赛程面板（足/篮/U）

final class SchedulePanel: NSView, GrowableSportPanel {
    private let nav: String
    private let onOpen: (Match) -> Void
    private let root = NSStackView()
    private let list = SportManualList()
    private var squadKey: String?
    /// 分批渲染状态：一次只铺 batch 张卡片，滚动接近底部再补
    private var nodes: [SportListNode] = []
    private var renderedCount = 0
    private var batch = 10
    private var chunk = 3
    private var squadDone = false

    init(nav: String, onOpen: @escaping (Match) -> Void) {
        self.nav = nav
        self.onOpen = onOpen
        super.init(frame: .zero)
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 16
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor),
            root.trailingAnchor.constraint(equalTo: trailingAnchor),
            root.topAnchor.constraint(equalTo: topAnchor),
            root.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        list.translatesAutoresizingMaskIntoConstraints = false
        root.addArrangedSubview(list)
        list.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        render()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func render() {
        list.clearRows()
        let data = DataStore.shared.matches(for: nav)
        guard !data.isEmpty else {
            let v = UI.label(text: "暂无赛程数据", color: .secondaryLabelColor)
            list.append(v, height: measureDetached(v, width: max(bounds.width, SportStyle.panelWidth)))
            renderSquad()
            return
        }

        // 与网页版赛程一致：分「正在进行 / 即将开始 / 已结束」三段
        var live: [Match] = [], upcoming: [Match] = [], done: [Match] = []
        for m in data {
            if DataStore.isLive(m) { live.append(m) }
            else if (m.res ?? "todo") == "todo" { upcoming.append(m) }
            else { done.append(m) }
        }
        let time: (Match) -> String = { ($0.date ?? "") + " " + ($0.time ?? "") }
        live.sort { time($0) < time($1) }
        // 即将开始：最近的排最前（按时间顺序）
        upcoming.sort { time($0) < time($1) }
        // 已结束：最新的排最前
        done.sort { time($0) > time($1) }

        let sections: [(String, [Match], String?)] = [
            ("正在进行", live, nil),
            ("即将开始", upcoming, "按时间顺序"),
            ("已结束", done, "点击卡片查看详情"),
        ]
        // 足球/篮球赛程动辄上百场，一次性建全部卡片会让切换明显卡顿：
        // 先把节点排好，只铺第一屏，滚动接近底部再补下一批（和最新消息同一套机制）
        nodes = []
        renderedCount = 0
        batch = 10
        squadDone = false
        var first = true
        for (title, items, hint) in sections where !items.isEmpty {
            if !first { nodes.append(.gap(12)) }
            first = false
            nodes.append(.header(title, items.count, hint))
            for (i, m) in items.enumerated() {
                nodes.append(.match(m))
                if i < items.count - 1 { nodes.append(.gap(9)) }
            }
        }
        appendBatch()
    }

    @discardableResult
    private func appendBatch() -> CGFloat {
        let step = batch > 0 ? batch : chunk
        let end = min(renderedCount + step, nodes.count)
        batch = 0
        guard renderedCount < end else { return 0 }
        let rowW = list.frame.width > 1 ? list.frame.width : max(bounds.width, SportStyle.panelWidth)
        var added: CGFloat = 0
        for i in renderedCount..<end {
            switch nodes[i] {
            case .gap(let h):
                let gap = NSView()
                list.append(gap, height: h)
                added += h
            case .header(let title, let count, let hint):
                let v = sectionHeader(title, count: count, hint: hint)
                let h = measureDetached(v, width: rowW)
                list.append(v, height: h)
                added += h
            case .match(let m):
                let v = ScheduleCardView(match: m) { self.onOpen(m) }
                let h = measureDetached(v, width: rowW)
                list.append(v, height: h)
                added += h
            case .pp:
                break
            }
        }
        renderedCount = end
        if renderedCount >= nodes.count, !squadDone {
            squadDone = true
            renderSquad()
        }
        return added
    }

    func growIfNeeded() -> CGFloat {
        guard renderedCount < nodes.count else { return 0 }
        return appendBatch()
    }

    /// 分段标题：「即将开始 3 场」+ 右侧提示，与网页版赛程一致
    private func sectionHeader(_ title: String, count: Int, hint: String?) -> NSView {
        SportList.sectionHeader(title, count: count, unit: "场", hint: hint)
    }

    private func renderSquad() {
        // 名单
        let keys = DataStore.shared.squadKeys(for: nav)
        let squads = keys.compactMap { DataStore.shared.squads[$0] }
        guard !squads.isEmpty else { return }
        squadKey = squadKey ?? keys.first { DataStore.shared.squads[$0] != nil }
        let sqBox = NSStackView(); sqBox.orientation = .vertical; sqBox.spacing = 10
        sqBox.alignment = .leading
        sqBox.addArrangedSubview(SportList.sectionHeader("最新名单（\(squads.count) 队）"))
        if squads.count > 1 {
            let seg = GlassChipsBar(titles: keys.compactMap { DataStore.shared.squads[$0]?.name.map { $0 + "名单" } },
                                    selected: keys.firstIndex(of: squadKey ?? "") ?? 0)
            seg.onSelect = { [weak self] i in self?.squadChanged(i) }
            centerChips(seg, in: sqBox)
        }
        if let key = squadKey, let sq = DataStore.shared.squads[key] {
            sqBox.addArrangedSubview(SquadView(squad: sq))
        }
        root.addArrangedSubview(sqBox)
        sqBox.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
    }

    private func squadChanged(_ index: Int) {
        let keys = DataStore.shared.squadKeys(for: nav)
        guard index >= 0, index < keys.count else { return }
        squadKey = keys[index]
        root.removeAllArrangedSubviews()
        root.addArrangedSubview(list)
        list.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        render()
    }
}

// MARK: - 乒乓球面板

final class PpPanel: NSView, GrowableSportPanel {
    private let onOpen: (PpEvent) -> Void
    private var group: String = SportPpFilter.currentKey
    private let list = SportManualList()
    /// 标题行胶囊切换由 SwiftUI 宿主通过通知下发，这里持有观察者令牌
    private var filterToken: NSObjectProtocol?
    /// 分批渲染状态（乒乓球赛事同样按段铺卡，先铺一屏再补）
    private var nodes: [SportListNode] = []
    private var renderedCount = 0
    private var batch = 10
    private var chunk = 3

    init(onOpen: @escaping (PpEvent) -> Void) {
        self.onOpen = onOpen
        super.init(frame: .zero)
        let root = NSStackView()
        root.orientation = .vertical; root.alignment = .leading; root.spacing = 12
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor),
            root.trailingAnchor.constraint(equalTo: trailingAnchor),
            root.topAnchor.constraint(equalTo: topAnchor),
            root.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        // 分组胶囊已提到主界面标题行（与大标题同一行），面板内不再放胶囊，
        // 这样列表首个分区头「即将开始」与 U 系列/足篮面板处于同一高度。
        list.translatesAutoresizingMaskIntoConstraints = false
        root.addArrangedSubview(list)
        list.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        filterToken = NotificationCenter.default.addObserver(
            forName: .sportPpGroupChanged, object: nil, queue: .main
        ) { [weak self] note in
            let index = note.object as? Int ?? SportPpFilter.index
            self?.applyGroup(index: index)
        }
        render()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func applyGroup(index: Int) {
        let clamped = min(max(index, 0), SportPpFilter.groups.count - 1)
        let key = SportPpFilter.groups[clamped].key
        guard key != group else { return }
        group = key
        render()
        notifyHost()
    }

    private var groupName: String {
        SportPpFilter.name(for: group)
    }

    private func render() {
        list.clearRows()
        let items = DataStore.shared.ppEvents(group: group)
            .sorted { ($0.start ?? "") < ($1.start ?? "") }
        guard !items.isEmpty else {
            let v = UI.label(text: "该分组暂无赛事", color: .secondaryLabelColor)
            list.append(v, height: measureDetached(v, width: max(bounds.width, SportStyle.panelWidth)))
            return
        }

        // 与足/篮赛程一致：分「正在进行 / 即将开始 / 已结束」三段，卡片式排版
        var live: [PpEvent] = [], upcoming: [PpEvent] = [], done: [PpEvent] = []
        for e in items {
            switch DataStore.ppStatus(e).label {
            case "进行中": live.append(e)
            case "即将开始": upcoming.append(e)
            default: done.append(e)
            }
        }
        let endKey: (PpEvent) -> String = { $0.end ?? $0.start ?? "" }
        done.sort { endKey($0) > endKey($1) }

        let sections: [(String, [PpEvent], String?)] = [
            ("正在进行", live, nil),
            ("即将开始", upcoming, "按开始日期顺序"),
            ("已结束", done, "最近的排最前"),
        ]
        nodes = []
        renderedCount = 0
        batch = 10
        var first = true
        for (title, list_, hint) in sections where !list_.isEmpty {
            if !first { nodes.append(.gap(12)) }
            first = false
            nodes.append(.header(title, list_.count, hint))
            for (i, e) in list_.enumerated() {
                nodes.append(.pp(e))
                if i < list_.count - 1 { nodes.append(.gap(9)) }
            }
        }
        appendBatch()
    }

    @discardableResult
    private func appendBatch() -> CGFloat {
        let step = batch > 0 ? batch : chunk
        let end = min(renderedCount + step, nodes.count)
        batch = 0
        guard renderedCount < end else { return 0 }
        let rowW = list.frame.width > 1 ? list.frame.width : max(bounds.width, SportStyle.panelWidth)
        var added: CGFloat = 0
        for i in renderedCount..<end {
            switch nodes[i] {
            case .gap(let h):
                let gap = NSView()
                list.append(gap, height: h)
                added += h
            case .header(let title, let count, let hint):
                let v = sectionHeader(title, count: count, hint: hint)
                let h = measureDetached(v, width: rowW)
                list.append(v, height: h)
                added += h
            case .pp(let e):
                let v = PpScheduleCardView(pp: e, group: groupName) { self.onOpen(e) }
                let h = measureDetached(v, width: rowW)
                list.append(v, height: h)
                added += h
            case .match:
                break
            }
        }
        renderedCount = end
        return added
    }

    func growIfNeeded() -> CGFloat {
        guard renderedCount < nodes.count else { return 0 }
        return appendBatch()
    }

    /// 分段标题：「即将开始 3 项」+ 右侧提示
    private func sectionHeader(_ title: String, count: Int, hint: String?) -> NSView {
        SportList.sectionHeader(title, count: count, unit: "项", hint: hint)
    }

    private func notifyHost() {
        (enclosingScrollView?.superview as? SportPanelHost)?.panelContentChanged()
    }
}

// MARK: - 排名面板

final class RankPanel: NSView {
    private let onOpen: (PpEvent) -> Void
    private var ppKey: String = "ms"
    private var ppPanel: NSStackView?

    init(onOpen: @escaping (PpEvent) -> Void) {
        self.onOpen = onOpen
        super.init(frame: .zero)
        let root = NSStackView()
        root.orientation = .vertical; root.alignment = .leading; root.spacing = 6
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor),
            root.trailingAnchor.constraint(equalTo: trailingAnchor),
            root.topAnchor.constraint(equalTo: topAnchor),
            root.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        root.addArrangedSubview(SportList.sectionHeader("世界排名"))
        let rows = DataStore.shared.ranks
        if !rows.isEmpty {
            // 中国队四条排名（男足/女足/男篮/女篮）铺成一行四张
            let grid = RankGrid(ranks: rows, columns: 4)
            root.addArrangedSubview(grid)
            grid.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        }

        // ITTF 排名
        let pp = DataStore.shared.ppRankEvents
        guard !pp.isEmpty else { return }
        let ppBox = NSStackView(); ppBox.orientation = .vertical; ppBox.spacing = 8
        ppBox.alignment = .leading
        ppBox.addArrangedSubview(SportList.sectionHeader("中国乒乓球队 · ITTF 排名"))
        if !DataStore.shared.ppRankAsof.isEmpty {
            let hint = UI.label(text: DataStore.shared.ppRankAsof, font: SportStyle.meta, color: .tertiaryLabelColor)
            ppBox.addArrangedSubview(hint)
        }
        let seg = GlassChipsBar(titles: pp.map { $0.name ?? "" }, selected: 0)
        seg.onSelect = { [weak self] i in self?.ppChanged(i) }
        centerChips(seg, in: ppBox)
        let panel = NSStackView(); panel.orientation = .vertical; panel.alignment = .leading; panel.spacing = 0
        ppBox.addArrangedSubview(panel)
        panel.widthAnchor.constraint(equalTo: ppBox.widthAnchor).isActive = true
        root.addArrangedSubview(ppBox)
        ppBox.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        ppPanel = panel
        renderPp(panel)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func ppChanged(_ index: Int) {
        guard index >= 0, index < DataStore.shared.ppRankEvents.count else { return }
        ppKey = DataStore.shared.ppRankEvents[index].key ?? "ms"
        guard let panel = ppPanel else { return }
        panel.removeAllArrangedSubviews()
        renderPp(panel)
        // 各单项名单条数不同，换完要重算面板高度，否则外层还按旧高度拉伸，上方卡片会被挤下去
        notifyHost()
    }

    /// 面板内容变化后请宿主重新量高
    private func notifyHost() {
        guard let scroll = enclosingScrollView else { return }
        (scroll.superview as? SportPanelHost)?.panelContentChanged()
    }

    private func renderPp(_ panel: NSStackView) {
        panel.removeAllArrangedSubviews()
        guard let ev = DataStore.shared.ppRankEvents.first(where: { $0.key == ppKey }) else { return }
        if let note = ev.note, !note.isEmpty {
            let n = UI.label(text: note, font: SportStyle.meta, color: .secondaryLabelColor, lines: 2)
            panel.addFullWidth(n)
        }
        let list = ev.list ?? []
        for (i, e) in list.enumerated() {
            let title = "\(e.r ?? 0)  \(e.cn ?? "")\(e.f == "cn" ? " ★" : "")"
            let sub = SportText.join(e.en, e.asName, e.pts.map { "\($0) 分" } ?? "积分待核实")
            addRow(panel, SportRowView(title: title, summary: sub, meta: nil), last: i == list.count - 1)
        }
    }
}

/// 面板顶部的分段胶囊一律水平居中：外包一层占满整行的容器，和下方卡片列同一条轴线
func centerChips(_ seg: GlassChipsBar, in parent: NSStackView) {
    let box = NSView()
    box.translatesAutoresizingMaskIntoConstraints = false
    seg.translatesAutoresizingMaskIntoConstraints = false
    box.addSubview(seg)
    parent.addArrangedSubview(box)
    NSLayoutConstraint.activate([
        box.widthAnchor.constraint(equalTo: parent.widthAnchor),
        seg.centerXAnchor.constraint(equalTo: box.centerXAnchor),
        seg.topAnchor.constraint(equalTo: box.topAnchor),
        seg.bottomAnchor.constraint(equalTo: box.bottomAnchor),
    ])
}

// MARK: - 乒乓顶部分组筛选（标题行胶囊与 AppKit 面板共享同一份选中状态）

extension Notification.Name {
    /// 标题行乒乓分组胶囊切换；object 为新的分组下标 Int
    static let sportPpGroupChanged = Notification.Name("sportPpGroupChanged")
}

enum SportPpFilter {
    static let groups: [(key: String, name: String)] = [
        ("wtt", "WTT"),
        ("majors", "三大赛"),
        ("asianall", "世青赛、亚洲赛事"),
    ]

    private static let indexKey = "sport.pp.groupIndex"

    static var index: Int {
        get {
            let i = UserDefaults.standard.integer(forKey: indexKey)
            return min(max(i, 0), groups.count - 1)
        }
        set {
            let i = min(max(newValue, 0), groups.count - 1)
            UserDefaults.standard.set(i, forKey: indexKey)
            NotificationCenter.default.post(name: .sportPpGroupChanged, object: i)
        }
    }

    static var currentKey: String { groups[index].key }

    static func name(for key: String) -> String {
        groups.first { $0.key == key }?.name ?? ""
    }
}
