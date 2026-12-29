import AppKit

// 体育各栏目的行样式：统一走 SportRowView（标题 / 摘要 / 元信息），
// 与新闻栏目的列表排版一致，不再用圆角卡片。
// 例外是足/篮赛程：按网页版赛程页的卡片式排版（左侧日期块、赛事标签、
// 对阵双方、场馆与北京时间、右侧时间/状态、添加到日历）。

// MARK: - 日历导出

@MainActor
enum SportCal {
    /// 未开赛、且是足/篮联赛程，才值得加进日历
    static func canAdd(_ m: Match) -> Bool {
        guard m.res == "todo", m.cat == "football" || m.cat == "basketball",
              let t = m.time, !t.isEmpty, let d = m.date, !d.isEmpty else { return false }
        return !DataStore.isLive(m)
    }

    /// 生成 .ics 并用系统日历打开
    static func export(_ m: Match) {
        guard let date = m.date, let time = m.time else { return }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.timeZone = TimeZone(identifier: "Asia/Shanghai")
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
        guard let start = fmt.date(from: date + " " + time + ":00") else { return }
        let dur = (m.cat == "basketball") ? 150 : 120
        let end = start.addingTimeInterval(TimeInterval(dur * 60))
        let utc = TimeZone(identifier: "UTC")!
        let iso: (Date) -> String = { d in
            let g = Calendar(identifier: .gregorian).dateComponents(in: utc, from: d)
            return String(format: "%04d%02d%02dT%02d%02d%02dZ", g.year!, g.month!, g.day!, g.hour!, g.minute!, g.second!)
        }
        let esc: (String) -> String = {
            $0.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: ";", with: "\\;")
                .replacingOccurrences(of: ",", with: "\\,")
        }
        let summary = esc((m.title.map { $0 + "：" } ?? "") + DataStore.shared.flagged(m.team) + " vs " + DataStore.shared.flagged(m.opp))
        let ics = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Doubao//ChinaTeams//ZH", "CALSCALE:GREGORIAN", "METHOD:PUBLISH",
                   "BEGIN:VEVENT", "UID:match-\(date)-\(m.opp ?? "")-\(Int.random(in: 100000...999999))@doubao.app",
                   "DTSTAMP:\(iso(Date()))", "DTSTART:\(iso(start))", "DTEND:\(iso(end))",
                   "SUMMARY:\(summary)", "LOCATION:\(esc(m.venue ?? ""))", "DESCRIPTION:\(esc(m.note ?? ""))", "END:VEVENT", "END:VCALENDAR"].joined(separator: "\r\n")
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("中国之队赛程-\(date)-\(m.opp ?? "").ics")
        try? ics.data(using: .utf8)?.write(to: tmp)
        NSWorkspace.shared.open(tmp)
    }
}

// MARK: - 足篮球赛程（网页版卡片式排版）

final class ScheduleCardView: NSView {
    private let model: Match
    private var onClick: (() -> Void)?
    private var hovered = false { didSet { applyLook() } }
    private let card = NSView()
    /// 多行标签：折行宽度按真实显示宽动态设置，不沿用 UI.label 写死的 600pt（否则行高估偏、文字被裁）
    private var wrapLabels: [NSTextField] = []
    private weak var mainStack: NSStackView?
    private weak var rightStack: NSStackView?
    /// 中间文字列的显式宽度：手动列表按固定宽排布，直接按卡片宽减去左右固定列算出，
    /// 不依赖 NSStackView 的拉伸（多行标签 + 宽度相等约束下堆栈常只给固有窄宽）。
    private var textWidthConstraint: NSLayoutConstraint?
    private let dateColumnWidth: CGFloat = 54

    private static let cardRadius: CGFloat = 14

