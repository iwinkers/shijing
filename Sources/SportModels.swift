import AppKit

// MARK: - 宽松 JSON 值（兼容 null / 数字 / 字符串混合的球员行）

enum JSONValue: Decodable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode(Double.self) { self = .number(v); return }
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode([JSONValue].self) { self = .array(v); return }
        if let v = try? c.decode([String: JSONValue].self) { self = .object(v); return }
        self = .null
    }

    var string: String? {
        switch self {
        case .string(let v): return v
        case .number(let v):
            return v.rounded() == v ? String(Int(v)) : String(v)
        case .bool(let v): return v ? "true" : "false"
        case .null: return nil
        default: return nil
        }
    }
    var int: Int? {
        switch self {
        case .number(let v): return Int(v)
        case .string(let v): return Int(v)
        default: return nil
        }
    }
    var arr: [JSONValue]? { if case .array(let v) = self { return v }; return nil }
    var obj: [String: JSONValue]? { if case .object(let v) = self { return v }; return nil }

    var any: Any {
        switch self {
        case .string(let v): return v
        case .number(let v): return v
        case .bool(let v): return v
        case .array(let v): return v.map { $0.any }
        case .object(let v): return v.mapValues { $0.any }
        case .null: return NSNull()
        }
    }
}

func str(_ v: JSONValue?) -> String? { v?.string }
func strArray(_ v: JSONValue?) -> [String]? { v?.arr?.compactMap { $0.string } }
func strRow(_ v: JSONValue?) -> [String?]? { v?.arr?.map { $0.string } }
func strGrid(_ v: JSONValue?) -> [[String?]]? { v?.arr?.compactMap { strRow($0) } }

// MARK: - 模型

struct MatchEvent: Decodable {
    let m: String?; let side: String?; let tag: String?; let tx: String?
}

struct MatchDetail: Decodable {
    let stats: [[String?]]?
    let lineup: Lineup?
    let subs: Subs?
    let events: [MatchEvent]?
    let notes: [String]?
    let quarters: String?
    let attendance: String?
    let formation: Formation?
    let value: ValueCmp?
    let age: AgeCmp?
}

struct Lineup: Decodable { let cn: [[String?]]?; let op: [[String?]]? }
struct Subs: Decodable { let cn: [String]?; let op: [String]? }
struct Formation: Decodable { let cn: String?; let op: String? }
struct ValueCmp: Decodable { let cn: String?; let op: String?; let note: String? }
struct AgeCmp: Decodable { let cn: String?; let op: String? }

struct Match: Decodable {
    let date: String?; let cat: String?; let team: String?; let title: String?
    let opp: String?; let score: String?; let res: String?; let venue: String?
    let time: String?; let note: String?; let medal: String?
    let detail: MatchDetail?
}

struct News: Decodable {
    let cat: String?; let date: String?; let title: String?
    let src: String?; let url: String?; let img: String?
}

struct PpFinal: Decodable { let label: String?; let date: String?; let time: String? }
struct PpSquad: Decodable { let label: String?; let players: [String]? }
struct PpRoundRow: Decodable { let r: String?; let txt: String? }
struct PpRound: Decodable { let label: String?; let rs: [PpRoundRow]? }

struct PpEvent: Decodable {
    let id: String?; let name: String?; let acc: String?; let venue: String?
    let start: String?; let end: String?; let status: String?; let note: String?
    let finals: [PpFinal]?; let squad: [PpSquad]?; let rounds: [PpRound]?
}

struct SquadGroup: Decodable { let label: String?; let list: [[String?]]? }
struct Squad: Decodable { let name: String?; let coach: String?; let meta: String?; let groups: [SquadGroup]? }

struct Rank: Decodable {
    let team: String?; let org: String?; let rank: Int?
    let upd: String?; let note: String?; let sport: String?
}

struct PpRankEntry: Decodable {
    let r: Int?; let cn: String?; let en: String?; let asName: String?
    let pts: Int?; let ch: String?; let f: String?
    enum CodingKeys: String, CodingKey { case r, cn, en, pts, ch, f; case asName = "as" }
}

struct PpRankEvent: Decodable {
    let key: String?; let name: String?; let note: String?; let list: [PpRankEntry]?
}

