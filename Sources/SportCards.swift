import AppKit

// 体育各栏目的行样式：统一走 SportRowView（标题 / 摘要 / 元信息），
// 与新闻栏目的列表排版一致，不再用圆角卡片。

// MARK: - 足篮球赛程

final class ScheduleCardView: SportRowView {
    init(match: Match, onTap: @escaping () -> Void) {
        let live = DataStore.isLive(match)
        let status: String? = live ? "进行中" : (match.res == "todo" ? nil : DataStore.shared.resLabel[match.res ?? ""])

        let score = (match.score ?? "").isEmpty ? nil : match.score
        let title = "\(match.team ?? "") vs \(match.opp ?? "")"
        let summary = SportText.join(match.title, match.note)
        let meta = SportText.join(DataStore.shared.catLabel[match.cat ?? ""],
                                  match.venue,
                                  match.time,
                                  score,
                                  status)
        super.init(title: title,
                   summary: SportText.clip(summary, 120),
                   meta: meta)
        onClick = onTap
    }
    required init?(coder: NSCoder) { fatalError() }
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
        super.init(title: shortTitle, summary: summary, meta: meta)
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

// MARK: - 世界排名

final class RankCardView: SportRowView {
    init(rank: Rank) {
        let title = "\(DataStore.shared.cnFlag)\(rank.team ?? "") · 世界第 \(rank.rank ?? 0) 位"
        let summary = SportText.clip(rank.note ?? "", 150)
        let sport: String? = rank.sport == "football" ? "足球" : (rank.sport == "basketball" ? "篮球" : nil)
        let meta = SportText.join(rank.org, sport, rank.upd.map { "更新 \($0)" })
        super.init(title: title, summary: summary, meta: meta)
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
