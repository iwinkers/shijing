import AppKit

private func safe(_ a: [String?], _ i: Int) -> String? {
    i >= 0 && i < a.count ? a[i] : nil
}

/// 详情滚动区的文档容器：翻转坐标系，内容从顶部开始排布，
/// 避免非翻转视图 + 约束挂到 scrollView 上时内容被推到底部、顶部留出大片空白。
private final class DetailDocView: NSView {
    override var isFlipped: Bool { true }
}

/// 多行正文标签：布局宽度变化时同步 preferredMaxLayoutWidth，
/// 让 Auto Layout 按真实列宽计算行数与高度（中文可在任意字间断行）。
private final class WrapLabel: NSTextField {
    init(text: String?, font: NSFont = .systemFont(ofSize: 13),
         color: NSColor = .labelColor, alignment: NSTextAlignment = .left) {
        super.init(frame: .zero)
        stringValue = text ?? ""
        self.font = font
        textColor = color
        self.alignment = alignment
        isBezeled = false
        drawsBackground = false
        isEditable = false
        lineBreakMode = .byWordWrapping
        maximumNumberOfLines = 0
        preferredMaxLayoutWidth = 560
        translatesAutoresizingMaskIntoConstraints = false
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let w = bounds.width
        if w > 1, abs(preferredMaxLayoutWidth - w) > 0.5 {
            preferredMaxLayoutWidth = w
            invalidateIntrinsicContentSize()
        }
    }
}

/// 详情弹层：比赛 / 乒乓球赛事
final class DetailSheetController: NSWindowController {
    private let match: Match?
    private let pp: PpEvent?
    private var scroll: NSScrollView!
    private var stack: NSStackView!