struct BoxMeta: Decodable { let date: String?; let title: String?; let venue: String?; let q: [String]? }
struct BoxTeam: Decodable {
    let name: String?; let crest: String?; let score: Int?
    let win: Bool?; let logo: String?
    let starters: [[String?]]?; let bench: [[String?]]?; let total: [String?]?
}
struct BoxGame: Decodable {
    let meta: BoxMeta?; let por: BoxTeam?; let away: BoxTeam?
}

struct YangSchedule: Decodable {
    let date: String?; let cat: String?; let home: Bool?; let opp: String?
    let abbr: String?; let venue: String?; let finished: Bool?
    let score: String?; let res: String?; let box: BoxGame?; let yang: String?
}

struct BoxScore: Decodable { let cn: [[String?]]?; let op: [[String?]]? }
struct BoxPM: Decodable { let cn: [Int?]?; let op: [Int?]? }

// MARK: - 数据加载与派生

@MainActor
final class DataStore {
    static let shared = DataStore()

    private(set) var matches: [Match] = []
    private(set) var news: [News] = []
    private(set) var ppEvents: [PpEvent] = []
    private(set) var ranks: [Rank] = []
    private(set) var squads: [String: Squad] = [:]
    private(set) var ppRankEvents: [PpRankEvent] = []
    private(set) var yangSched: [YangSchedule] = []
    private(set) var boxScores: [String: BoxScore] = [:]
    private(set) var boxPM: [String: BoxPM] = [:]
    private(set) var ppRankAsof: String = ""
    private(set) var cnFlag: String = "🇨🇳"
    private(set) var flagCodes: [String: String] = [:]
    private(set) var flagAlias: [String: String] = [:]
    private(set) var yangPhoto: String = ""
    private(set) var resLabel: [String: String] = [:]
    private(set) var catLabel: [String: String] = [:]
    private(set) var ppGroups: [String: PpGroup] = [:]

    struct PpGroup: Decodable { let name: String?; let ids: [String]? }

    /// 当前数据里最新一条体育消息的日期：远端内容比它新才值得替换
    private(set) var newsStamp: Date = .distantPast
    /// 体育消息内容指纹（条数 + 标题摘要）：同一天又追加了新条目时，日期不变但指纹会变
    private(set) var newsSignature: String = ""
    /// 远端体育数据地址：和新闻同一个仓库，体育内容更新只要换 data/sport.json，不必重新发版
    static let remoteURLs = [
        "https://ghproxy.net/https://raw.githubusercontent.com/iwinkers/shijing/main/data/sport.json",
        "https://cdn.jsdelivr.net/gh/iwinkers/shijing@main/data/sport.json",
        "https://raw.githubusercontent.com/iwinkers/shijing/main/data/sport.json",
    ]
    private var isRefreshingRemote = false
    private var lastRemoteAttempt: Date = .distantPast
    /// 首次成功连上体育数据源前，相对内置包的历史差异只用于建立基线，不发更新通知。
    private var remoteBaselineSeeded = UserDefaults.standard.bool(forKey: "sportRemoteBaselineSeeded.v1")
    private static let cacheURL: URL? = {
        let fm = FileManager.default
        guard let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("市井", isDirectory: true) else { return nil }
        try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("sport-cache.json")
    }()
    /// 队名带国旗的结果缓存：队名高度重复，后缀剥离循环不必每次重跑（仅主线程调用）
    private var flaggedCache: [String: String] = [:]

    private init() { load() }

    private func load() {
        guard let url = Bundle.main.url(forResource: "data", withExtension: "json", subdirectory: "data"),
              let bundleData = try? Data(contentsOf: url) else {
            NSLog("✗ data.json 未找到"); return
        }

        // 上次成功拉取的远端包比安装包内置数据新时，优先用本地缓存，
        // 避免每次冷启动都把“内置旧包 → 线上累计差异”误判成本次新增。
        var selectedData = bundleData
        if let cacheURL = Self.cacheURL,
           let cacheData = try? Data(contentsOf: cacheURL),
           let bundleRoot = Self.rootObject(from: bundleData),
           let cacheRoot = Self.rootObject(from: cacheData) {
            let bundleStamp = Self.latestNewsDate(in: bundleRoot)
            let cacheStamp = Self.latestNewsDate(in: cacheRoot)
            let sameDayButChanged = cacheStamp == bundleStamp && cacheStamp > .distantPast
                && Self.newsSignature(in: cacheRoot) != Self.newsSignature(in: bundleRoot)
            if cacheStamp > bundleStamp || sameDayButChanged {
                selectedData = cacheData
            }
        }

        if !apply(selectedData) { NSLog("✗ data.json 解析失败"); return }
        // 缓存缺失或损坏时也把当前选中的内置/缓存数据落盘，保证后续有稳定的本地比较基线。
        if let cacheURL = Self.cacheURL {
            try? selectedData.write(to: cacheURL, options: .atomic)
        }
        // 桌面小组件：先用当前数据垫一份快照，远端拉到新数据后会再覆盖
        DispatchQueue.global(qos: .utility).async { writeSportWidgetSnapshot(sportJSON: selectedData) }
    }

