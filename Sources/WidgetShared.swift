import Foundation
import WidgetKit

// MARK: - 桌面小组件共享数据层
// 主 App 与 ShijingWidget 扩展共同编译这一份文件：
// 主 App 在数据加载 / 远端刷新后把「未来赛程快照」写进 Application Support/市井/widget.json，
// 小组件（沙盒 + 全盘只读例外）直接读这份快照；读不到时退回主 App 包内种子数据自行推算。

/// 足球 / 篮球的一场待赛
struct SportWidgetItem: Codable, Hashable {
    let date: String          // yyyy-MM-dd
    let time: String?         // HH:mm
    let title: String?        // 赛事名
    let opp: String?          // 对手
    let team: String?         // 中国男足 / 中国女篮…
    let venue: String?
}

/// 乒乓球的一项赛事（按起止日期）
struct SportWidgetPp: Codable, Hashable {
    let name: String?
    let start: String?        // yyyy-MM-dd
    let end: String?
    let venue: String?
    let status: String?
}

/// 写进 widget.json 的快照：每类留最近若干场，小组件时间线推进时不用等 App 再跑
struct SportWidgetSnapshot: Codable {
    let generated: Date
    let foot: [SportWidgetItem]
    let basket: [SportWidgetItem]
    let pp: [SportWidgetPp]
}

// MARK: - 时间口径（全部按北京时间）

enum SportWidgetTime {
    static let tz = TimeZone(identifier: "Asia/Shanghai") ?? .current
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        return c
    }
    static let dayParser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static let minuteParser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()
    static let label: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.timeZone = tz
        f.dateFormat = "M月d日"
        return f
    }()

    /// 比赛开球时刻；没有 time 就按当天 0 点
    static func start(of item: SportWidgetItem) -> Date? {
        if let t = item.time, !t.isEmpty,
           let d = minuteParser.date(from: item.date + " " + t) { return d }
        return dayParser.date(from: item.date)
    }

    static func day(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        return dayParser.date(from: String(s.prefix(10)))
    }

    /// 距今天数：0=今天 1=明天…（按日历天，不是 24 小时）
    static func daysFromToday(_ date: Date, now: Date) -> Int {
        let cal = calendar
        let a = cal.startOfDay(for: now)
        let b = cal.startOfDay(for: date)
        return cal.dateComponents([.day], from: a, to: b).day ?? 0
    }
}

// MARK: - 快照文件位置

/// 真实用户 home（沙盒扩展里 NSHomeDirectory 会被重定向到容器，必须用 getpwuid 拿真实路径）
func sportWidgetRealHome() -> String {
    if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
        return String(cString: dir)
    }
    return NSHomeDirectory()
}

func sportWidgetSnapshotURL() -> URL {
    URL(fileURLWithPath: sportWidgetRealHome())
        .appendingPathComponent("Library/Application Support/市井/widget.json")
}

// MARK: - 从 sport.json 原始数据构建快照

/// 解析整包体育 JSON，挑出足球 / 篮球 / 乒乓球未来的赛程（各留最近 12 条）
func buildSportWidgetSnapshot(sportJSON data: Data) -> SportWidgetSnapshot? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
    let cal = SportWidgetTime.calendar
    let today = cal.startOfDay(for: Date())
    // 留一点余量：昨天开打的比赛可能还在「进行中」窗口里
    let cutoff = cal.date(byAdding: .day, value: -2, to: today) ?? today

    func items(_ teams: Set<String>) -> [SportWidgetItem] {
        guard let raw = root["RAW_DATA"] as? [[String: Any]] else { return [] }
        let list: [SportWidgetItem] = raw.compactMap { m in
            guard (m["res"] as? String) == "todo",
                  let team = m["team"] as? String, teams.contains(team),
                  let date = m["date"] as? String,
                  let d = SportWidgetTime.day(date), d >= cutoff else { return nil }
            return SportWidgetItem(date: date, time: m["time"] as? String,
                                   title: m["title"] as? String, opp: m["opp"] as? String,
                                   team: team, venue: m["venue"] as? String)
        }
        return Array(list.sorted { ($0.date + ($0.time ?? "")) < ($1.date + ($1.time ?? "")) }.prefix(12))
    }

    var pp: [SportWidgetPp] = []
    if let raw = root["PP_CAL"] as? [[String: Any]] {
        pp = raw.compactMap { e in
            let start = e["start"] as? String
            let end = e["end"] as? String
            let status = e["status"] as? String
            // 已结束且闭幕日早于今天的不要；其余（upcoming / live / 日期未过）都留
            if let en = SportWidgetTime.day(end), en < cutoff { return nil }
            if status == "done", let en = SportWidgetTime.day(end), en < today { return nil }
            guard SportWidgetTime.day(start) != nil else { return nil }
            return SportWidgetPp(name: e["name"] as? String, start: start, end: end,
                                 venue: e["venue"] as? String, status: status)
        }
        pp = Array(pp.sorted { ($0.start ?? "") < ($1.start ?? "") }.prefix(12))
    }

    return SportWidgetSnapshot(generated: Date(),
                               foot: items(["中国男足", "中国女足"]),
                               basket: items(["中国男篮", "中国女篮"]),
                               pp: pp)
}