    private func applyLook() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let fill = dark ? NSColor.white.withAlphaComponent(hovered ? 0.10 : 0.055)
                            : (hovered ? NSColor(white: 0.96, alpha: 1) : .white)
            let border = dark ? NSColor.white.withAlphaComponent(hovered ? 0.16 : 0.10)
                              : NSColor.black.withAlphaComponent(0.09)
            card.layer?.cornerRadius = Self.cardRadius
            card.layer?.backgroundColor = fill.cgColor
            card.layer?.borderWidth = 1
            card.layer?.borderColor = border.cgColor
            card.layer?.shadowColor = NSColor.black.cgColor
            card.layer?.shadowOpacity = (dark || hovered) && hovered ? 0.22 : 0
            card.layer?.shadowRadius = hovered ? 10 : 0
            card.layer?.shadowOffset = CGSize(width: 0, height: -2)
        }
    }

    init(match: Match, onTap: @escaping () -> Void) {
        self.model = match
        super.init(frame: .zero)
        self.onClick = onTap
        wantsLayer = true

        card.wantsLayer = true
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.topAnchor.constraint(equalTo: topAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        let live = DataStore.isLive(match)
        let finished = !live && !(match.score ?? "").isEmpty && match.res != "todo"
        let status = live ? "进行中" : (match.res == "todo" ? "待赛" : DataStore.shared.resLabel[match.res ?? ""])

        // 左：日期块
        let (md, wk) = UI.splitDate(match.date)
        let dateBox = NSView()
        dateBox.wantsLayer = true
        dateBox.layer?.cornerRadius = 10
        dateBox.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.14).cgColor
        dateBox.translatesAutoresizingMaskIntoConstraints = false
        let dateStack = NSStackView()
        dateStack.orientation = .vertical
        dateStack.alignment = .centerX
        dateStack.spacing = 1
        dateStack.translatesAutoresizingMaskIntoConstraints = false
        let mdLabel = UI.label(text: md, font: .systemFont(ofSize: 17, weight: .semibold), color: .controlAccentColor, alignment: .center)
        let wkLabel = UI.label(text: wk, font: .systemFont(ofSize: 10.5), color: .secondaryLabelColor, alignment: .center)
        dateStack.addArrangedSubview(mdLabel)
        dateStack.addArrangedSubview(wkLabel)
        dateBox.addSubview(dateStack)
        NSLayoutConstraint.activate([
            dateBox.widthAnchor.constraint(equalToConstant: 54),
            dateBox.heightAnchor.constraint(equalToConstant: 54),
            dateStack.centerXAnchor.constraint(equalTo: dateBox.centerXAnchor),
            dateStack.centerYAnchor.constraint(equalTo: dateBox.centerYAnchor),
        ])

        // 中：标签行 / 对阵 / 场馆 / 北京时间
        let tagRow = NSStackView()
        tagRow.orientation = .horizontal
        tagRow.alignment = .centerY
        tagRow.spacing = 6
        let catText = DataStore.shared.catLabel[match.cat ?? ""] ?? ""
        if !catText.isEmpty {
            tagRow.addArrangedSubview(UI.badge(text: catText,
                                             color: .controlAccentColor,
                                             bg: NSColor.controlAccentColor.withAlphaComponent(0.16)))
        }
        let comp = UI.label(text: match.title, font: .systemFont(ofSize: 11.5), color: .secondaryLabelColor, lines: 1)
        tagRow.addArrangedSubview(comp)

        let side = (match.team ?? "").isEmpty
            ? ""
            : "\(DataStore.shared.flagged(match.team))  vs  \(DataStore.shared.flagged(match.opp))"
        let titleLabel = UI.label(text: side.isEmpty ? (match.opp ?? "") : side,
                                  font: .systemFont(ofSize: 15, weight: .semibold), lines: 0)
        let venueLabel = UI.label(text: match.venue, font: .systemFont(ofSize: 11.5), color: .secondaryLabelColor, lines: 0)
        // 卡片上不再铺长备注/战报：信息过长且会让卡片高度失控，完整内容点开详情查看

        let main = NSStackView()
        main.orientation = .vertical
        main.alignment = .leading
        main.spacing = 4
        main.addArrangedSubview(tagRow)
        main.addArrangedSubview(titleLabel)
        if !(match.venue ?? "").isEmpty { main.addArrangedSubview(venueLabel) }

        var calBtn: NSButton?
        if SportCal.canAdd(match) {
            let b = NSButton(title: " 添加到日历", target: self, action: #selector(tapCalendar))
            b.image = NSImage(systemSymbolName: "calendar", accessibilityDescription: nil)
            b.imagePosition = .imageLeading
            b.font = .systemFont(ofSize: 11.5)
            b.isBordered = false
            b.bezelStyle = .regularSquare
            b.focusRingType = .none
            b.contentTintColor = .controlAccentColor
            b.wantsLayer = true
            b.layer?.cornerRadius = 10
            b.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.13).cgColor
            b.translatesAutoresizingMaskIntoConstraints = false
            b.heightAnchor.constraint(equalToConstant: 22).isActive = true
            main.setCustomSpacing(8, after: main.arrangedSubviews.last!)
            main.addArrangedSubview(b)
            calBtn = b
        }

        // 右：时间 + 比分/状态
        let timeStack = NSStackView()
        timeStack.orientation = .vertical
        timeStack.alignment = .trailing
        timeStack.spacing = 2
        timeStack.translatesAutoresizingMaskIntoConstraints = false
        timeStack.setContentHuggingPriority(.required, for: .horizontal)
        timeStack.setContentCompressionResistancePriority(.required, for: .horizontal)
        let timeLabel = UI.label(text: match.time, font: .systemFont(ofSize: 16, weight: .semibold), alignment: .right)
        timeStack.addArrangedSubview(timeLabel)
        if finished, let score = match.score, !score.isEmpty {
            let win = (match.res == "win")
            let s = UI.label(text: score,
                             font: .systemFont(ofSize: 13, weight: .semibold),
                             color: win ? .systemGreen : (match.res == "loss" ? .systemRed : .secondaryLabelColor),
                             alignment: .right)
            timeStack.addArrangedSubview(s)
        }
        if let status, !status.isEmpty {
            let c: NSColor = live ? .systemRed : .secondaryLabelColor
            timeStack.addArrangedSubview(UI.label(text: status, font: .systemFont(ofSize: 11.5), color: c, alignment: .right))
        }

        // 三列用显式约束定位（不再依赖 NSStackView.fill 拉伸中间列）：
        // 日期块固定在左、时间/比分固定在右，中间文本列填满两者之间的全部宽度，
        // 避免多行备注只按固有窄宽折行、右侧空出一大块。
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)
        main.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(dateBox)
        row.addSubview(main)
        row.addSubview(timeStack)
        rightStack = timeStack
        main.setContentHuggingPriority(.defaultLow, for: .horizontal)
        main.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        for l in [titleLabel, venueLabel] {
            l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        wrapLabels = [titleLabel, venueLabel]
        mainStack = main
        // 标签钉到 main 宽：折行按可用宽（而非标签自身内容宽），标题不被错误折行、行高估准
        titleLabel.widthAnchor.constraint(equalTo: main.widthAnchor).isActive = true
        if !(match.venue ?? "").isEmpty { venueLabel.widthAnchor.constraint(equalTo: main.widthAnchor).isActive = true }

        // 文字列宽由 layout() 按卡片实际宽显式写入（初始给个保底值），
        // 不再用 trailing 链 + >=120：多行标签堆栈在 0 宽量高阶段会把该链打断并停在固有窄宽。
        let textWidth = main.widthAnchor.constraint(equalToConstant: 220)
        textWidth.priority = .required
        textWidth.isActive = true
        textWidthConstraint = textWidth

        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            row.topAnchor.constraint(equalTo: card.topAnchor, constant: 13),
            row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -13),

            dateBox.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            dateBox.topAnchor.constraint(equalTo: row.topAnchor),

            timeStack.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            timeStack.topAnchor.constraint(equalTo: row.topAnchor),

            main.leadingAnchor.constraint(equalTo: dateBox.trailingAnchor, constant: 14),
            main.topAnchor.constraint(equalTo: row.topAnchor),
            main.bottomAnchor.constraint(equalTo: row.bottomAnchor),
        ])
        // 与右栏保留间距（高优先级，极端窄宽下可让步，不与显式宽度硬冲突）
        let gap = main.trailingAnchor.constraint(lessThanOrEqualTo: timeStack.leadingAnchor, constant: -12)
        gap.priority = .defaultHigh
        gap.isActive = true
        calBtn?.leadingAnchor.constraint(equalTo: main.leadingAnchor).isActive = true

        applyLook()

        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyLook()
    }

    override func layout() {
        // 先按卡片真实宽度算出中间文字列宽并回写多行标签折行宽，再让系统解约束，
        // 保证量高与显示同宽、标题/场馆不会停在固有窄宽上提前换行。
        if bounds.width > 1, mainStack != nil {
            let rightW = rightStack?.fittingSize.width ?? 56
            let textW = max(120, bounds.width - 28 - dateColumnWidth - 14 - 12 - rightW)
            if abs((textWidthConstraint?.constant ?? 0) - textW) > 0.5 {
                textWidthConstraint?.constant = textW
            }
            for l in wrapLabels where abs(textW - l.preferredMaxLayoutWidth) > 0.5 {
                l.preferredMaxLayoutWidth = textW
                l.invalidateIntrinsicContentSize()
            }
        }
        super.layout()
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if bounds.contains(p) { onClick?() }
    }

    @objc private func tapCalendar() { SportCal.export(model) }
}