    private static func rootObject(from data: Data) -> [String: JSONValue]? {
        try? JSONDecoder().decode([String: JSONValue].self, from: data)
    }

    /// 解码整包数据并替换内存里的内容；成功返回 true
    @discardableResult
    private func apply(_ data: Data) -> Bool {
        guard let root = try? JSONDecoder().decode([String: JSONValue].self, from: data) else { return false }
        apply(root: root)
        return true
    }

    private func apply(root: [String: JSONValue]) {
        matches = decode([Match].self, root["RAW_DATA"]) ?? []
        // 体育消息只留最近两个月：12 月时删掉 10 月及更早，1 月时删掉 11 月及更早
        let allNews = decode([News].self, root["NEWS"]) ?? []
        news = allNews.filter { Self.inRetention($0.date) }
        newsStamp = allNews.compactMap { $0.date.flatMap(Self.stampParser.date(from:)) }.max() ?? .distantPast
        newsSignature = Self.newsSignature(in: root)
        ppEvents = decode([PpEvent].self, root["PP_CAL"]) ?? []
        ranks = decode([Rank].self, root["RANKS"]) ?? []
        squads = decode([String: Squad].self, root["SQUADS"]) ?? [:]
        ppRankEvents = decode([PpRankEvent].self, root["PP_RANKS"]) ?? []
        yangSched = decode([YangSchedule].self, root["YANG_SCHED"]) ?? []
        boxScores = decode([String: BoxScore].self, root["BOXSCORES"]) ?? [:]
        boxPM = decode([String: BoxPM].self, root["BOXPM"]) ?? [:]
        ppGroups = decode([String: PpGroup].self, root["PP_GROUPS"]) ?? [:]
        ppRankAsof = str(root["PP_RANK_ASOF"]) ?? ""
        cnFlag = str(root["CN_FLAG"]) ?? "🇨🇳"
        flagCodes = decode([String: String].self, root["FLAGS"]) ?? [:]
        flagAlias = decode([String: String].self, root["FLAG_ALIAS"]) ?? [:]
        yangPhoto = str(root["YANG_PHOTO"]) ?? ""
        resLabel = decode([String: String].self, root["RES"]) ?? [:]
        catLabel = decode([String: String].self, root["CAT"]) ?? [:]
        // 数据换新：日历的「哪天有赛事」缓存和乒乓球/足篮按日缓存都要作废
        eventDaysCache = nil
        ppDayCache.removeAll()
        matchDayCache.removeAll()
    }

    private static let stampParser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    // MARK: - 远端刷新

