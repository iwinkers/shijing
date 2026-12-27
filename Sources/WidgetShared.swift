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

/// 常见对手国家/地区名 → ISO 3166-1 alpha-2，用于生成国旗 emoji；查不到就不挂旗
private let sportCountryCodes: [String: String] = [
    "中国": "CN", "加拿大": "CA", "美国": "US", "墨西哥": "MX", "哥斯达黎加": "CR", "巴拿马": "PA",
    "洪都拉斯": "HN", "牙买加": "JM", "特立尼达和多巴哥": "TT", "波多黎各": "PR", "古巴": "CU",
    "巴西": "BR", "阿根廷": "AR", "乌拉圭": "UY", "哥伦比亚": "CO", "智利": "CL", "秘鲁": "PE",
    "厄瓜多尔": "EC", "委内瑞拉": "VE", "巴拉圭": "PY", "玻利维亚": "BO",
    "日本": "JP", "韩国": "KR", "朝鲜": "KP", "伊朗": "IR", "伊拉克": "IQ", "澳大利亚": "AU",
    "新西兰": "NZ", "乌兹别克斯坦": "UZ", "哈萨克斯坦": "KZ", "塔吉克斯坦": "TJ", "吉尔吉斯斯坦": "KG",
    "土库曼斯坦": "TM", "印度尼西亚": "ID", "巴勒斯坦": "PS", "巴林": "BH", "泰国": "TH",
    "菲律宾": "PH", "越南": "VN", "马尔代夫": "MV", "马来西亚": "MY", "黎巴嫩": "LB",
    "沙特阿拉伯": "SA", "卡塔尔": "QA", "阿联酋": "AE", "阿曼": "OM", "科威特": "KW",
    "约旦": "JO", "叙利亚": "SY", "也门": "YE", "印度": "IN", "孟加拉国": "BD", "斯里兰卡": "LK",
    "尼泊尔": "NP", "巴基斯坦": "PK", "蒙古": "MN", "缅甸": "MM", "柬埔寨": "KH", "老挝": "LA",
    "新加坡": "SG", "关岛": "GU", "中国香港": "HK", "中国澳门": "MO",
    "意大利": "IT", "法国": "FR", "西班牙": "ES", "德国": "DE", "葡萄牙": "PT", "荷兰": "NL",
    "比利时": "BE", "英格兰": "GB", "苏格兰": "GB", "威尔士": "GB", "爱尔兰": "IE", "瑞士": "CH",
    "奥地利": "AT", "瑞典": "SE", "挪威": "NO", "丹麦": "DK", "芬兰": "FI", "冰岛": "IS",
    "波兰": "PL", "捷克": "CZ", "斯洛伐克": "SK", "匈牙利": "HU", "罗马尼亚": "RO", "保加利亚": "BG",
    "塞尔维亚": "RS", "克罗地亚": "HR", "斯洛文尼亚": "SI", "波黑": "BA", "黑山": "ME",
    "北马其顿": "MK", "阿尔巴尼亚": "AL", "希腊": "GR", "土耳其": "TR", "乌克兰": "UA",
    "俄罗斯": "RU", "白俄罗斯": "BY", "立陶宛": "LT", "拉脱维亚": "LV", "爱沙尼亚": "EE",
    "格鲁吉亚": "GE", "亚美尼亚": "AM", "阿塞拜疆": "AZ", "塞浦路斯": "CY", "以色列": "IL",
    "南非": "ZA", "尼日利亚": "NG", "加纳": "GH", "喀麦隆": "CM", "塞内加尔": "SN", "摩洛哥": "MA",
    "突尼斯": "TN", "阿尔及利亚": "DZ", "埃及": "EG", "马里": "ML", "布基纳法索": "BF",
    "几内亚": "GN", "科特迪瓦": "CI", "民主刚果": "CD", "刚果": "CG", "安哥拉": "AO",
    "莫桑比克": "MZ", "津巴布韦": "ZW", "赞比亚": "ZM", "肯尼亚": "KE", "坦桑尼亚": "TZ",
    "乌干达": "UG", "卢旺达": "RW", "埃塞俄比亚": "ET", "苏丹": "SD", "利比亚": "LY",
    "毛里塔尼亚": "MR", "尼日尔": "NE", "乍得": "TD", "马拉维": "MW", "马达加斯加": "MG",
    "毛里求斯": "MU", "塞舌尔": "SC", "科摩罗": "KM", "莱索托": "LS", "斯威士兰": "SZ",
    "博茨瓦纳": "BW", "纳米比亚": "NA", "佛得角": "CV", "冈比亚": "GM", "塞拉利昂": "SL",
    "利比里亚": "LR", "多哥": "TG", "贝宁": "BJ", "赤道几内亚": "GQ", "加蓬": "GA",
    "圣多美和普林西比": "ST", "几内亚比绍": "GW", "布隆迪": "BI", "南苏丹": "SS", "索马里": "SO",
    "吉布提": "DJ", "厄立特里亚": "ER", "斐济": "FJ", "巴布亚新几内亚": "PG", "所罗门群岛": "SB",
    "瓦努阿图": "VU", "萨摩亚": "WS", "汤加": "TO", "塔希提": "PF", "新喀里多尼亚": "NC",
]