// MARK: - 最新消息

final class NewsCardView: SportRowView {
    init(news: News, hero: Bool, onTap: @escaping () -> Void) {
        let (shortTitle, rawRest) = SportText.splitTitle(news.title ?? "")
        // 摘要末尾的「（来源/来源）」与 meta 里的来源重复，去掉
        var rest = rawRest.trimmingCharacters(in: .whitespaces)
        if rest.hasSuffix("）"), let i = rest.lastIndex(of: "（") {
            let inner = rest[rest.index(after: i)..<rest.index(before: rest.endIndex)]
            if inner.contains("/") || inner.contains("·") { rest = String(rest[..<i]) }
        }
        let summary = SportText.clip(rest, hero ? 150 : 100)
        let meta = SportText.join(news.cat, UI.dateLabel(news.date), news.src)
        super.init(title: shortTitle, summary: summary, meta: meta,
                   imageURL: news.img,
                   imageSize: hero ? NSSize(width: 132, height: 90) : NSSize(width: 104, height: 70))
        onClick = onTap
    }
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - 乒乓球

final class PpCardView: SportRowView {
    init(pp: PpEvent, onTap: @escaping () -> Void) {
        let st = DataStore.ppStatus(pp)
        let start = UI.splitDate(pp.start).md
        let end = UI.splitDate(pp.end).md
        let range = start.isEmpty ? end : (end.isEmpty ? start : "\(start)–\(end)")
        let finals = (pp.finals ?? []).compactMap { $0.label }.joined(separator: "；")
        let summary = SportText.clip(SportText.join(pp.venue, pp.note, finals), 130)
        let meta = SportText.join("乒乓球", range, st.label)
        super.init(title: pp.name ?? "", summary: summary, meta: meta)
        onClick = onTap
    }
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - 乒乓球赛程卡（参照足/篮赛程卡：左日期块、中赛事信息、右状态与赛期）

/// 乒乓球数据里的 acc 是赛事配色（#RRGGBB），只当颜色用，不要当文字显示
enum PpAccent {
    static func color(_ hex: String?) -> NSColor? {
        guard let hex, hex.hasPrefix("#"), hex.count == 7 else { return nil }
        let body = String(hex.dropFirst())
        guard let v = UInt32(body, radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
                       green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255,
                       alpha: 1)
    }
}

final class PpScheduleCardView: NSView {
    private let model: PpEvent
    private var onClick: (() -> Void)?
    private var hovered = false { didSet { applyLook() } }
    private let card = NSView()
    /// 多行标签按真实显示宽折行（同赛程卡，避免沿用 600pt 导致行高估偏、文字被裁）
    private var wrapLabels: [NSTextField] = []
    private weak var mainStack: NSStackView?
    private weak var rightStack: NSStackView?
    private var textWidthConstraint: NSLayoutConstraint?
    private let dateColumnWidth: CGFloat = 58
    private static let cardRadius: CGFloat = 14

