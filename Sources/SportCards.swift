import AppKit

// MARK: - 足篮球赛程卡片

final class ScheduleCardView: CardView {
    init(match: Match, onTap: @escaping () -> Void) {
        super.init(frame: .zero)
        onClick = onTap
        let live = DataStore.isLive(match)
        let scoreLabel: String
        let resLabel: String
        if live { scoreLabel = "进行中"; resLabel = "LIVE" }
        else if match.res == "todo" { scoreLabel = match.time ?? "待赛"; resLabel = "待赛" }
        else { scoreLabel = match.score ?? ""; resLabel = DataStore.shared.resLabel[match.res ?? ""] ?? "" }

        let root = NSStackView()
        root.spacing = 14
        root.distribution = .fill
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)

        // 日期块
        let (md, wk) = UI.splitDate(match.date)
        let dateCol = NSStackView()
        dateCol.orientation = .vertical
        dateCol.alignment = .centerX
        dateCol.addArrangedSubview(UI.label(text: md, font: .systemFont(ofSize: 16, weight: .bold), alignment: .center))
        dateCol.addArrangedSubview(UI.label(text: wk, font: .systemFont(ofSize: 11), color: .secondaryLabelColor, alignment: .center))
        dateCol.widthAnchor.constraint(equalToConstant: 44).isActive = true

        // 中部
        let body = NSStackView()
        body.orientation = .vertical
        body.spacing = 5
        let titleRow = NSStackView()
        titleRow.spacing = 8
        let badge = UI.badge(text: DataStore.shared.catLabel[match.cat ?? ""] ?? "")
        let title = UI.label(text: match.title ?? "", font: .systemFont(ofSize: 13, weight: .semibold), lines: 2)
        titleRow.addArrangedSubview(badge); titleRow.addArrangedSubview(title)
        let teams = UI.label(text: DataStore.shared.cnFlag + (match.team ?? "") + "  vs  " + (match.opp ?? ""), font: .systemFont(ofSize: 12.5))
        var metaParts: [String] = []
        if let v = match.venue { metaParts.append(v) }
        if let t = match.time, match.res != "todo" { metaParts.append(t) }
        let meta = UI.label(text: metaParts.joined(separator: " · "), font: .systemFont(ofSize: 11), color: .secondaryLabelColor)
        body.addArrangedSubview(titleRow); body.addArrangedSubview(teams); body.addArrangedSubview(meta)
        if let n = match.note { body.addArrangedSubview(UI.label(text: n, font: .systemFont(ofSize: 11), color: .secondaryLabelColor, lines: 2)) }

        // 右侧比分
        let scoreCol = NSStackView()
        scoreCol.orientation = .vertical
        scoreCol.alignment = .centerX
        let scoreColor: NSColor = match.res == "win" ? .systemGreen : (match.res == "lose" ? .systemRed : .secondaryLabelColor)
        scoreCol.addArrangedSubview(UI.label(text: scoreLabel, font: .systemFont(ofSize: 15, weight: .bold), color: scoreColor, alignment: .center))
        scoreCol.addArrangedSubview(UI.label(text: resLabel, font: .systemFont(ofSize: 11), color: .secondaryLabelColor, alignment: .center))
        scoreCol.widthAnchor.constraint(equalToConstant: 64).isActive = true

        body.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        body.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        scoreCol.setContentHuggingPriority(.required, for: .horizontal)
        root.addArrangedSubview(dateCol); root.addArrangedSubview(body); root.addArrangedSubview(scoreCol)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            root.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            root.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            root.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - 新闻卡片

final class NewsCardView: CardView {
    init(news: News, hero: Bool, onTap: @escaping () -> Void) {
        super.init(frame: .zero)
        onClick = onTap
        let root = NSStackView()
        root.spacing = 14
        root.alignment = .top
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)

        // 统一按新闻栏目模板：分类徽章 · 日期 · 来源 / 短标题 / 摘要
        let (shortTitle, rest) = SportText.splitTitle(news.title ?? "")
        let meta = SportText.join(UI.dateLabel(news.date), news.src)
        let summary = SportText.clip(rest, hero ? 220 : 150)

        let body = NSStackView()
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 6
        body.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let top = NSStackView()
        top.spacing = 8
        top.alignment = .centerY
        top.addArrangedSubview(UI.badge(text: news.cat ?? "", color: .controlAccentColor))
        top.addArrangedSubview(UI.label(text: meta, font: .systemFont(ofSize: 11), color: .secondaryLabelColor))
        let titleFont: NSFont = hero ? .systemFont(ofSize: 17, weight: .semibold) : .systemFont(ofSize: 14, weight: .semibold)
        let title = UI.label(text: shortTitle, font: titleFont, lines: hero ? 3 : 2)
        body.addArrangedSubview(top)
        body.addArrangedSubview(title)
        if !summary.isEmpty {
            let sum = UI.label(text: summary,
                               font: .systemFont(ofSize: hero ? 13 : 12),
                               color: .secondaryLabelColor,
                               lines: hero ? 5 : 3)
            body.addArrangedSubview(sum)
        }
        root.addArrangedSubview(body)

