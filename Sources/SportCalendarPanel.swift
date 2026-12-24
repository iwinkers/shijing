import AppKit

final class CalendarPanel: NSView {
    private let onOpenMatch: (Match) -> Void
    private let onOpenPp: (PpEvent) -> Void
    private var calY = 2026
    private var calM = 9 // 0-based
    private var selDay: String?
    private let grid = NSStackView()
    private let list = NSStackView()
    private let titleLabel = NSTextField(labelWithString: "")

    init(onOpenMatch: @escaping (Match) -> Void, onOpenPp: @escaping (PpEvent) -> Void) {
        self.onOpenMatch = onOpenMatch
        self.onOpenPp = onOpenPp
        super.init(frame: .zero)
        jumpToNearest()
        let root = NSStackView()
        root.orientation = .vertical; root.spacing = 14; root.alignment = .leading
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor),
            root.trailingAnchor.constraint(equalTo: trailingAnchor),
            root.topAnchor.constraint(equalTo: topAnchor),
            root.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        // 日历头
        let head = NSStackView(); head.spacing = 10
        let prev = NSButton(title: "‹", target: self, action: #selector(prevMonth))
        prev.bezelStyle = .rounded
        let next = NSButton(title: "›", target: self, action: #selector(nextMonth))
        next.bezelStyle = .rounded
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.isBezeled = false; titleLabel.drawsBackground = false
        let spacer = NSView()
        head.addArrangedSubview(prev); head.addArrangedSubview(titleLabel); head.addArrangedSubview(spacer); head.addArrangedSubview(next)
        root.addArrangedSubview(head)

        // 星期头（周一起始）
        let weekRow = NSStackView(); weekRow.distribution = .fillEqually
        ["周一","周二","周三","周四","周五","周六","周日"].forEach {
            weekRow.addArrangedSubview(UI.label(text: $0, font: .systemFont(ofSize: 11), color: .secondaryLabelColor, alignment: .center))
        }
        root.addArrangedSubview(weekRow)

        grid.orientation = .vertical
        grid.spacing = 6
        root.addArrangedSubview(grid)

        list.orientation = .vertical; list.spacing = 0; list.alignment = .leading
        root.addArrangedSubview(SportList.sectionHeader("当日赛事"))
        root.addArrangedSubview(list)
        list.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        NSLayoutConstraint.activate([
            head.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            head.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            weekRow.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            weekRow.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            grid.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: root.trailingAnchor),
        ])

        renderGrid()
        renderList()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func jumpToNearest() {
        let all = DataStore.shared.matches
        guard let today = Calendar.current.date(bySettingHour: 0, minute: 0, second: 0, of: Date()) else { return }
        var nearest: Match? = nil
        var best = Double.greatestFiniteMagnitude
        for m in all {
            guard let d = DateFormatter.short.date(from: m.date ?? "") else { continue }
            let diff = abs(d.timeIntervalSince(today))
            if diff < best { best = diff; nearest = m }
        }
        if let n = nearest, let d = DateFormatter.short.date(from: n.date ?? "") {
            let c = Calendar.current.dateComponents([.year, .month], from: d)
            calY = c.year ?? 2026; calM = (c.month ?? 1) - 1
        }
    }

    private func key(_ y: Int, _ m: Int, _ d: Int) -> String {
        String(format: "%04d-%02d-%02d", y, m + 1, d)
    }

    @objc private func prevMonth() {
        calM -= 1; if calM < 0 { calM = 11; calY -= 1 }
        renderGrid(); renderList()
    }
    @objc private func nextMonth() {
        calM += 1; if calM > 11 { calM = 0; calY += 1 }
        renderGrid(); renderList()
    }

    private func renderGrid() {
        grid.removeAllArrangedSubviews()
        titleLabel.stringValue = "\(calY)年\(calM + 1)月"
        let first = DateComponents(year: calY, month: calM + 1, day: 1)
        let weekday = Calendar.current.component(.weekday, from: Calendar.current.date(from: first) ?? Date()) // 1=周日
        let lead = (weekday + 6) % 7 // 周一起始
        let days = Calendar.current.range(of: .day, in: .month, for: Calendar.current.date(from: first) ?? Date())?.count ?? 30
        let todayKey = DateFormatter.short.string(from: Date())

        var cells: [NSView] = []
        for _ in 0..<lead { cells.append(NSView()) }
        for d in 1...days {
            let k = key(calY, calM, d)
            let has = DataStore.shared.hasEvents(on: k)
            let btn = NSButton(title: "\(d)", target: self, action: #selector(dayTapped(_:)))
            btn.identifier = NSUserInterfaceItemIdentifier(k)
            btn.bezelStyle = .regularSquare
            btn.isBordered = k == selDay
            btn.font = .systemFont(ofSize: 12, weight: k == todayKey ? .bold : .regular)
            btn.contentTintColor = has ? .labelColor : .secondaryLabelColor
            if !has { btn.isEnabled = false }
            let cell = NSView()
            cell.addSubview(btn)
            btn.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                btn.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
                btn.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                btn.heightAnchor.constraint(equalToConstant: 30),
            ])
            cells.append(cell)
        }
        while cells.count % 7 != 0 { cells.append(NSView()) }

        var rowViews: [NSView] = []
        for c in cells {
            rowViews.append(c)
            if rowViews.count == 7 {
                addRow(rowViews)
                rowViews = []
            }
        }
    }

    private func addRow(_ rowViews: [NSView]) {
        let row = NSStackView()
        row.distribution = .fillEqually
        row.spacing = 6
        rowViews.forEach { row.addArrangedSubview($0) }
        row.translatesAutoresizingMaskIntoConstraints = false
        grid.addArrangedSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: grid.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: grid.trailingAnchor),
            row.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    @objc private func dayTapped(_ btn: NSButton) {
        guard let k = btn.identifier?.rawValue else { return }
        selDay = (selDay == k) ? nil : k
        renderGrid(); renderList()
    }

    private func renderList() {
        list.removeAllArrangedSubviews()
        guard let day = selDay else {
            list.addArrangedSubview(UI.label(text: "选择日期查看当日赛事", color: .secondaryLabelColor))
            return
        }
        let ms = DataStore.shared.matches(on: day)
        let pps = DataStore.shared.ppEvents(on: day)
        guard !ms.isEmpty || !pps.isEmpty else {
            list.addArrangedSubview(UI.label(text: "当日暂无赛事", color: .secondaryLabelColor))
            return
        }
        var rows: [NSView] = []
        ms.forEach { m in rows.append(ScheduleCardView(match: m) { self.onOpenMatch(m) }) }
        pps.forEach { e in rows.append(PpCardView(pp: e) { self.onOpenPp(e) }) }
        for (i, r) in rows.enumerated() {
            list.addFullWidth(r)
            if i < rows.count - 1 {
                let line = SportList.separator()
                list.addArrangedSubview(line)
                line.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
            }
        }
    }
}