    private func applyLook() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let fill = dark ? NSColor.white.withAlphaComponent(hovered ? 0.10 : 0.055)
                            : (hovered ? NSColor(white: 0.96, alpha: 1) : .white)
            let border = dark ? NSColor.white.withAlphaComponent(hovered ? 0.16 : 0.10)
                              : NSColor.black.withAlphaComponent(0.09)
            card.layer?.cornerRadius = Self.cardRadius
            card.layer?.backgroundColor = fill.cgColor
            card.layer?.borderWidth = 1
            card.layer?.borderColor = border.cgColor
            card.layer?.shadowColor = NSColor.black.cgColor
            card.layer?.shadowOpacity = (dark || hovered) && hovered ? 0.22 : 0
            card.layer?.shadowRadius = hovered ? 10 : 0
            card.layer?.shadowOffset = CGSize(width: 0, height: -2)
        }
    }

    init(pp: PpEvent, group: String, onTap: @escaping () -> Void) {
        self.model = pp
        super.init(frame: .zero)
        self.onClick = onTap
        wantsLayer = true

        card.wantsLayer = true
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.topAnchor.constraint(equalTo: topAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        let st = DataStore.ppStatus(pp)
        let live = st.label == "进行中"
        // 赛事配色（WTT 各级别在网页版各有主色），用来做日期块和标签的底色
        let accent = PpAccent.color(pp.acc) ?? .controlAccentColor

        // 左：开赛日期块（跨天赛事再标一行「至 x/x」）
        let (md, wk) = UI.splitDate(pp.start)
        let (emd, _) = UI.splitDate(pp.end)
        let dateBox = NSView()
        dateBox.wantsLayer = true
        dateBox.layer?.cornerRadius = 10
        dateBox.layer?.backgroundColor = accent.withAlphaComponent(0.18).cgColor
        dateBox.translatesAutoresizingMaskIntoConstraints = false
        let dateStack = NSStackView()
        dateStack.orientation = .vertical
        dateStack.alignment = .centerX
        dateStack.spacing = 1
        dateStack.translatesAutoresizingMaskIntoConstraints = false
        dateStack.addArrangedSubview(UI.label(text: md, font: .systemFont(ofSize: 17, weight: .semibold), color: .labelColor, alignment: .center))
        dateStack.addArrangedSubview(UI.label(text: wk, font: .systemFont(ofSize: 10.5), color: .secondaryLabelColor, alignment: .center))
        if !emd.isEmpty, emd != md {
            dateStack.addArrangedSubview(UI.label(text: "至 " + emd, font: .systemFont(ofSize: 9.5), color: .tertiaryLabelColor, alignment: .center))
        }
        dateBox.addSubview(dateStack)
        NSLayoutConstraint.activate([
            dateBox.widthAnchor.constraint(equalToConstant: 58),
            dateBox.heightAnchor.constraint(greaterThanOrEqualToConstant: 54),
            dateStack.centerXAnchor.constraint(equalTo: dateBox.centerXAnchor),
            dateStack.centerYAnchor.constraint(equalTo: dateBox.centerYAnchor),
            dateStack.topAnchor.constraint(greaterThanOrEqualTo: dateBox.topAnchor, constant: 8),
            dateStack.bottomAnchor.constraint(lessThanOrEqualTo: dateBox.bottomAnchor, constant: -8),
        ])

        // 中：标签行 / 赛事名 / 场馆 / 备注 / 决赛
        let tagRow = NSStackView()
        tagRow.orientation = .horizontal
        tagRow.alignment = .centerY
        tagRow.spacing = 6
        tagRow.addArrangedSubview(UI.badge(text: "乒乓球",
                                          color: .labelColor,
                                          bg: accent.withAlphaComponent(0.22)))
        if !group.isEmpty {
            tagRow.addArrangedSubview(UI.label(text: group, font: .systemFont(ofSize: 11.5), color: .secondaryLabelColor, lines: 1))
        }

        let titleLabel = UI.label(text: pp.name ?? "", font: .systemFont(ofSize: 15, weight: .semibold), lines: 0)
        let venueLabel = UI.label(text: pp.venue, font: .systemFont(ofSize: 11.5), color: .secondaryLabelColor, lines: 0)
        // 与足/篮赛程卡一致：卡片不铺长备注，完整内容点开详情查看
        let finalsText = (pp.finals ?? []).compactMap { $0.label }.joined(separator: "；")
        let finalsLabel = UI.label(text: finalsText.isEmpty ? "" : "决赛：" + finalsText,
                                   font: .systemFont(ofSize: 11.5), color: .tertiaryLabelColor, lines: 0)

        let main = NSStackView()
        main.orientation = .vertical
        main.alignment = .leading
        main.spacing = 4
        main.addArrangedSubview(tagRow)
        main.addArrangedSubview(titleLabel)
        if !(pp.venue ?? "").isEmpty { main.addArrangedSubview(venueLabel) }
        if !finalsText.isEmpty { main.addArrangedSubview(finalsLabel) }

        // 右：状态 + 赛期
        let side = NSStackView()
        side.orientation = .vertical
        side.alignment = .trailing
        side.spacing = 2
        side.translatesAutoresizingMaskIntoConstraints = false
        side.setContentHuggingPriority(.required, for: .horizontal)
        side.setContentCompressionResistancePriority(.required, for: .horizontal)
        side.addArrangedSubview(UI.label(text: st.label,
                                        font: .systemFont(ofSize: 13, weight: .semibold),
                                        color: live ? .systemRed : .secondaryLabelColor,
                                        alignment: .right))
        let rangeText: String = {
            if md.isEmpty { return "" }
            return emd.isEmpty || emd == md ? md : "\(md) – \(emd)"
        }()
        if !rangeText.isEmpty {
            side.addArrangedSubview(UI.label(text: rangeText, font: .systemFont(ofSize: 11.5), color: .tertiaryLabelColor, alignment: .right))
        }

        // 与赛程卡一致：显式三列约束，中间文本列填满日期块与右侧赛期之间的宽度
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)
        main.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(dateBox)
        row.addSubview(main)
        row.addSubview(side)
        rightStack = side
        main.setContentHuggingPriority(.defaultLow, for: .horizontal)
        main.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        for l in [titleLabel, venueLabel, finalsLabel] {
            l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        wrapLabels = [titleLabel, venueLabel, finalsLabel]
        mainStack = main
        titleLabel.widthAnchor.constraint(equalTo: main.widthAnchor).isActive = true
        if !(pp.venue ?? "").isEmpty { venueLabel.widthAnchor.constraint(equalTo: main.widthAnchor).isActive = true }
        if !finalsText.isEmpty { finalsLabel.widthAnchor.constraint(equalTo: main.widthAnchor).isActive = true }

        let textWidth = main.widthAnchor.constraint(equalToConstant: 220)
        textWidth.isActive = true
        textWidthConstraint = textWidth

        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            row.topAnchor.constraint(equalTo: card.topAnchor, constant: 13),
            row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -13),

            dateBox.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            dateBox.topAnchor.constraint(equalTo: row.topAnchor),

            side.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            side.topAnchor.constraint(equalTo: row.topAnchor),

            main.leadingAnchor.constraint(equalTo: dateBox.trailingAnchor, constant: 14),
            main.topAnchor.constraint(equalTo: row.topAnchor),
            main.bottomAnchor.constraint(equalTo: row.bottomAnchor),
        ])
        let gap = main.trailingAnchor.constraint(lessThanOrEqualTo: side.leadingAnchor, constant: -12)
        gap.priority = .defaultHigh
        gap.isActive = true

        applyLook()
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyLook()
    }
    override func layout() {
        if bounds.width > 1, mainStack != nil {
            let rightW = rightStack?.fittingSize.width ?? 72
            let textW = max(120, bounds.width - 28 - dateColumnWidth - 14 - 12 - rightW)
            if abs((textWidthConstraint?.constant ?? 0) - textW) > 0.5 {
                textWidthConstraint?.constant = textW
            }
            for l in wrapLabels where abs(textW - l.preferredMaxLayoutWidth) > 0.5 {
                l.preferredMaxLayoutWidth = textW
                l.invalidateIntrinsicContentSize()
            }
        }
        super.layout()
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if bounds.contains(p) { onClick?() }
    }
}

