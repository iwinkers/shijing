import AppKit

/// 圆角 + 虚线描边的日历容器（对齐用户给的参考样式）
final class CalendarCardView: NSView {
    private let border = CAShapeLayer()
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 20
        layer?.masksToBounds = false
        layer?.backgroundColor = NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return dark ? NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.075)
                           : NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.92)
        }.cgColor
        border.fillColor = nil
        border.lineWidth = 1
        border.lineDashPattern = [5, 4]
        border.strokeColor = NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return dark ? NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.16)
                           : NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.10)
        }.cgColor
        layer?.addSublayer(border)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        border.frame = bounds
        border.path = CGPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                             cornerWidth: 20, cornerHeight: 20, transform: nil)
    }
}

final class CalendarPanel: NSView {
    private let onOpenMatch: (Match) -> Void
    private let onOpenPp: (PpEvent) -> Void
    private var calY = 2026
    private var calM = 9 // 0-based
    private var selDay: String?
    private let grid = NSStackView()
    private let list = NSStackView()
    private let monthLabel = NSTextField(labelWithString: "")
    private let yearButton = NSButton(title: "", target: nil, action: nil)
    /// 「当日赛事」标题，随选中日期改写
    private let listHeaderLabel = NSTextField(labelWithString: "当日赛事")
    private let card = CalendarCardView()
    /// 内容高度变了（换日期/翻月）通知宿主重算面板高度
    var onContentChanged: (() -> Void)?