    /// 后台比对远端体育数据：比手上的新才替换，并广播让体育面板重建
    /// - Parameter force: 手动点刷新时传 true，不受 10 分钟节流限制
    func refreshRemote(force: Bool = false) {
        guard !isRefreshingRemote else { return }
        if !force, Date().timeIntervalSince(lastRemoteAttempt) < 10 * 60 { return }
        isRefreshingRemote = true
        lastRemoteAttempt = Date()
        // 首次成功连接远端前，远端相对内置包的差异是历史累计内容，只建立基线，不弹通知。
        let suppressInitialDeltaNotification = !remoteBaselineSeeded
        Task { @MainActor in
            defer { self.isRefreshingRemote = false }
            var bestRoot: [String: JSONValue]?
            var bestData: Data?
            var bestStamp = self.newsStamp
            var receivedValidResponse = false
            let currentSignature = self.newsSignature
            await withTaskGroup(of: Data.self) { group in
                for url in DataStore.remoteURLs {
                    group.addTask { await DataStore.download(url) ?? Data() }
                }
                for await data in group where !data.isEmpty {
                    guard let root = try? JSONDecoder().decode([String: JSONValue].self, from: data)
                    else { continue }
                    receivedValidResponse = true
                    let stamp = DataStore.latestNewsDate(in: root)
                    // 日期更新，或同一天又追加了条目（指纹变了）都要替换，
                    // 否则当天的新稿子会被「日期不比手上新」挡掉
                    let sameDayButChanged = stamp == bestStamp && stamp > .distantPast
                        && DataStore.newsSignature(in: root) != currentSignature
                    if stamp > bestStamp || sameDayButChanged {
                        bestStamp = stamp
                        bestRoot = root
                        bestData = data
                    }
                }
            }
            if receivedValidResponse && !self.remoteBaselineSeeded {
                self.remoteBaselineSeeded = true
                UserDefaults.standard.set(true, forKey: "sportRemoteBaselineSeeded.v1")
            }
            guard let root = bestRoot else { return }
            let oldNews = self.news
            self.apply(root: root)
            // 体育数据换新：持久化远端包，下次冷启动以它为基线；桌面小组件快照同步重写。
            if let fresh = bestData {
                if let cacheURL = Self.cacheURL {
                    try? fresh.write(to: cacheURL, options: .atomic)
                }
                DispatchQueue.global(qos: .utility).async { writeSportWidgetSnapshot(sportJSON: fresh) }
            }
            NotificationCenter.default.post(name: .sportDataUpdated, object: nil)
            NSLog("✓ 体育数据已更新到 %@（%d 条）", DateParsing.stamp.string(from: bestStamp), self.news.count)
            // 通知按条目指纹计算实际新增；删除旧稿、修订正文或数组净变化都不影响新增数。
            let added = DataStore.addedNewsCount(from: oldNews, to: self.news)
            if added > 0 && !suppressInitialDeltaNotification {
                Notifier.shared.post(key: "sport", title: "市井 · 体育有更新",
                                     body: "新增 \(added) 条消息")
            } else if added > 0 {
                NSLog("体育首次建立远端基线，忽略历史差异 %d 条通知", added)
            }
        }
    }

    /// 计算新数据中实际多出的体育消息条数。
    /// 用多重集合而不是 Set：同一标题/日期若在数据里出现多次，重复条目也能按次数计入。
    static func addedNewsCount(from old: [News], to new: [News]) -> Int {
        var remaining: [String: Int] = [:]
        remaining.reserveCapacity(old.count)
        for item in old {
            let key = newsIdentity(item)
            remaining[key, default: 0] += 1
        }

        var added = 0
        for item in new {
            let key = newsIdentity(item)
            if let count = remaining[key], count > 0 {
                remaining[key] = count - 1
            } else {
                added += 1
            }
        }
        return added
    }