// MARK: - 世界排名

final class RankCardView: SportRowView {
    init(rank: Rank) {
        let title = "\(DataStore.shared.flagged(rank.team)) · 世界第 \(rank.rank ?? 0) 位"
        let summary = SportText.clip(rank.note ?? "", 150)
        let sport: String? = rank.sport == "football" ? "足球" : (rank.sport == "basketball" ? "篮球" : nil)
        let meta = SportText.join(rank.org, sport, rank.upd.map { "更新 \($0)" })
        super.init(title: title, summary: summary, meta: meta)
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// 世界排名宫格卡：一块圆角卡里放「国家 · 名次 · 积分变化 · 来源更新」，
/// 和赛程卡同一套容器（14 圆角、浅色白底 / 深色半透白、1pt 描边、悬停微亮）
final class RankGridCardView: NSView {
    private let card = NSView()
    private var hovered = false { didSet { applyLook() } }
    private static let cardRadius: CGFloat = 14
    /// 说明文字标签：折行宽度要按卡片实际内容宽动态设置，不能沿用 UI.label 写死的 600pt
    private var noteLabel: NSTextField?
    private var lastNoteWidth: CGFloat = 0

    private func applyLook() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let fill = dark ? NSColor.white.withAlphaComponent(hovered ? 0.10 : 0.055)
                            : (hovered ? NSColor(white: 0.96, alpha: 1) : .white)
            let border = dark ? NSColor.white.withAlphaComponent(hovered ? 0.16 : 0.10)
                              : NSColor.black.withAlphaComponent(0.09)
            card.layer?.cornerRadius = Self.cardRadius
            card.layer?.backgroundColor = fill.cgColor
            card.layer?.borderWidth = 1
            card.layer?.borderColor = border.cgColor
        }
    }

