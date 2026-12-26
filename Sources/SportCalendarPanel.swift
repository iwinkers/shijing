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
    /// 「当日赛事」标题，随选中日期改写
    private let listHeaderLabel = NSTextField(labelWithString: "当日赛事")

    init(onOpenMatch: @escaping (Match) -> Void, onOpenPp: @escaping (PpEvent) -> Void) {
        self.onOpenMatch = onOpenMatch
        self.onOpenPp = onOpenPp
        super.init(frame: .zero)
        // 进页面就落在今天所在月份，并自动选中本月离今天最近的一天有赛事的日期，
        // 不要停在空白的「选择日期查看当日赛事」；本月一场都没有时才跳到最近有赛事的月份
        let todayKey = DateFormatter.short.string(from: Date())
        let thisMonthDays = DataStore.shared.eventDays.filter { $0.hasPrefix(String(todayKey.prefix(7))) }
        if let pick = autoSelectDay(in: thisMonthDays) ?? autoSelectDay(in: DataStore.shared.eventDays) {
            selDay = pick
            if let d = DateFormatter.short.date(from: pick) {
                let c = Calendar.current.dateComponents([.year, .month], from: d)
                calY = c.year ?? calY; calM = (c.month ?? calM + 1) - 1
            }
        } else {
            selDay = todayKey
            let c = Calendar.current.dateComponents([.year, .month], from: Date())
            calY = c.year ?? calY; calM = (c.month ?? calM + 1) - 1
        }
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
        let today = NSButton(title: "今天", target: self, action: #selector(jumpToday))
        today.bezelStyle = .rounded
        today.controlSize = .small
        let spacer = NSView()
        head.addArrangedSubview(prev); head.addArrangedSubview(titleLabel); head.addArrangedSubview(spacer)
        head.addArrangedSubview(today); head.addArrangedSubview(next)
        root.addArrangedSubview(head)

        // 星期头（周一起始）
        let weekRow = NSStackView(); weekRow.distribution = .fillEqually
        ["周一","周二","周三","周四","周五","周六","周日"].forEach {
            weekRow.addArrangedSubview(UI.label(text: $0, font: .systemFont(ofSize: 12.5, weight: .medium),
                                               color: .secondaryLabelColor, alignment: .center))
        }
        root.addArrangedSubview(weekRow)

        grid.orientation = .vertical
        grid.spacing = 8
        root.addArrangedSubview(grid)

        list.orientation = .vertical; list.spacing = 0; list.alignment = .leading
        listHeaderLabel.font = SportStyle.section
        listHeaderLabel.textColor = .secondaryLabelColor
        listHeaderLabel.isBezeled = false
        listHeaderLabel.drawsBackground = false
        let headerHolder = NSView()
        listHeaderLabel.translatesAutoresizingMaskIntoConstraints = false
        headerHolder.addSubview(listHeaderLabel)
        NSLayoutConstraint.activate([
            listHeaderLabel.leadingAnchor.constraint(equalTo: headerHolder.leadingAnchor, constant: SportStyle.inset),
            listHeaderLabel.trailingAnchor.constraint(lessThanOrEqualTo: headerHolder.trailingAnchor, constant: -SportStyle.inset),
            listHeaderLabel.topAnchor.constraint(equalTo: headerHolder.topAnchor, constant: 10),
            listHeaderLabel.bottomAnchor.constraint(equalTo: headerHolder.bottomAnchor, constant: -2),
        ])
        root.addArrangedSubview(headerHolder)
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

    /// 从给定日期集合里挑离今天最近的一天（今天有赛事就直接今天）
    private func autoSelectDay(in days: Set<String>) -> String? {
        guard !days.isEmpty else { return nil }
        let fmt = DateFormatter.short
        let today = Calendar.current.startOfDay(for: Date())
        let todayKey = fmt.string(from: Date())
        if days.contains(todayKey) { return todayKey }
        return days.compactMap { d in fmt.date(from: d).map { (d, abs($0.timeIntervalSince(today))) } }
            .min(by: { $0.1 < $1.1 })?.0
    }

    /// 数据里离今天最近的一场（用于「当日暂无赛事」时给个去处）
    private func nearestEventDay() -> String? {
        autoSelectDay(in: DataStore.shared.eventDays)
    }

    @objc private func jumpToday() {
        let comp = Calendar.current.dateComponents([.year, .month], from: Date())
        calY = comp.year ?? calY; calM = (comp.month ?? 1) - 1
        let todayKey = DateFormatter.short.string(from: Date())
        selDay = DataStore.shared.hasEvents(on: todayKey) ? todayKey : autoSelectDay(in: DataStore.shared.eventDays)
        renderGrid(); renderList()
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
            btn.isBordered = false
            let isSel = k == selDay
            let isToday = k == todayKey
            // 深色下把日期数字放大、并且不用「禁用态」置灰：
            // 禁用会让标题灰到几乎读不出来，这里改成照样可点（点开显示「当日暂无赛事」）
            btn.font = .systemFont(ofSize: 15, weight: (isSel || isToday) ? .semibold : .regular)
            btn.contentTintColor = isSel ? .white : (has || isToday ? .labelColor : .secondaryLabelColor)
            btn.isEnabled = true
            let cell = NSView()
            // 选中日：主题色实底胶囊 + 白字，深色模式下一眼可辨
            if isSel {
                let pill = NSView()
                pill.wantsLayer = true
                pill.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.92).cgColor
                pill.layer?.cornerRadius = 9
                pill.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(pill)
                NSLayoutConstraint.activate([
                    pill.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
                    pill.centerYAnchor.constraint(equalTo: cell.centerYAnchor, constant: -3),
                    pill.widthAnchor.constraint(equalToConstant: 32),
                    pill.heightAnchor.constraint(equalToConstant: 27),
                ])
            } else if isToday {
                // 今天没被选中时补一圈细描边，仍然看得出是哪天
                let ring = NSView()
                ring.wantsLayer = true
                ring.layer?.cornerRadius = 9
                ring.layer?.borderWidth = 1
                ring.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.55).cgColor
                ring.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(ring)
                NSLayoutConstraint.activate([
                    ring.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
                    ring.centerYAnchor.constraint(equalTo: cell.centerYAnchor, constant: -3),
                    ring.widthAnchor.constraint(equalToConstant: 32),
                    ring.heightAnchor.constraint(equalToConstant: 27),
                ])
            }
            cell.addSubview(btn)
            btn.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                btn.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
                btn.centerYAnchor.constraint(equalTo: cell.centerYAnchor, constant: -3),
                btn.heightAnchor.constraint(equalToConstant: 30),
            ])
            // 有赛事的日子画一个小圆点，翻月时一眼看出哪天有内容
            if has {
                let dot = NSView()
                dot.wantsLayer = true
                dot.layer?.backgroundColor = (isSel ? NSColor.white.withAlphaComponent(0.85)
                                                    : NSColor.secondaryLabelColor.withAlphaComponent(0.8)).cgColor
                dot.layer?.cornerRadius = 3
                dot.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(dot)
                NSLayoutConstraint.activate([
                    dot.widthAnchor.constraint(equalToConstant: 6),
                    dot.heightAnchor.constraint(equalToConstant: 6),
                    dot.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
                    dot.bottomAnchor.constraint(equalTo: cell.bottomAnchor, constant: -5),
                ])
            }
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
            row.heightAnchor.constraint(equalToConstant: 52),
        ])
    }

    @objc private func dayTapped(_ btn: NSButton) {
        guard let k = btn.identifier?.rawValue else { return }
        selDay = (selDay == k) ? nil : k
        renderGrid(); renderList()
    }

    private func renderList() {
        list.removeAllArrangedSubviews()
        listHeaderLabel.stringValue = selDay.map { "\(SportList.dayTitle($0)) · 当日赛事" } ?? "当日赛事"
        guard let day = selDay else {
            list.addArrangedSubview(UI.label(text: "选择日期查看当日赛事", color: .secondaryLabelColor))
            return
        }
        let ms = DataStore.shared.matches(on: day)
        let pps = DataStore.shared.ppEvents(on: day)
        guard !ms.isEmpty || !pps.isEmpty else {
            let hint: String
            if let near = nearestEventDay(), near != day {
                hint = "当日暂无赛事 · 最近一场在 \(SportList.dayTitle(near))"
            } else {
                hint = "当日暂无赛事"
            }
            list.addArrangedSubview(UI.label(text: hint, color: .secondaryLabelColor))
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