/// 国家名 → 国旗 emoji（区域指示符字母）
func sportCountryFlag(_ name: String) -> String? {
    guard let code = sportCountryCodes[name] else { return nil }
    let scalars = code.unicodeScalars.compactMap { UnicodeScalar(0x1F1E6 + $0.value - 65) }
    guard scalars.count == 2 else { return nil }
    return String(String.UnicodeScalarView(scalars))
}

/// 小组件一行要显示的内容
struct SportWidgetRow {
    let emoji: String
    let headline: String      // 中卡：中国男篮 🇨🇳 vs 卡塔尔男篮 🇶🇦 / 乒乓球赛事名
    let compact: String       // 小卡：男篮 🇨🇳 vs 卡塔尔 🇶🇦 / 乒乓球赛事名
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
            // 队别后缀：中国男篮 → 男篮；对手也补同类后缀（卡塔尔 → 卡塔尔男篮）
            let team = (item.team?.isEmpty == false) ? item.team! : name
            let suffix = String(team.suffix(2))
            let ownFlag = sportCountryFlag("中国").map { " " + $0 } ?? ""
            let ownFull = team + ownFlag
            let ownShort = suffix + (sportCountryFlag("中国") ?? "")

            func oppText(short: Bool) -> String? {
                guard let opp = item.opp, !opp.isEmpty else { return nil }
                // 复合占位对手（如「南非/委内瑞拉（附加赛2胜者）」）原样显示，不挂旗不补后缀
                if opp.contains("/") || opp.contains("（") { return opp }
                var base = opp
                if base.hasSuffix(suffix) { base = String(base.dropLast(suffix.count)) }
                let flag = sportCountryFlag(base) ?? ""
                return base + (short ? "" : suffix) + (short ? flag : (flag.isEmpty ? "" : " " + flag))
            }

            let headline: String
            let compact: String
            if let full = oppText(short: false), let short = oppText(short: true) {
                headline = ownFull + " vs " + full
                compact = ownShort + " vs " + short
            } else {
                headline = item.title ?? "赛程待定"
                compact = headline
            }
            return SportWidgetRow(emoji: emoji, headline: headline, compact: compact,
                                  sub: item.title, date: start, endDate: nil,
                                  timeText: item.time, live: start <= now)
        }
    }
    return SportWidgetRow(emoji: emoji, headline: "暂无赛程", compact: "暂无赛程",
                          sub: nil, date: nil, endDate: nil, timeText: nil, live: false)
}

/// 乒乓球：闭幕日还没过的最早一项；赛期内算「进行中」
func sportWidgetNextPp(_ events: [SportWidgetPp], at now: Date) -> SportWidgetRow {
    let today = SportWidgetTime.calendar.startOfDay(for: now)
    for e in events.sorted(by: { ($0.start ?? "") < ($1.start ?? "") }) {
        guard let s = SportWidgetTime.day(e.start),
              let en = SportWidgetTime.day(e.end) else { continue }
        if en >= today {
            let title = e.name ?? "赛事待定"
            // 小卡去年份（右上角已有年份），避免长赛事名截断
            let shortTitle = title.replacingOccurrences(of: #" ?20\d{2}$"#, with: "", options: .regularExpression)
            return SportWidgetRow(emoji: "🏓", headline: title, compact: shortTitle,
                                  sub: e.venue, date: s, endDate: en, timeText: nil,
                                  live: s <= today && today <= en)
        }
    }
    return SportWidgetRow(emoji: "🏓", headline: "暂无赛程", compact: "暂无赛程",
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