    init(rank: Rank) {
        super.init(frame: .zero)
        wantsLayer = true
        card.wantsLayer = true
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.topAnchor.constraint(equalTo: topAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
        ])

        // flagged() 返回的就是「🇨🇳 中国男足」，别再拼一次队名
        let teamLabel = UI.label(text: DataStore.shared.flagged(rank.team),
                                 font: .systemFont(ofSize: 14, weight: .semibold), lines: 1)
        stack.addArrangedSubview(teamLabel)
        teamLabel.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let numRow = NSStackView()
        numRow.orientation = .horizontal
        numRow.alignment = .firstBaseline
        numRow.spacing = 4
        numRow.addArrangedSubview(UI.label(text: "世界第", font: .systemFont(ofSize: 12), color: .secondaryLabelColor))
        numRow.addArrangedSubview(UI.label(text: "\(rank.rank ?? 0)", font: .systemFont(ofSize: 26, weight: .bold)))
        numRow.addArrangedSubview(UI.label(text: "位", font: .systemFont(ofSize: 12), color: .secondaryLabelColor))
        stack.addArrangedSubview(numRow)

        // 说明完整显示：不裁剪字数、不限行数，按卡片实际宽度折行（卡片随之长高）
        let note = (rank.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty {
            let l = UI.label(text: note, font: .systemFont(ofSize: 12), color: .secondaryLabelColor, lines: 0)
            l.maximumNumberOfLines = 0
            l.cell?.truncatesLastVisibleLine = false
            l.cell?.wraps = true
            l.cell?.isScrollable = false
            stack.addArrangedSubview(l)
            l.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            noteLabel = l
        }

        let sport: String? = rank.sport == "football" ? "足球" : (rank.sport == "basketball" ? "篮球" : nil)
        let meta = SportText.join(rank.org, sport, rank.upd.map { "更新 \($0)" })
        if !meta.isEmpty {
            let l = UI.label(text: meta, font: .systemFont(ofSize: 11.5), color: .tertiaryLabelColor, lines: 1)
            stack.addArrangedSubview(l)
            l.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        applyLook()
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func layout() {
        super.layout()
        // 说明按卡片实际内容宽（左右各 14pt 内边距）折行；宽度变了才重设，避免布局循环
        let w = bounds.width - 28
        if let l = noteLabel, w > 1, abs(w - lastNoteWidth) > 0.5 {
            lastNoteWidth = w
            l.preferredMaxLayoutWidth = w
            l.invalidateIntrinsicContentSize()
        }
    }
}

/// 世界排名宫格：两列等宽卡片，行内等高，卡与卡之间 14pt 呼吸间距
final class RankGrid: NSView {
    init(ranks: [Rank], columns: Int = 2) {
        super.init(frame: .zero)
        let outer = NSStackView()
        outer.orientation = .vertical
        outer.alignment = .leading
        outer.spacing = 14
        outer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(outer)
        NSLayoutConstraint.activate([
            outer.leadingAnchor.constraint(equalTo: leadingAnchor),
            outer.trailingAnchor.constraint(equalTo: trailingAnchor),
            outer.topAnchor.constraint(equalTo: topAnchor),
            outer.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        let gap: CGFloat = 14
        var rows: [(NSStackView, [RankGridCardView])] = []
        for (i, r) in ranks.enumerated() {
            if i % columns == 0 {
                let rs = NSStackView()
                rs.orientation = .horizontal
                rs.alignment = .top
                rs.spacing = gap
                rs.translatesAutoresizingMaskIntoConstraints = false
                outer.addArrangedSubview(rs)
                rs.widthAnchor.constraint(equalTo: outer.widthAnchor).isActive = true
                rows.append((rs, []))
            }
            guard let last = rows.last else { continue }
            let c = RankGridCardView(rank: r)
            last.0.addArrangedSubview(c)
            rows[rows.count - 1].1.append(c)
        }

        // 每格等宽：直接按「行宽 / 列数」减掉间距算，fillEqually 在这里不生效（会被卡片的固有宽度带偏）
        let perColumn = 1.0 / CGFloat(columns)
        let gapShare = gap * CGFloat(columns - 1) / CGFloat(columns)
        for (rs, cards) in rows {
            for c in cards {
                c.widthAnchor.constraint(equalTo: rs.widthAnchor, multiplier: perColumn,
                                         constant: -gapShare).isActive = true
            }
            // 行内等高＝最高卡的固有高度：各卡竖向抗压设为必需，等高约束降一档，
            // 让说明最长的卡把整行撑高、其余卡跟随（旧写法绑死首卡，长说明会被压扁截断）
            for c in cards {
                c.setContentCompressionResistancePriority(.required, for: .vertical)
            }
            for c in cards.dropFirst() {
                let eq = c.heightAnchor.constraint(equalTo: cards[0].heightAnchor)
                eq.priority = .defaultHigh
                eq.isActive = true
            }
        }
        // 末行不满时补透明占位，保持每格同宽
        for (rs, cards) in rows where cards.count < columns {
            guard let first = cards.first else { continue }
            let spacer = NSView()
            spacer.translatesAutoresizingMaskIntoConstraints = false
            rs.addArrangedSubview(spacer)
            spacer.widthAnchor.constraint(equalTo: first.widthAnchor).isActive = true
        }
    }
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - 名单

final class SquadView: NSView {
    init(squad: Squad) {
        super.init(frame: .zero)
        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 6
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)

        let coach = squad.coach.map { "主教练：\($0)" } ?? ""
        let head = UI.label(text: SportText.join(squad.name, coach), font: .systemFont(ofSize: 13, weight: .semibold))
        root.addArrangedSubview(head)
        if let meta = squad.meta, !meta.isEmpty {
            root.addArrangedSubview(UI.label(text: meta, font: .systemFont(ofSize: 12), color: .secondaryLabelColor, lines: 3))
        }
        squad.groups?.forEach { g in
            let title = UI.label(text: "\((g.label ?? ""))（\(g.list?.count ?? 0) 人）",
                                 font: .systemFont(ofSize: 12, weight: .semibold),
                                 color: .secondaryLabelColor)
            title.setContentHuggingPriority(.required, for: .vertical)
            root.addArrangedSubview(title)
            let names = (g.list ?? []).compactMap { row -> String? in
                let strs = row.compactMap { $0 }.filter { !$0.isEmpty }
                guard let first = strs.first else { return nil }
                let extra = strs.dropFirst().joined(separator: " · ")
                return extra.isEmpty ? first : "\(first)（\(extra)）"
            }.joined(separator: "、")
            let body = UI.label(text: names, font: .systemFont(ofSize: 12, weight: .regular), lines: 0)
            root.addArrangedSubview(body)
            body.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        }

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor),
            root.trailingAnchor.constraint(equalTo: trailingAnchor),
            root.topAnchor.constraint(equalTo: topAnchor),
            root.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}