    init(match: Match) {
        self.match = match
        self.pp = nil
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 680),
                           styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        win.title = "详情"
        win.center()
        win.contentMinSize = NSSize(width: 720, height: 600)
        super.init(window: win)
        build()
    }

    init(pp: PpEvent) {
        self.match = nil
        self.pp = pp
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 680),
                           styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        win.title = "乒乓球 · \(pp.name ?? "")"
        win.center()
        win.contentMinSize = NSSize(width: 720, height: 600)
        super.init(window: win)
        build()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func build() {
        guard let root = window?.contentView else { return }

        // 全局 WindowStyle 会把 titled 窗口设成透明底（交给主窗口玻璃层），
        // 详情窗是独立 NSWindow，必须自己垫一层不透明底色，否则会直接透出后面的列表。
        let bg = SolidFillView()
        bg.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(bg)
        NSLayoutConstraint.activate([
            bg.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bg.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            bg.topAnchor.constraint(equalTo: root.topAnchor),
            bg.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(scroll)

        // 文档视图挂在 clipView 上：顶部/宽度跟随可视区，高度由内部 stack 撑开，
        // 内容超高时正常滚动；底部留 24pt，日历按钮不会贴着窗口边缘被裁。
        let clip = scroll.contentView
        let doc = DetailDocView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = doc

        stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 16
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(stack)

        let colWidth = stack.widthAnchor.constraint(equalTo: doc.widthAnchor, constant: -56)
        colWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: root.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            doc.topAnchor.constraint(equalTo: clip.topAnchor),
            doc.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            doc.widthAnchor.constraint(equalTo: clip.widthAnchor),

            stack.topAnchor.constraint(equalTo: doc.topAnchor, constant: 22),
            stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor, constant: -24),
            stack.centerXAnchor.constraint(equalTo: doc.centerXAnchor),
            colWidth,
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 664),
        ])

        if let match { renderMatch(match) }
        if let pp { renderPp(pp) }
    }

    private func addSection(_ title: String) {
        let h = UI.label(text: title, font: .systemFont(ofSize: 14, weight: .bold), color: .labelColor)
        stack.addArrangedSubview(h)
    }

    /// 一整块说明文字（赛事备注 / 乒乓备注）：卡片容器 + 标题 + 完整正文，不限行数。
    @discardableResult
    private func addNoteCard(_ title: String, _ text: String) -> NSView {
        let card = CardView()
        card.translatesAutoresizingMaskIntoConstraints = false
        let col = NSStackView()
        col.orientation = .vertical
        col.alignment = .leading
        col.spacing = 8
        col.translatesAutoresizingMaskIntoConstraints = false
        col.addArrangedSubview(UI.label(text: title,
                                       font: .systemFont(ofSize: 13, weight: .semibold),
                                       color: .secondaryLabelColor))
        let body = WrapLabel(text: text, font: .systemFont(ofSize: 13), color: .labelColor)
        col.addArrangedSubview(body)
        card.addSubview(col)
        NSLayoutConstraint.activate([
            col.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            col.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            col.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            col.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
            body.widthAnchor.constraint(equalTo: col.widthAnchor),
        ])
        stack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return card
    }

    // MARK: - 比赛详情

    private func renderMatch(_ m: Match) {
        let live = DataStore.isLive(m)
        let midScore = m.res == "todo" ? (live ? "进行中" : "即将开始") : (m.score ?? "")
        let midLabel = m.res == "todo" ? (live ? "LIVE" : "未开赛") : (DataStore.shared.resLabel[m.res ?? ""] ?? "")

        // 比分卡
        let card = CardView()
        card.translatesAutoresizingMaskIntoConstraints = false
        let row = NSStackView()
        row.orientation = .horizontal
        row.distribution = .fillEqually
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)
        let left = sideView(team: DataStore.shared.flagged(m.team), sub: (DataStore.shared.catLabel[m.cat ?? ""] ?? "") + " · " + (m.title ?? ""))
        let mid = NSStackView()
        mid.orientation = .vertical
        mid.alignment = .centerX
        mid.addArrangedSubview(UI.label(text: midScore, font: .systemFont(ofSize: 20, weight: .bold), alignment: .center))
        mid.addArrangedSubview(UI.label(text: midLabel, font: .systemFont(ofSize: 12), color: .secondaryLabelColor, alignment: .center))
        let right = sideView(team: DataStore.shared.flagged(m.opp), sub: UI.dateLabel(m.date), align: .right)
        row.addArrangedSubview(left); row.addArrangedSubview(mid); row.addArrangedSubview(right)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            row.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),
            card.heightAnchor.constraint(greaterThanOrEqualToConstant: 104),
        ])
        stack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // 元信息（只放短字段；长备注单独成卡，避免键列被挤压、正文被截断）
        var meta: [(String, String)] = [("赛事", m.title ?? "")]
        if let t = m.time { meta.append(("开球时间", t)) }
        if let v = m.venue { meta.append(("比赛场地", v)) }
        if let q = m.detail?.quarters { meta.append(("节次比分", q)) }
        if let a = m.detail?.attendance { meta.append(("现场观众", a)) }
        if let f = m.detail?.formation { meta.append(("阵型", "\(f.cn ?? "") · \(f.op ?? "")")) }
        let mg = metaGrid(meta)
        stack.addArrangedSubview(mg)
        mg.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // 赛事备注完整展示；若与下方「比赛要点」内容重复则不重复铺
        let bulletNotes = (m.detail?.notes ?? []).filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if let n = m.note?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty {
            let joined = bulletNotes.joined(separator: " ")
            let duplicated = !bulletNotes.isEmpty &&
                (joined.contains(n) || n.contains(joined))
            if !duplicated { addNoteCard("赛事备注", n) }
        }

        if let stats = m.detail?.stats, !stats.isEmpty {
            addSection("技术统计")
            stats.forEach { row in
                let a = safe(row, 1) ?? "", b = safe(row, 2) ?? ""
                let sr = statRow(label: safe(row, 0) ?? "", a: a, b: b)
                stack.addArrangedSubview(sr)
                sr.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
        }

        if let v = m.detail?.value {
            addSection("身价对比")
            let cmp = NSStackView()
            cmp.distribution = .fillEqually
            cmp.translatesAutoresizingMaskIntoConstraints = false
            let vcn = NSStackView(); vcn.orientation = .vertical; vcn.alignment = .centerX
            vcn.translatesAutoresizingMaskIntoConstraints = false
            vcn.addArrangedSubview(UI.label(text: v.cn ?? "", font: .systemFont(ofSize: 17, weight: .bold), alignment: .center))
            vcn.addArrangedSubview(UI.label(text: m.team ?? "", font: .systemFont(ofSize: 12), color: .secondaryLabelColor, alignment: .center))
            let vop = NSStackView(); vop.orientation = .vertical; vop.alignment = .centerX
            vop.translatesAutoresizingMaskIntoConstraints = false
            vop.addArrangedSubview(UI.label(text: v.op ?? "", font: .systemFont(ofSize: 17, weight: .bold), alignment: .center))
            vop.addArrangedSubview(UI.label(text: m.opp ?? "", font: .systemFont(ofSize: 12), color: .secondaryLabelColor, alignment: .center))
            cmp.addArrangedSubview(vcn); cmp.addArrangedSubview(UI.label(text: "VS", alignment: .center)); cmp.addArrangedSubview(vop)
            stack.addArrangedSubview(cmp)
            cmp.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            if let n = v.note { stack.addArrangedSubview(UI.label(text: n, font: .systemFont(ofSize: 12), color: .secondaryLabelColor)) }
            if let age = m.detail?.age {
                stack.addArrangedSubview(UI.label(text: "首发平均年龄：\(m.team ?? "") \(age.cn ?? "") · \(m.opp ?? "") \(age.op ?? "")", font: .systemFont(ofSize: 12), color: .secondaryLabelColor))
            }
        }

        if let lu = m.detail?.lineup {
            addSection("首发阵容")
            let lg = lineupGrid(lu.cn, title: m.team ?? "", other: lu.op, otherTitle: m.opp ?? "")
            stack.addArrangedSubview(lg)
            lg.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        if let subs = m.detail?.subs {
            if let c = subs.cn, !c.isEmpty {
                addSection("换人调整 · \(m.team ?? "")")
                c.forEach { stack.addArrangedSubview(UI.label(text: "· " + $0)) }
            }
            if let o = subs.op, !o.isEmpty {
                addSection("换人调整 · \(m.opp ?? "")")
                o.forEach { stack.addArrangedSubview(UI.label(text: "· " + $0)) }
            }
        }

        if let ev = m.detail?.events, !ev.isEmpty {
            addSection("比赛事件")
            ev.forEach { e in
                let row = NSStackView()
                row.spacing = 8
                row.addArrangedSubview(UI.label(text: e.m ?? "", font: .systemFont(ofSize: 12), color: .secondaryLabelColor))
                row.addArrangedSubview(UI.label(text: e.tag ?? "", font: .systemFont(ofSize: 12, weight: .semibold), color: .controlAccentColor))
                row.addArrangedSubview(UI.label(text: e.tx ?? ""))
                stack.addArrangedSubview(row)
            }
        }

        // 球员技术统计
        if let bx = DataStore.shared.boxScores[m.date ?? ""] {
            addSection("球员技术统计")
            let b1 = boxScoreBlock(name: m.team ?? "", rows: bx.cn, pm: DataStore.shared.boxPM[m.date ?? ""]?.cn)
            stack.addArrangedSubview(b1)
            b1.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            let b2 = boxScoreBlock(name: m.opp ?? "", rows: bx.op, pm: DataStore.shared.boxPM[m.date ?? ""]?.op)
            stack.addArrangedSubview(b2)
            b2.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        if !bulletNotes.isEmpty {
            addSection("比赛要点")
            bulletNotes.forEach { note in
                let l = WrapLabel(text: "· " + note, font: .systemFont(ofSize: 13))
                stack.addArrangedSubview(l)
                l.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
        }

        if canAddCal(m) {
            let btn = NSButton(title: "添加到系统日历", target: self, action: #selector(addToCalendar))
            btn.bezelStyle = .rounded
            btn.controlSize = .regular
            if let previous = stack.arrangedSubviews.last {
                stack.setCustomSpacing(22, after: previous)
            }
            stack.addArrangedSubview(btn)
        }
    }

    private func sideView(team: String, sub: String, align: NSTextAlignment = .left) -> NSStackView {
        let v = NSStackView()
        v.orientation = .vertical
        // 右侧客队整列右对齐，避免文字仍贴左
        v.alignment = align == .right ? .trailing : .leading
        v.translatesAutoresizingMaskIntoConstraints = false
        let teamLbl = WrapLabel(text: team, font: .systemFont(ofSize: 15, weight: .semibold), alignment: align)
        let subLbl = WrapLabel(text: sub, font: .systemFont(ofSize: 11.5), color: .secondaryLabelColor, alignment: align)
        v.addArrangedSubview(teamLbl)
        v.addArrangedSubview(subLbl)
        return v
    }

    private func metaGrid(_ items: [(String, String)]) -> NSView {
        let grid = NSStackView()
        grid.orientation = .vertical
        grid.spacing = 10
        grid.alignment = .leading
        for (k, v) in items {
            let row = NSStackView()
            row.orientation = .horizontal
            row.spacing = 14
            row.alignment = .top
            row.translatesAutoresizingMaskIntoConstraints = false

            let key = UI.label(text: k, font: .systemFont(ofSize: 12.5, weight: .semibold),
                               color: .secondaryLabelColor)
            key.translatesAutoresizingMaskIntoConstraints = false
            // 固定键列宽度并禁止被压缩，长中文值不会把「比赛场地」挤成单字竖排
            key.widthAnchor.constraint(equalToConstant: 64).isActive = true
            key.setContentHuggingPriority(.required, for: .horizontal)
            key.setContentCompressionResistancePriority(.required, for: .horizontal)

            let value = WrapLabel(text: v, font: .systemFont(ofSize: 13), color: .labelColor)
            value.setContentHuggingPriority(.defaultLow, for: .horizontal)
            value.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

            row.addArrangedSubview(key)
            row.addArrangedSubview(value)
            value.widthAnchor.constraint(lessThanOrEqualTo: row.widthAnchor, constant: -78).isActive = true
            grid.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: grid.widthAnchor).isActive = true
        }
        let card = CardView()
        card.translatesAutoresizingMaskIntoConstraints = false
        grid.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            grid.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            grid.topAnchor.constraint(equalTo: card.topAnchor, constant: 15),
            grid.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -15),
        ])
        return card
    }

    private func statRow(label: String, a: String, b: String) -> NSView {
        let pct: CGFloat = {
            let na = Double(a.replacingOccurrences(of: "%", with: "")) ?? 0
            let nb = Double(b.replacingOccurrences(of: "%", with: "")) ?? 0
            if na + nb == 0 { return 0.5 }
            return max(0.04, min(0.96, na / (na + nb)))
        }()
        let row = NSStackView()
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        let va = UI.label(text: a, font: .systemFont(ofSize: 12, weight: .semibold), alignment: .left)
        let bar = NSView()
        bar.wantsLayer = true
        bar.layer?.cornerRadius = 4
        let left = NSView(); left.wantsLayer = true; left.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        left.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(left)
        NSLayoutConstraint.activate([
            left.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            left.topAnchor.constraint(equalTo: bar.topAnchor),
            left.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            left.widthAnchor.constraint(equalTo: bar.widthAnchor, multiplier: pct),
            bar.heightAnchor.constraint(equalToConstant: 8),
        ])
        let vb = UI.label(text: b, font: .systemFont(ofSize: 12, weight: .semibold), alignment: .right)
        row.addArrangedSubview(va); row.addArrangedSubview(bar); row.addArrangedSubview(vb)
        va.widthAnchor.constraint(equalToConstant: 54).isActive = true
        vb.widthAnchor.constraint(equalToConstant: 54).isActive = true
        return row
    }

    private func lineupGrid(_ cn: [[String?]]?, title: String, other: [[String?]]?, otherTitle: String) -> NSView {
        let grid = NSStackView()
        grid.distribution = .fillEqually
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.addArrangedSubview(sideColumn(cn, title: title))
        if let other, !other.isEmpty { grid.addArrangedSubview(sideColumn(other, title: otherTitle)) }
        return grid
    }

    private func sideColumn(_ rows: [[String?]]?, title: String) -> NSStackView {
        let col = NSStackView()
        col.orientation = .vertical
        col.spacing = 6
        col.alignment = .leading
        col.translatesAutoresizingMaskIntoConstraints = false
        col.addArrangedSubview(UI.label(text: title, font: .systemFont(ofSize: 13, weight: .semibold)))
        rows?.forEach { r in
            let name = safe(r, 0) ?? ""
            let extra = [safe(r, 1), safe(r, 2)].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0 != "·" }.joined(separator: " · ")
            col.addArrangedSubview(UI.label(text: name + (extra.isEmpty ? "" : "（\(extra)）"), font: .systemFont(ofSize: 12), lines: 2))
        }
        return col
    }

    private func boxScoreBlock(name: String, rows: [[String?]]?, pm: [Int?]?) -> NSView {
        let block = NSStackView()
        block.orientation = .vertical
        block.spacing = 6
        block.alignment = .leading
        block.translatesAutoresizingMaskIntoConstraints = false
        block.addArrangedSubview(UI.label(text: name, font: .systemFont(ofSize: 13, weight: .semibold)))
        let cols = ["球员", "时间", "得分", "篮板", "助攻", "抢断", "盖帽", "失误", "犯规", "投篮", "三分", "罚球", "+/-"]
        let head = rowView(cols)
        block.addArrangedSubview(head)
        rows?.enumerated().forEach { i, r in
            let vals = Array(r.dropFirst(1))
            let pmv = pm?[i]
            let display = vals.enumerated().map { idx, v -> String in
                if idx == vals.count - 1, let pmv = pmv { return pmv > 0 ? "+\(pmv)" : "\(pmv)" }
                return v ?? "—"
            }
            block.addArrangedSubview(rowView([safe(r, 0) ?? ""] + display))
        }
        return block
    }

    private func rowView(_ vals: [String]) -> NSView {
        let row = NSStackView()
        row.distribution = .fillEqually
        row.translatesAutoresizingMaskIntoConstraints = false
        vals.forEach { row.addArrangedSubview(UI.label(text: $0, font: .systemFont(ofSize: 11), lines: 1)) }
        return row
    }

    // MARK: - 乒乓球详情

    private func renderPp(_ e: PpEvent) {
        let st = DataStore.ppStatus(e)
        let card = CardView()
        card.translatesAutoresizingMaskIntoConstraints = false
        let row = NSStackView()
        row.distribution = .fillEqually
        row.translatesAutoresizingMaskIntoConstraints = false
        let left = sideView(team: DataStore.shared.cnFlag + "中国乒乓球队", sub: "乒乓球 · \(e.name ?? "")")
        let mid = NSStackView(); mid.orientation = .vertical; mid.alignment = .centerX
        mid.addArrangedSubview(UI.label(text: st.label, font: .systemFont(ofSize: 17, weight: .bold), alignment: .center))
        mid.addArrangedSubview(UI.label(text: st.sub, font: .systemFont(ofSize: 12), color: .secondaryLabelColor, alignment: .center))
        let right = sideView(team: "\(UI.splitDate(e.start).md) ~ \(UI.splitDate(e.end).md)", sub: e.venue ?? "", align: .right)
        row.addArrangedSubview(left); row.addArrangedSubview(mid); row.addArrangedSubview(right)
        card.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            row.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),
            card.heightAnchor.constraint(greaterThanOrEqualToConstant: 104),
        ])
        stack.addArrangedSubview(card)
        card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let meta: [(String, String)] = [("赛事", e.name ?? ""), ("状态", st.label), ("赛期", "\(UI.dateLabel(e.start)) ~ \(UI.dateLabel(e.end))"), ("地点", e.venue ?? "")]
        let mg = metaGrid(meta)
        stack.addArrangedSubview(mg)
        mg.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        if let sq = e.squad, !sq.isEmpty {
            addSection("中国队参赛阵容")
            sq.forEach { g in
                stack.addArrangedSubview(UI.label(text: g.label ?? "", font: .systemFont(ofSize: 13, weight: .semibold)))
                if let players = g.players { stack.addArrangedSubview(UI.label(text: players.joined(separator: "、"))) }
            }
        }
        if let rounds = e.rounds, !rounds.isEmpty {
            addSection("团体赛各轮结果")
            rounds.forEach { g in
                stack.addArrangedSubview(UI.label(text: g.label ?? "", font: .systemFont(ofSize: 13, weight: .semibold)))
                g.rs?.forEach { r in
                    stack.addArrangedSubview(UI.label(text: "\(r.r ?? "")：\(r.txt ?? "")", lines: 2))
                }
            }
        }
        if let finals = e.finals, !finals.isEmpty {
            addSection("决赛结果")
            finals.forEach { f in
                stack.addArrangedSubview(UI.label(text: "\(UI.dateLabel(f.date)) \(f.label ?? "")" + (f.time.map { " · \($0)" } ?? ""), lines: 2))
            }
        }
        if let n = e.note?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty {
            addNoteCard("备注", n)
        }
    }

    // MARK: - 日历导出

    private func canAddCal(_ m: Match) -> Bool { SportCal.canAdd(m) }

    @objc private func addToCalendar() {
        guard let m = match else { return }
        SportCal.export(m)
    }
}