    /// 体育消息的稳定身份：优先用日期（精确到天）+ 归一化标题；两者缺失时才退回链接。
    /// 不直接用数组下标或总条数，避免删除旧稿、插入排序变化造成误判。
    static func newsIdentity(_ item: News) -> String {
        let day = String((item.date ?? "").prefix(10))
        let title = (item.title ?? "")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined()

        if !day.isEmpty || !title.isEmpty {
            return "dt|\(day)|\(title)"
        }

        let url = (item.url ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return "url|\(url)"
    }

    /// NEWS 数组的内容指纹：条数 + 排序后标题串的 FNV 哈希，日期相同也能识别出追加/修订
    static func newsSignature(in root: [String: JSONValue]) -> String {
        guard let v = root["NEWS"],
              let data = try? JSONSerialization.data(withJSONObject: v.any, options: .fragmentsAllowed),
              let list = try? JSONDecoder().decode([News].self, from: data) else { return "" }
        let blob = list.map { ($0.date ?? "") + "|" + ($0.title ?? "") }.sorted().joined(separator: "\n")
        var h: UInt64 = 0xcbf29ce484222325
        for b in blob.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return "\(list.count)-\(String(h, radix: 16))"
    }

    /// 数据包里的最新体育消息日期（不落库，只用来比新旧）
    private static func latestNewsDate(in root: [String: JSONValue]) -> Date {
        guard let v = root["NEWS"],
              let data = try? JSONSerialization.data(withJSONObject: v.any, options: .fragmentsAllowed),
              let list = try? JSONDecoder().decode([News].self, from: data) else { return .distantPast }
        return list.compactMap { $0.date.flatMap(stampParser.date(from:)) }.max() ?? .distantPast
    }

    /// 单个地址拉数据：带时间戳 + 禁用缓存，失败返回 nil
    private nonisolated static func download(_ urlString: String) async -> Data? {
        let sep = urlString.contains("?") ? "&" : "?"
        guard let url = URL(string: urlString + sep + "t=\(Int(Date().timeIntervalSince1970))") else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        do {
            let (data, resp) = try await URLSession.shared.data(for: request)
            guard (resp as? HTTPURLResponse)?.statusCode ?? 200 == 200, data.count > 1024 else { return nil }
            return data
        } catch {
            return nil
        }
    }

    // MARK: - 国旗

    /// 两位国家代码 → 国旗 emoji
    static func flagEmoji(_ code: String) -> String {
        let lower = code.lowercased()
        guard lower.count == 2 else { return "" }
        var scalars = String.UnicodeScalarView()
        for ch in lower.unicodeScalars {
            guard let base = UnicodeScalar(0x1F1E6), ch.value >= 97, ch.value <= 122 else { return "" }
            scalars.append(UnicodeScalar(base.value + ch.value - 97)!)
        }
        return String(scalars)
    }

    /// 队名 → 国旗；未收录（俱乐部、待定组合等）返回空
    private func flagForOne(_ raw: String) -> String {
        var n = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = n.range(of: "（") { n = String(n[..<r.lowerBound]) }
        n = n.replacingOccurrences(of: " ", with: "")
        // 去掉年龄段/性别后缀：中国台北U15、日本U17女足、澳大利亚U16
        var changed = true
        while changed {
            changed = false
            for suf in ["女足", "男足", "女篮", "男篮", "女排", "男排", "女子", "男子", "女队", "男队",
                        "U23", "U21", "U20", "U19", "U17", "U16", "U15", "U14"] where n.hasSuffix(suf) && n.count > suf.count {
                n = String(n.dropLast(suf.count))
                changed = true
            }
        }
        // 中国台北：不挂旗，保持中性
        if n.hasPrefix("中国台北") || n.hasPrefix("中华台北") { return "" }
        var code = flagCodes[n] ?? flagAlias[n]
        // 「中国男篮」「中国U20男足」这类队名去掉项目后缀后落到「中国」
        if code == nil, n.hasPrefix("中国"), n.count > 2 { code = flagCodes["中国"] }
        guard let code else { return "" }
        return Self.flagEmoji(code)
    }

    /// 队名带国旗：复合对手（南非/委内瑞拉）逐段挂旗
    func flagged(_ name: String?) -> String {
        guard let name, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return name ?? "" }
        if let hit = flaggedCache[name] { return hit }
        let result: String
        if name.contains("/") {
            result = name.split(separator: "/", omittingEmptySubsequences: false)
                .map { part -> String in
                    let s = String(part)
                    return flagForOne(s) + s
                }
                .joined(separator: "/")
        } else {
            result = flagForOne(name) + name
        }
        if flaggedCache.count < 500 { flaggedCache[name] = result }
        return result
    }

    /// 保留截止日：上个月 1 日 0 点。早于它的体育消息不再显示（12 月删 10 月，1 月删 11 月）
    private static var retentionCutoff: Date {
        let cal = Calendar.current
        let now = Date()
        let startOfMonth = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? now
        return cal.date(byAdding: .month, value: -1, to: startOfMonth) ?? startOfMonth
    }

    private static let newsDateParser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// 消息是否还在保留期内；没有日期的消息一律保留
    static func inRetention(_ dateString: String?) -> Bool {
        guard let s = dateString, !s.isEmpty else { return true }
        guard let d = newsDateParser.date(from: String(s.prefix(10))) else { return true }
        return d >= retentionCutoff
    }