        if let img = news.img {
            let iv = AsyncImageView()
            iv.translatesAutoresizingMaskIntoConstraints = false
            iv.imageScaling = .scaleProportionallyUpOrDown
            iv.wantsLayer = true
            iv.layer?.cornerRadius = 10
            iv.load(urlString: img)
            iv.widthAnchor.constraint(equalToConstant: hero ? 160 : 108).isActive = true
            iv.heightAnchor.constraint(equalToConstant: hero ? 108 : 72).isActive = true
            root.addArrangedSubview(iv)
        }
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            root.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            root.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            root.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - 乒乓球卡片

final class PpCardView: CardView {
    init(pp: PpEvent, onTap: @escaping () -> Void) {
        super.init(frame: .zero)
        onClick = onTap
        let root = NSStackView()
        root.spacing = 14
        root.distribution = .fill
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)

        let (md, wk) = UI.splitDate(pp.start)
        let dateCol = NSStackView()
        dateCol.orientation = .vertical; dateCol.alignment = .centerX
        dateCol.addArrangedSubview(UI.label(text: md, font: .systemFont(ofSize: 16, weight: .bold), alignment: .center))
        dateCol.addArrangedSubview(UI.label(text: wk, font: .systemFont(ofSize: 11), color: .secondaryLabelColor, alignment: .center))
        dateCol.widthAnchor.constraint(equalToConstant: 44).isActive = true

        let body = NSStackView()
        body.orientation = .vertical; body.spacing = 6
        let titleRow = NSStackView(); titleRow.spacing = 8
        titleRow.addArrangedSubview(UI.badge(text: "乒乓球"))
        titleRow.addArrangedSubview(UI.label(text: SportText.join(UI.dateLabel(pp.start), "中国乒乓球队"),
                                             font: .systemFont(ofSize: 11), color: .secondaryLabelColor))
        body.addArrangedSubview(titleRow)
        body.addArrangedSubview(UI.label(text: pp.name ?? "", font: .systemFont(ofSize: 14, weight: .semibold), lines: 2))
        let range = "\(UI.splitDate(pp.start).md) ~ \(UI.splitDate(pp.end).md)"
        let summary = SportText.clip(SportText.join(range, pp.venue, pp.finals?.first?.label, pp.note), 150)
        if !summary.isEmpty {
            body.addArrangedSubview(UI.label(text: summary, font: .systemFont(ofSize: 12), color: .secondaryLabelColor, lines: 3))
        }

        let st = DataStore.ppStatus(pp)
        let scoreCol = NSStackView()
        scoreCol.orientation = .vertical; scoreCol.alignment = .centerX
        scoreCol.addArrangedSubview(UI.label(text: st.label, font: .systemFont(ofSize: 14, weight: .bold), alignment: .center))
        scoreCol.addArrangedSubview(UI.label(text: st.sub, font: .systemFont(ofSize: 11), color: .secondaryLabelColor, alignment: .center))
        scoreCol.widthAnchor.constraint(equalToConstant: 64).isActive = true

        body.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        body.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        scoreCol.setContentHuggingPriority(.required, for: .horizontal)
        root.addArrangedSubview(dateCol); root.addArrangedSubview(body); root.addArrangedSubview(scoreCol)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            root.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            root.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            root.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - 世界排名卡片

final class RankCardView: CardView {
    init(rank: Rank) {
        super.init(frame: .zero)
        let root = NSStackView()
        root.orientation = .vertical
        root.spacing = 10
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)
        let head = NSStackView()
        head.spacing = 8
        head.addArrangedSubview(UI.badge(text: "世界排名"))
        head.addArrangedSubview(UI.label(text: SportText.join(rank.org, rank.upd),
                                         font: .systemFont(ofSize: 11), color: .secondaryLabelColor))
        let title = UI.label(text: "\(DataStore.shared.cnFlag)\(rank.team ?? "") 世界第 \(rank.rank ?? 0) 位",
                             font: .systemFont(ofSize: 14, weight: .semibold), lines: 2)
        let note = UI.label(text: rank.note ?? "", font: .systemFont(ofSize: 12), color: .secondaryLabelColor, lines: 3)
        root.addArrangedSubview(head); root.addArrangedSubview(title)
        if !(rank.note ?? "").isEmpty { root.addArrangedSubview(note) }
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            root.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            root.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            root.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - 名单视图

final class SquadView: NSView {
    init(squad: Squad) {
        super.init(frame: .zero)
        let root = NSStackView()
        root.orientation = .vertical
        root.spacing = 12
        root.distribution = .fill
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)
        let head = NSStackView(); head.spacing = 10
        head.addArrangedSubview(UI.label(text: squad.name ?? "", font: .systemFont(ofSize: 14, weight: .semibold)))
        head.addArrangedSubview(UI.label(text: "主教练：\(squad.coach ?? "")", font: .systemFont(ofSize: 11), color: .secondaryLabelColor))
        root.addArrangedSubview(head)
        if let meta = squad.meta { root.addArrangedSubview(UI.label(text: meta, font: .systemFont(ofSize: 11), color: .secondaryLabelColor)) }
        squad.groups?.forEach { g in
            let gcol = NSStackView(); gcol.orientation = .vertical; gcol.spacing = 6
            gcol.addArrangedSubview(UI.label(text: (g.label ?? "") + "（\(g.list?.count ?? 0) 人）", font: .systemFont(ofSize: 12, weight: .semibold), color: .controlAccentColor))
            g.list?.forEach { r in
                let name = r[0] ?? ""
                let extra = [r[1], r[2]].compactMap { $0 }.joined(separator: " · ")
                gcol.addArrangedSubview(UI.label(text: name + (extra.isEmpty ? "" : "（\(extra)）"), font: .systemFont(ofSize: 12), lines: 2))
            }
            root.addArrangedSubview(gcol)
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