    init(onOpenMatch: @escaping (Match) -> Void, onOpenPp: @escaping (PpEvent) -> Void) {
        self.onOpenMatch = onOpenMatch
        self.onOpenPp = onOpenPp
        super.init(frame: .zero)
        // 进页面就落在今天所在月份，并自动选中本月离今天最近的一天有赛事的日期
        let todayKey = DateFormatter.short.string(from: Date())
        let thisMonthDays = DataStore.shared.eventDays.filter { $0.hasPrefix(String(todayKey.prefix(7))) }
        if let pick = autoSelectDay(in: thisMonthDays) ?? autoSelectDay(in: DataStore.shared.eventDays) {
            selDay = pick
            if let d = DateFormatter.short.date(from: pick) {
                let c = Calendar.current.dateComponents([.year, .month], from: d)
                calY = c.year ?? calY; calM = (c.month ?? 1) - 1
            }
        } else {
            selDay = todayKey
            let c = Calendar.current.dateComponents([.year, .month], from: Date())
            calY = c.year ?? calY; calM = (c.month ?? 1) - 1
        }

        let root = NSStackView()
        root.orientation = .vertical; root.spacing = 16; root.alignment = .leading
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor),
            root.trailingAnchor.constraint(equalTo: trailingAnchor),
            root.topAnchor.constraint(equalTo: topAnchor),
            root.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        // MARK: 日历卡片（月份头 + 星期头 + 日期网格）
        card.translatesAutoresizingMaskIntoConstraints = false
        let holder = NSView()
        holder.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(card)
        let cardWidth = card.widthAnchor.constraint(equalToConstant: 460)
        cardWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: holder.centerXAnchor),
            card.topAnchor.constraint(equalTo: holder.topAnchor),
            card.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            card.leadingAnchor.constraint(greaterThanOrEqualTo: holder.leadingAnchor),
            card.trailingAnchor.constraint(lessThanOrEqualTo: holder.trailingAnchor),
            cardWidth,
        ])
        root.addArrangedSubview(holder)
        holder.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        let inner = NSStackView()
        inner.orientation = .vertical; inner.spacing = 6; inner.alignment = .leading
        inner.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            inner.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),
            inner.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            inner.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
        ])

        // 月份头：‹ 12月 › …… 2026年
        let head = NSStackView(); head.orientation = .horizontal; head.spacing = 6
        head.translatesAutoresizingMaskIntoConstraints = false
        let prev = NSButton(title: "", target: self, action: #selector(prevMonth))
        let next = NSButton(title: "", target: self, action: #selector(nextMonth))
        for b in [prev, next] {
            b.image = NSImage(systemSymbolName: b === prev ? "chevron.left" : "chevron.right",
                              accessibilityDescription: nil)
            b.bezelStyle = .inline
            b.isBordered = false
            b.contentTintColor = .secondaryLabelColor
            b.imagePosition = .imageOnly
            b.translatesAutoresizingMaskIntoConstraints = false
            b.widthAnchor.constraint(equalToConstant: 20).isActive = true
            b.heightAnchor.constraint(equalToConstant: 20).isActive = true
        }
        monthLabel.font = .systemFont(ofSize: 18, weight: .semibold)
        monthLabel.textColor = Theme.accentNS
        monthLabel.isBezeled = false; monthLabel.drawsBackground = false
        yearButton.isBordered = false
        yearButton.bezelStyle = .inline
        yearButton.font = .systemFont(ofSize: 17, weight: .semibold)
        yearButton.contentTintColor = NSColor.labelColor.withAlphaComponent(0.78)
        yearButton.target = self
        yearButton.action = #selector(jumpToday)
        yearButton.toolTip = "回到今天"
        let headSpacer = NSView()
        headSpacer.translatesAutoresizingMaskIntoConstraints = false
        head.addArrangedSubview(prev)
        head.addArrangedSubview(monthLabel)
        head.addArrangedSubview(next)
        head.addArrangedSubview(headSpacer)
        head.addArrangedSubview(yearButton)
        inner.addArrangedSubview(head)
        head.widthAnchor.constraint(equalTo: inner.widthAnchor).isActive = true
        NSLayoutConstraint.activate([
            head.leadingAnchor.constraint(equalTo: inner.leadingAnchor),
            head.trailingAnchor.constraint(equalTo: inner.trailingAnchor),
            headSpacer.widthAnchor.constraint(greaterThanOrEqualToConstant: 8),
        ])

        // 星期头（周日起始，与参考图一致）
        let weekRow = NSStackView(); weekRow.distribution = .fillEqually
        weekRow.translatesAutoresizingMaskIntoConstraints = false
        ["日", "一", "二", "三", "四", "五", "六"].forEach {
            weekRow.addArrangedSubview(UI.label(text: $0, font: .systemFont(ofSize: 13, weight: .medium),
                                                color: .secondaryLabelColor, alignment: .center))
        }
        inner.addArrangedSubview(weekRow)
        weekRow.widthAnchor.constraint(equalTo: inner.widthAnchor).isActive = true
        weekRow.heightAnchor.constraint(equalToConstant: 20).isActive = true

        grid.orientation = .vertical
        grid.spacing = 2
        grid.translatesAutoresizingMaskIntoConstraints = false
        inner.addArrangedSubview(grid)
        grid.widthAnchor.constraint(equalTo: inner.widthAnchor).isActive = true

        // MARK: 当日赛事列表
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

        renderGrid()
        renderList()
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - 选中逻辑

    private func autoSelectDay(in days: Set<String>) -> String? {
        guard !days.isEmpty else { return nil }
        let fmt = DateFormatter.short
        let today = Calendar.current.startOfDay(for: Date())
        let todayKey = fmt.string(from: Date())
        if days.contains(todayKey) { return todayKey }
        return days.compactMap { d in fmt.date(from: d).map { (d, abs($0.timeIntervalSince(today))) } }
            .min(by: { $0.1 < $1.1 })?.0
    }

    private func nearestEventDay() -> String? {
        autoSelectDay(in: DataStore.shared.eventDays)
    }

    @objc private func jumpToday() {
        let comp = Calendar.current.dateComponents([.year, .month], from: Date())
        calY = comp.year ?? calY; calM = (comp.month ?? 1) - 1
        let todayKey = DateFormatter.short.string(from: Date())
        selDay = DataStore.shared.hasEvents(on: todayKey) ? todayKey : autoSelectDay(in: DataStore.shared.eventDays)
        renderGrid(); renderList(); onContentChanged?()
    }

    private func key(_ y: Int, _ m: Int, _ d: Int) -> String {
        String(format: "%04d-%02d-%02d", y, m + 1, d)
    }

    @objc private func prevMonth() {
        calM -= 1; if calM < 0 { calM = 11; calY -= 1 }
        renderGrid(); renderList(); onContentChanged?()
    }
    @objc private func nextMonth() {
        calM += 1; if calM > 11 { calM = 0; calY += 1 }
        renderGrid(); renderList(); onContentChanged?()
    }

    // MARK: - 网格

    /// 当天有哪几类赛事：足球蓝、篮球橙、乒乓球用各自的赛事主色（缺省紫）
    private func dotColors(on day: String) -> [NSColor] {
        var colors: [NSColor] = []
        for m in DataStore.shared.matches(on: day) {
            let c: NSColor
            switch m.cat {
            case "basketball": c = NSColor(srgbRed: 1.00, green: 0.62, blue: 0.08, alpha: 1)
            default:           c = NSColor(srgbRed: 0.16, green: 0.52, blue: 1.00, alpha: 1)
            }
            if !colors.contains(where: { $0.hexString == c.hexString }) { colors.append(c) }
        }
        for e in DataStore.shared.ppEvents(on: day) {
            let c = PpAccent.color(e.acc) ?? NSColor(srgbRed: 0.71, green: 0.36, blue: 0.95, alpha: 1)
            if !colors.contains(where: { $0.hexString == c.hexString }) { colors.append(c) }
        }
        return Array(colors.prefix(3))
    }

    private func renderGrid() {
        grid.removeAllArrangedSubviews()
        monthLabel.stringValue = "\(calM + 1)月"
        yearButton.title = "\(calY)年"
        let first = DateComponents(year: calY, month: calM + 1, day: 1)
        let weekday = Calendar.current.component(.weekday, from: Calendar.current.date(from: first) ?? Date()) // 1=周日
        let lead = weekday - 1 // 周日起始
        let days = Calendar.current.range(of: .day, in: .month, for: Calendar.current.date(from: first) ?? Date())?.count ?? 30
        let todayKey = DateFormatter.short.string(from: Date())

        var cells: [NSView] = []
        for _ in 0..<lead { cells.append(NSView()) }
        for d in 1...days {
            let k = key(calY, calM, d)
            let isSel = k == selDay
            let isToday = k == todayKey
            let dots = dotColors(on: k)

            let cell = NSView()
            cell.translatesAutoresizingMaskIntoConstraints = false

            // 日期数字（今天/选中日叠在实底圆形上）
            let btn = NSButton(title: "\(d)", target: self, action: #selector(dayTapped(_:)))
            btn.identifier = NSUserInterfaceItemIdentifier(k)
            btn.bezelStyle = .inline
            btn.isBordered = false
            btn.focusRingType = .none
            btn.font = .systemFont(ofSize: 19, weight: (isSel || isToday) ? .semibold : .medium)
            btn.contentTintColor = (isSel || isToday) ? .white
                : (DataStore.shared.hasEvents(on: k) ? .labelColor : NSColor.labelColor.withAlphaComponent(0.62))
            btn.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(btn)
            NSLayoutConstraint.activate([
                btn.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
                btn.centerYAnchor.constraint(equalTo: cell.centerYAnchor, constant: -7),
                btn.heightAnchor.constraint(equalToConstant: 26),
            ])

            if isSel || isToday {
                let circle = NSView()
                circle.wantsLayer = true
                // 今天（非选中）：珊瑚橙实底；选中：主题色实底
                circle.layer?.backgroundColor = (isSel ? NSColor.controlAccentColor
                                                        : NSColor(srgbRed: 1.00, green: 0.38, blue: 0.33, alpha: 1)).cgColor
                circle.layer?.cornerRadius = 17
                circle.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(circle, positioned: .below, relativeTo: btn)
                NSLayoutConstraint.activate([
                    circle.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
                    circle.centerYAnchor.constraint(equalTo: cell.centerYAnchor, constant: -7),
                    circle.widthAnchor.constraint(equalToConstant: 34),
                    circle.heightAnchor.constraint(equalToConstant: 34),
                ])
            }

            // 赛事圆点：最多 3 个，按足球/篮球/乒乓球的分类上色
            if !dots.isEmpty {
                let dotRow = NSStackView()
                dotRow.orientation = .horizontal
                dotRow.spacing = 3
                dotRow.translatesAutoresizingMaskIntoConstraints = false
                for c in dots {
                    let dot = NSView()
                    dot.wantsLayer = true
                    dot.layer?.backgroundColor = c.cgColor
                    dot.layer?.cornerRadius = 3
                    dot.translatesAutoresizingMaskIntoConstraints = false
                    dot.widthAnchor.constraint(equalToConstant: 6).isActive = true
                    dot.heightAnchor.constraint(equalToConstant: 6).isActive = true
                    dotRow.addArrangedSubview(dot)
                }
                cell.addSubview(dotRow)
                NSLayoutConstraint.activate([
                    dotRow.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
                    dotRow.bottomAnchor.constraint(equalTo: cell.bottomAnchor, constant: -8),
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
        row.spacing = 0
        rowViews.forEach { row.addArrangedSubview($0) }
        row.translatesAutoresizingMaskIntoConstraints = false
        grid.addArrangedSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: grid.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: grid.trailingAnchor),
            row.heightAnchor.constraint(equalToConstant: 54),
        ])
    }

    @objc private func dayTapped(_ btn: NSButton) {
        guard let k = btn.identifier?.rawValue else { return }
        selDay = (selDay == k) ? nil : k
        renderGrid(); renderList(); onContentChanged?()
    }

    // MARK: - 当日赛事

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
        pps.forEach { e in rows.append(PpScheduleCardView(pp: e, group: "") { self.onOpenPp(e) }) }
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

private extension NSColor {
    /// 用于按色去重（同类赛事只画一个点）
    var hexString: String {
        guard let c = usingColorSpace(.sRGB) else { return "\(self)" }
        return String(format: "%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}
