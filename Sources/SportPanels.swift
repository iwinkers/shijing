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

// MARK: - 新闻面板

final class NewsPanel: NSView, GrowableSportPanel {
    private let onOpen: (News) -> Void
    private var filter = "全部"
    private let list = NSStackView()
    private let cats = ["全部", "男足", "男篮", "女足", "女篮", "U系列", "乒乓球", "海外球员"]
    private var nodes: [SportNode] = []
    private var rendered = 0
    /// 每批条数逐步放大：开头小批量保证切换秒开，越往下布局代价越高、越不该频繁补
    private var batch = 18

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
        root.addArrangedSubview(seg)

        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 0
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
        list.removeAllArrangedSubviews()
        let items = filtered()
        rendered = 0
        nodes = []
        guard !items.isEmpty else {
            list.addArrangedSubview(UI.label(text: "该分类暂无最新消息", color: .secondaryLabelColor))
            return
        }
        for g in groupedByDay(items, date: { $0.date }) {
            nodes.append(.day(g.key))
            g.items.forEach { nodes.append(.news($0)) }
        }
        appendBatch()
    }

    private func appendBatch() {
        let start = rendered
        let end = min(rendered + batch, nodes.count)
        batch = min(batch + 10, 48)
        guard start < end else { return }
        for i in start..<end {
            switch nodes[i] {
            case .day(let key):
                list.addFullWidth(SportList.sectionHeader(SportList.dayTitle(key.isEmpty ? nil : key)))
            case .news(let n):
                var isLastOfDay = true
                if i + 1 < nodes.count, case .day = nodes[i + 1] { isLastOfDay = true } else if i + 1 < nodes.count { isLastOfDay = false }
                addFixedWidthRow(list, NewsCardView(news: n, hero: i == start && rendered == 0) { self.onOpen(n) }, last: isLastOfDay, separator: false)
            default:
                break
            }
        }
        rendered = end
    }

    /// 滚动到接近底部时补一批
    func growIfNeeded() -> Bool {
        guard rendered < nodes.count else { return false }
        appendBatch()
        return true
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
    private let list = NSStackView()
    private var squadKey: String?
    /// 分批渲染状态：一次只铺 batch 张卡片，滚动接近底部再补
    private var nodes: [SportListNode] = []
    private var renderedCount = 0
    private var batch = 10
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
        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 0
        root.addArrangedSubview(list)
        list.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        render()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func render() {
        list.removeAllArrangedSubviews()
        let data = DataStore.shared.matches(for: nav)
        guard !data.isEmpty else {
            list.addArrangedSubview(UI.label(text: "暂无赛程数据", color: .secondaryLabelColor))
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

    private func appendBatch() {
        let end = min(renderedCount + batch, nodes.count)
        guard renderedCount < end else { return }
        for i in renderedCount..<end {
            switch nodes[i] {
            case .gap(let h):
                let gap = NSView()
                gap.translatesAutoresizingMaskIntoConstraints = false
                gap.heightAnchor.constraint(equalToConstant: h).isActive = true
                list.addArrangedSubview(gap)
            case .header(let title, let count, let hint):
                list.addFullWidth(sectionHeader(title, count: count, hint: hint))
            case .match(let m):
                list.addFullWidth(ScheduleCardView(match: m) { self.onOpen(m) })
            case .pp:
                break
            }
        }
        renderedCount = end
        batch = min(batch + 6, 36)
        if renderedCount >= nodes.count, !squadDone {
            squadDone = true
            renderSquad()
        }
    }

    func growIfNeeded() -> Bool {
        guard renderedCount < nodes.count else { return false }
        appendBatch()
        return true
    }

    /// 分段标题：「即将开始 3 场」+ 右侧提示，与网页版赛程一致
    private func sectionHeader(_ title: String, count: Int, hint: String?) -> NSView {
        let holder = NSView()
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(row)

        row.addArrangedSubview(UI.label(text: title, font: .systemFont(ofSize: 15, weight: .semibold)))
        row.addArrangedSubview(UI.label(text: "\(count) 场", font: .systemFont(ofSize: 12), color: .tertiaryLabelColor))
        if let hint, !hint.isEmpty {
            let spacer = NSView()
            spacer.translatesAutoresizingMaskIntoConstraints = false
            spacer.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
            row.addArrangedSubview(spacer)
            row.addArrangedSubview(UI.label(text: hint, font: .systemFont(ofSize: 11), color: .tertiaryLabelColor, alignment: .right))
        }
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 2),
            row.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -2),
            row.topAnchor.constraint(equalTo: holder.topAnchor, constant: 10),
            row.bottomAnchor.constraint(equalTo: holder.bottomAnchor, constant: -8),
        ])
        return holder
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
            sqBox.addArrangedSubview(seg)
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
    private var group = "wtt"
    private let list = NSStackView()
    private let groups: [(key: String, name: String)] = [("wtt", "WTT"), ("majors", "三大赛"), ("asianall", "世青赛、亚洲赛事")]
    /// 分批渲染状态（乒乓球赛事同样按段铺卡，先铺一屏再补）
    private var nodes: [SportListNode] = []
    private var renderedCount = 0
    private var batch = 10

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
        let seg = GlassChipsBar(titles: groups.map { $0.name }, selected: 0)
        seg.onSelect = { [weak self] i in self?.groupChanged(i) }
        root.addArrangedSubview(seg)
        list.orientation = .vertical; list.alignment = .leading; list.spacing = 0
        root.addArrangedSubview(list)
        list.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        render()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func groupChanged(_ index: Int) {
        guard index >= 0, index < groups.count else { return }
        group = groups[index].key
        render()
        notifyHost()
    }

    private var groupName: String {
        groups.first { $0.key == group }?.name ?? ""
    }

    private func render() {
        list.removeAllArrangedSubviews()
        let items = DataStore.shared.ppEvents(group: group)
            .sorted { ($0.start ?? "") < ($1.start ?? "") }
        guard !items.isEmpty else {
            list.addArrangedSubview(UI.label(text: "该分组暂无赛事", color: .secondaryLabelColor))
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

    private func appendBatch() {
        let end = min(renderedCount + batch, nodes.count)
        guard renderedCount < end else { return }
        for i in renderedCount..<end {
            switch nodes[i] {
            case .gap(let h):
                let gap = NSView()
                gap.translatesAutoresizingMaskIntoConstraints = false
                gap.heightAnchor.constraint(equalToConstant: h).isActive = true
                list.addArrangedSubview(gap)
            case .header(let title, let count, let hint):
                list.addFullWidth(sectionHeader(title, count: count, hint: hint))
            case .pp(let e):
                list.addFullWidth(PpScheduleCardView(pp: e, group: groupName) { self.onOpen(e) })
            case .match:
                break
            }
        }
        renderedCount = end
        batch = min(batch + 6, 36)
    }

    func growIfNeeded() -> Bool {
        guard renderedCount < nodes.count else { return false }
        appendBatch()
        return true
    }

    /// 分段标题：「即将开始 3 项」+ 右侧提示
    private func sectionHeader(_ title: String, count: Int, hint: String?) -> NSView {
        let holder = NSView()
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(row)

        row.addArrangedSubview(UI.label(text: title, font: .systemFont(ofSize: 15, weight: .semibold)))
        row.addArrangedSubview(UI.label(text: "\(count) 项", font: .systemFont(ofSize: 12), color: .tertiaryLabelColor))
        if let hint, !hint.isEmpty {
            let spacer = NSView()
            spacer.translatesAutoresizingMaskIntoConstraints = false
            spacer.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
            row.addArrangedSubview(spacer)
            row.addArrangedSubview(UI.label(text: hint, font: .systemFont(ofSize: 11), color: .tertiaryLabelColor, alignment: .right))
        }
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 2),
            row.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -2),
            row.topAnchor.constraint(equalTo: holder.topAnchor, constant: 10),
            row.bottomAnchor.constraint(equalTo: holder.bottomAnchor, constant: -8),
        ])
        return holder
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
        for (i, r) in rows.enumerated() {
            addRow(root, RankCardView(rank: r), last: i == rows.count - 1)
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
        ppBox.addArrangedSubview(seg)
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