    private func decode<T: Decodable>(_ type: T.Type, _ v: JSONValue?) -> T? {
        guard let v = v else { return nil }
        guard let data = try? JSONSerialization.data(withJSONObject: v.any, options: .fragmentsAllowed) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    // MARK: - 派生筛选

    /// 按导航栏目过滤赛程
    func matches(for nav: String) -> [Match] {
        matches.filter { Self.teamFilter($0, nav: nav) }
    }

    static func teamFilter(_ m: Match, nav: String) -> Bool {
        switch nav {
        case "foot": return m.team == "中国男足" || m.team == "中国女足"
        case "basket": return m.team == "中国男篮" || m.team == "中国女篮"
        case "u": return (m.team ?? "").contains("U")
        default: return true
        }
    }

    func squadKeys(for nav: String) -> [String] {
        switch nav {
        case "foot": return ["mfoot", "wfoot"]
        case "basket": return ["mbasket", "wbasket"]
        case "u": return ["u"]
        default: return []
        }
    }

    /// 比赛是否进行中（开赛起 3 小时窗口）
    /// 格式化器复用：赛程渲染时每场都调 isLive，逐次新建 DateFormatter 初始化很贵，会拖慢切栏目
    private static let liveFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.timeZone = TimeZone(identifier: "Asia/Shanghai")
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return fmt
    }()

    static func isLive(_ m: Match) -> Bool {
        guard m.res == "todo", let d = m.date, let t = m.time else { return false }
        guard let start = liveFormatter.date(from: d + " " + t + ":00") else { return false }
        let end = start.addingTimeInterval(3 * 3600)
        let now = Date()
        return now >= start && now < end
    }

    /// 按状态分组：进行中 / 待赛 / 已完，保持网页排序口径
    func grouped(_ list: [Match]) -> (live: [Match], todo: [Match], done: [Match]) {
        let live = list.filter { Self.isLive($0) }.sorted { key($0) < key($1) }
        let todo = list.filter { $0.res == "todo" && !Self.isLive($0) }.sorted { key($0) < key($1) }
        let done = list.filter { $0.res != "todo" }.sorted { key($0) > key($1) }
        return (live, todo, done)
    }

    private func key(_ m: Match) -> String { (m.date ?? "") + (m.time ?? "") }

    /// 乒乓球分组
    func ppEvents(group: String) -> [PpEvent] {
        guard let ids = ppGroups[group]?.ids else { return [] }
        return ppEvents.filter { $0.id.map { ids.contains($0) } ?? false }
    }

    static func ppStatus(_ e: PpEvent) -> (label: String, sub: String) {
        switch e.status {
        case "done": return ("已完成", "结束")
        case "live", "ongoing": return ("进行中", "正在进行")
        default: return ("即将开始", "未开始")
        }
    }

    /// 某日（YYYY-MM-DD）的足球篮球比赛（按日缓存：日历 31 个日期格各查一次，不缓存就重复全量扫描 31 遍）
    func matches(on day: String) -> [Match] {
        if let cached = matchDayCache[day] { return cached }
        let result = matches.filter { $0.date == day }
        matchDayCache[day] = result
        return result
    }
    /// 某日乒乓球赛事（结果按日缓存，日历来回翻月/点日期不用重复解析日期）
    func ppEvents(on day: String) -> [PpEvent] {
        if let cached = ppDayCache[day] { return cached }
        let result = ppEvents.filter {
            guard let s = $0.start, let e = $0.end,
                  let sd = DateFormatter.short.date(from: s),
                  let ed = DateFormatter.short.date(from: e),
                  let d = DateFormatter.short.date(from: day) else { return false }
            return d >= sd && d <= ed
        }
        ppDayCache[day] = result
        return result
    }

    private var ppDayCache: [String: [PpEvent]] = [:]
    private var matchDayCache: [String: [Match]] = [:]

    /// 有赛事的日期集合，算一次缓存起来；数据换新时（apply）会把缓存清掉，
    /// 否则日历会一直停在旧数据上（此前 lazy 只算一次，远端刷新后日历是空的）
    private var eventDaysCache: Set<String>?

    var eventDays: Set<String> {
        if let cache = eventDaysCache { return cache }
        var days = Set<String>()
        for m in matches where !(m.date ?? "").isEmpty { days.insert(m.date!) }
        let cal = Calendar.current
        for e in ppEvents {
            guard let s = e.start, let en = e.end,
                  let sd = DateFormatter.short.date(from: s),
                  let ed = DateFormatter.short.date(from: en) else { continue }
            var d = sd
            var guardCount = 0
            while d <= ed && guardCount < 400 {
                days.insert(DateFormatter.short.string(from: d))
                d = cal.date(byAdding: .day, value: 1, to: d) ?? ed.addingTimeInterval(1)
                guardCount += 1
            }
        }
        eventDaysCache = days
        return days
    }

    func hasEvents(on day: String) -> Bool { eventDays.contains(day) }
}

extension DateFormatter {
    static let short: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}