// MARK: - 主 App 侧：写快照并让系统重排小组件时间线

func writeSportWidgetSnapshot(sportJSON data: Data) {
    guard let snap = buildSportWidgetSnapshot(sportJSON: data) else { return }
    let enc = JSONEncoder()
    enc.dateEncodingStrategy = .secondsSince1970
    guard let out = try? enc.encode(snap) else { return }
    let url = sportWidgetSnapshotURL()
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                             withIntermediateDirectories: true)
    do {
        try out.write(to: url, options: .atomic)
        NSLog("✓ 小组件赛程快照已写入（foot %d / basket %d / pp %d）",
              snap.foot.count, snap.basket.count, snap.pp.count)
    } catch {
        NSLog("✗ 小组件快照写入失败：%@", error.localizedDescription)
    }
    WidgetCenter.shared.reloadAllTimelines()
}

// MARK: - 小组件侧：读快照（兜底读主 App 包内种子数据）

func loadSportWidgetSnapshot() -> SportWidgetSnapshot? {
    let dec = JSONDecoder()
    dec.dateDecodingStrategy = .secondsSince1970
    if let data = try? Data(contentsOf: sportWidgetSnapshotURL()),
       let snap = try? dec.decode(SportWidgetSnapshot.self, from: data) {
        return snap
    }
    // 兜底：主 App 包内的种子数据（appex 在 .app/Contents/PlugIns 里，向上三层就是主包）
    var appURL = Bundle.main.bundleURL
    if appURL.pathExtension == "appex" {
        appURL = appURL.deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }
    let seed = appURL.appendingPathComponent("Contents/Resources/data/data.json")
    if let data = try? Data(contentsOf: seed) {
        return buildSportWidgetSnapshot(sportJSON: data)
    }
    return nil
}

// MARK: - 某个时刻的「最近一场」

/// 小组件一行要显示的内容
struct SportWidgetRow {
    let emoji: String
    let name: String          // 中国男足 / 中国女篮 / 乒乓球（暂无赛程时退回项目名）
    let headline: String      // 对手或赛事名
    let sub: String?          // 赛事名（足球篮球才有）
    let date: Date?
    let endDate: Date?        // 乒乓球闭幕日
    let timeText: String?     // HH:mm
    let live: Bool            // 进行中
}

/// 足球 / 篮球：开球后 3 小时内算「进行中」，之后顺延到下一场
func sportWidgetNextMatch(_ items: [SportWidgetItem], at now: Date,
                          emoji: String, name: String) -> SportWidgetRow {
    for item in items.sorted(by: { ($0.date + ($0.time ?? "")) < ($1.date + ($1.time ?? "")) }) {
        guard let start = SportWidgetTime.start(of: item) else { continue }
        if start.addingTimeInterval(3 * 3600) > now {
            let headline = (item.opp?.isEmpty == false) ? "vs " + item.opp! : (item.title ?? "赛程待定")
            // 标明具体队伍：中国男足 / 中国女足 / 中国男篮 / 中国女篮
            let displayName = (item.team?.isEmpty == false) ? item.team! : name
            return SportWidgetRow(emoji: emoji, name: displayName, headline: headline,
                                  sub: item.title, date: start, endDate: nil,
                                  timeText: item.time, live: start <= now)
        }
    }
    return SportWidgetRow(emoji: emoji, name: name, headline: "暂无赛程",
                          sub: nil, date: nil, endDate: nil, timeText: nil, live: false)
}

/// 乒乓球：闭幕日还没过的最早一项；赛期内算「进行中」
func sportWidgetNextPp(_ events: [SportWidgetPp], at now: Date) -> SportWidgetRow {
    let today = SportWidgetTime.calendar.startOfDay(for: now)
    for e in events.sorted(by: { ($0.start ?? "") < ($1.start ?? "") }) {
        guard let s = SportWidgetTime.day(e.start),
              let en = SportWidgetTime.day(e.end) else { continue }
        if en >= today {
            return SportWidgetRow(emoji: "🏓", name: "乒乓球",
                                  headline: e.name ?? "赛事待定", sub: e.venue,
                                  date: s, endDate: en, timeText: nil,
                                  live: s <= today && today <= en)
        }
    }
    return SportWidgetRow(emoji: "🏓", name: "乒乓球", headline: "暂无赛程",
                          sub: nil, date: nil, endDate: nil, timeText: nil, live: false)
}

func sportWidgetRows(snapshot: SportWidgetSnapshot?, at date: Date) -> [SportWidgetRow] {
    let snap = snapshot ?? SportWidgetSnapshot(generated: .distantPast, foot: [], basket: [], pp: [])
    return [
        sportWidgetNextMatch(snap.foot, at: date, emoji: "⚽️", name: "足球"),
        sportWidgetNextMatch(snap.basket, at: date, emoji: "🏀", name: "篮球"),
        sportWidgetNextPp(snap.pp, at: date),
    ]
}