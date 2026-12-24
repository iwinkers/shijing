import AppKit

// MARK: - 新闻面板
//
// 最新消息有 160+ 条，一次性把卡片全建出来会让切换栏目/滚动都很卡：
// 先铺一屏左右（batch 条），滚动到接近底部再补下一批。

final class NewsPanel: NSView, GrowableSportPanel {
    private let onOpen: (News) -> Void
    private var filter = "全部"
    private let list = NSStackView()
    private let cats = ["全部", "男足", "男篮", "女足", "女篮", "U系列", "乒乓球", "海外球员"]
    private var allItems: [News] = []
    private var rendered = 0
    /// 每批条数逐步放大：开头小批量保证切换秒开，越往下布局代价越高、越不该频繁补
    private var batch = 18

    init(onOpen: @escaping (News) -> Void) {
        self.onOpen = onOpen
        super.init(frame: .zero)
        let root = NSStackView()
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

        let seg = NSSegmentedControl(labels: cats, trackingMode: .selectOne, target: self, action: #selector(chipChanged(_:)))
        seg.selectedSegment = 0
        seg.segmentDistribution = .fillEqually
        root.addArrangedSubview(seg)

        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 12
        root.addArrangedSubview(list)
        list.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        render()
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func chipChanged(_ seg: NSSegmentedControl) {
        filter = cats[seg.selectedSegment]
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
        allItems = filtered()
        rendered = 0
        guard !allItems.isEmpty else {
            list.addArrangedSubview(UI.label(text: "该分类暂无最新消息", color: .secondaryLabelColor))
            return
        }
        appendBatch()
    }

    private func appendBatch() {
        let end = min(rendered + batch, allItems.count)
        batch = min(batch + 10, 48)
        while rendered < end {
            let n = allItems[rendered]
            list.addFullWidth(NewsCardView(news: n, hero: rendered == 0) { self.onOpen(n) })
            rendered += 1
        }
    }

    /// 滚动到接近底部时补一批
    func growIfNeeded() -> Bool {
        guard rendered < allItems.count else { return false }
        appendBatch()
        return true
    }

    private func notifyHost() {
        (enclosingScrollView?.superview as? SportPanelHost)?.panelContentChanged()
    }
}

// MARK: - 赛程面板（足/篮/U）

final class SchedulePanel: NSView {
    private let nav: String
    private let onOpen: (Match) -> Void
    private let root = NSStackView()
    private let list = NSStackView()
    private var squadKey: String?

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
        list.spacing = 12
        root.addArrangedSubview(list)
        list.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        render()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func render() {
        list.removeAllArrangedSubviews()
        let data = DataStore.shared.matches(for: nav)
        let (live, todo, done) = DataStore.shared.grouped(data)
        func addSection(_ title: String, _ items: [Match]) {
            guard !items.isEmpty else { return }
            let h = UI.label(text: "\(title)（\(items.count)）", font: .systemFont(ofSize: 14, weight: .semibold))
            list.addArrangedSubview(h)
            items.forEach { m in list.addFullWidth(ScheduleCardView(match: m) { self.onOpen(m) }) }
        }
        addSection("进行中", live)
        addSection("即将开始", todo)
        addSection("已完成", done)
        if live.isEmpty && todo.isEmpty && done.isEmpty {
            list.addArrangedSubview(UI.label(text: "暂无赛程数据", color: .secondaryLabelColor))
        }

        // 名单
        let keys = DataStore.shared.squadKeys(for: nav)
        let squads = keys.compactMap { DataStore.shared.squads[$0] }
        guard !squads.isEmpty else { return }
        squadKey = squadKey ?? keys.first { DataStore.shared.squads[$0] != nil }
        let sqBox = NSStackView(); sqBox.orientation = .vertical; sqBox.spacing = 10
        sqBox.addArrangedSubview(UI.label(text: "最新名单（\(squads.count) 队）", font: .systemFont(ofSize: 14, weight: .semibold)))
        if squads.count > 1 {
            let seg = NSSegmentedControl(labels: keys.compactMap { DataStore.shared.squads[$0]?.name.map { $0 + "名单" } }, trackingMode: .selectOne, target: self, action: #selector(squadChanged(_:)))
            seg.selectedSegment = keys.firstIndex(of: squadKey ?? "") ?? 0
            seg.segmentDistribution = .fillEqually
            sqBox.addArrangedSubview(seg)
        }
        if let key = squadKey, let sq = DataStore.shared.squads[key] {
            sqBox.addArrangedSubview(SquadView(squad: sq))
        }
        root.addArrangedSubview(sqBox)
        sqBox.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
    }

    @objc private func squadChanged(_ seg: NSSegmentedControl) {
        let keys = DataStore.shared.squadKeys(for: nav)
        squadKey = keys[seg.selectedSegment]
        root.removeAllArrangedSubviews()
        root.addArrangedSubview(list)
        list.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        render()
    }
}

// MARK: - 乒乓球面板

final class PpPanel: NSView {
    private let onOpen: (PpEvent) -> Void
    private var group = "wtt"
    private let list = NSStackView()
    private let groups: [(key: String, name: String)] = [("wtt", "WTT"), ("majors", "三大赛"), ("asianall", "世青赛、亚洲赛事")]

    init(onOpen: @escaping (PpEvent) -> Void) {
        self.onOpen = onOpen
        super.init(frame: .zero)
        let root = NSStackView()
        root.orientation = .vertical; root.alignment = .leading; root.spacing = 16
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor),
            root.trailingAnchor.constraint(equalTo: trailingAnchor),
            root.topAnchor.constraint(equalTo: topAnchor),
            root.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        let seg = NSSegmentedControl(labels: groups.map { $0.name }, trackingMode: .selectOne, target: self, action: #selector(groupChanged(_:)))
        seg.selectedSegment = 0
        seg.segmentDistribution = .fillEqually
        root.addArrangedSubview(seg)
        list.orientation = .vertical; list.alignment = .leading; list.spacing = 12
        root.addArrangedSubview(list)
        list.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        render()
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func groupChanged(_ seg: NSSegmentedControl) {
        group = groups[seg.selectedSegment].key
        render()
    }

    private func render() {
        list.removeAllArrangedSubviews()
        let items = DataStore.shared.ppEvents(group: group)
        let live = items.filter { $0.status == "live" || $0.status == "ongoing" }.sorted { ($0.start ?? "") < ($1.start ?? "") }
        let up = items.filter { $0.status != "done" && $0.status != "live" && $0.status != "ongoing" }.sorted { ($0.start ?? "") < ($1.start ?? "") }
        let done = items.filter { $0.status == "done" }.sorted { ($0.start ?? "") > ($1.start ?? "") }
        func add(_ title: String, _ arr: [PpEvent]) {
            guard !arr.isEmpty else { return }
            list.addArrangedSubview(UI.label(text: "\(title)（\(arr.count) 项）", font: .systemFont(ofSize: 14, weight: .semibold)))
            arr.forEach { e in list.addFullWidth(PpCardView(pp: e) { self.onOpen(e) }) }
        }
        add("进行中", live); add("即将开始", up); add("已完成", done)
        if live.isEmpty && up.isEmpty && done.isEmpty {
            list.addArrangedSubview(UI.label(text: "该分组暂无赛事", color: .secondaryLabelColor))
        }
    }
}

// MARK: - 排名面板

final class RankPanel: NSView {
    private let onOpen: (PpEvent) -> Void
    private var ppKey: String = "ms"

    init(onOpen: @escaping (PpEvent) -> Void) {
        self.onOpen = onOpen
        super.init(frame: .zero)
        let root = NSStackView()
        root.orientation = .vertical; root.alignment = .leading; root.spacing = 18
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor),
            root.trailingAnchor.constraint(equalTo: trailingAnchor),
            root.topAnchor.constraint(equalTo: topAnchor),
            root.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        root.addArrangedSubview(UI.label(text: "世界排名", font: .systemFont(ofSize: 16, weight: .semibold)))
        let grid = NSStackView()
        grid.distribution = .fillEqually
        DataStore.shared.ranks.forEach { grid.addArrangedSubview(RankCardView(rank: $0)) }
        root.addArrangedSubview(grid)
        grid.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        // ITTF 排名
        let pp = DataStore.shared.ppRankEvents
        guard !pp.isEmpty else { return }
        let ppBox = NSStackView(); ppBox.orientation = .vertical; ppBox.spacing = 12
        ppBox.alignment = .leading
        let head = UI.label(text: "中国乒乓球队 · ITTF 排名", font: .systemFont(ofSize: 16, weight: .semibold))
        let hint = UI.label(text: DataStore.shared.ppRankAsof, font: .systemFont(ofSize: 11), color: .secondaryLabelColor)
        ppBox.addArrangedSubview(head); ppBox.addArrangedSubview(hint)
        let seg = NSSegmentedControl(labels: pp.map { $0.name ?? "" }, trackingMode: .selectOne, target: self, action: #selector(ppChanged(_:)))
        seg.selectedSegment = 0
        seg.segmentDistribution = .fillEqually
        ppBox.addArrangedSubview(seg)
        let panel = NSStackView(); panel.orientation = .vertical; panel.alignment = .leading; panel.spacing = 8
        ppBox.addArrangedSubview(panel)
        panel.widthAnchor.constraint(equalTo: ppBox.widthAnchor).isActive = true
        root.addArrangedSubview(ppBox)
        ppBox.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        renderPp(panel)
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func ppChanged(_ seg: NSSegmentedControl) {
        ppKey = DataStore.shared.ppRankEvents[seg.selectedSegment].key ?? "ms"
        if let panel = arrangedSubviews(of: NSStackView.self).first(where: { $0.arrangedSubviews.count >= 2 }) {
            panel.removeAllArrangedSubviews()
            renderPp(panel)
        }
    }

    private func renderPp(_ panel: NSStackView) {
        panel.removeAllArrangedSubviews()
        guard let ev = DataStore.shared.ppRankEvents.first(where: { $0.key == ppKey }) else { return }
        if let note = ev.note { panel.addArrangedSubview(UI.label(text: note, font: .systemFont(ofSize: 11), color: .secondaryLabelColor, lines: 2)) }
        ev.list?.forEach { e in
            let row = NSStackView(); row.spacing = 12
            let num = UI.label(text: "\(e.r ?? 0)", font: .systemFont(ofSize: 12, weight: .semibold), alignment: .center)
            num.widthAnchor.constraint(equalToConstant: 28).isActive = true
            let nameCol = NSStackView(); nameCol.orientation = .vertical
            nameCol.addArrangedSubview(UI.label(text: (e.cn ?? "") + (e.f == "cn" ? " ★" : ""), font: .systemFont(ofSize: 12.5, weight: .semibold)))
            nameCol.addArrangedSubview(UI.label(text: (e.en ?? "") + " · " + (e.asName ?? ""), font: .systemFont(ofSize: 11), color: .secondaryLabelColor))
            let pts = UI.label(text: e.pts.map { "\($0)" } ?? "待核实", font: .systemFont(ofSize: 12, weight: .semibold), alignment: .right)
            pts.widthAnchor.constraint(equalToConstant: 60).isActive = true
            nameCol.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
            row.addArrangedSubview(num); row.addArrangedSubview(nameCol); row.addArrangedSubview(pts)
            panel.addFullWidth(row)
        }
    }

    private func arrangedSubviews<T: NSView>(of type: T.Type) -> [T] {
        func walk(_ v: NSView) -> [T] {
            var out: [T] = []
            if let t = v as? T { out.append(t) }
            v.subviews.forEach { out.append(contentsOf: walk($0)) }
            return out
        }
        return walk(self)
    }
}
