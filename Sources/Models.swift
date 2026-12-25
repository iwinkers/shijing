import Foundation

// MARK: - 栏目定义

struct CategoryInfo: Identifiable, Hashable {
    let key: String
    let title: String
    let symbol: String

    var id: String { key }

    static let all: [CategoryInfo] = [
        .init(key: "today-news",        title: "今日要闻",       symbol: "newspaper"),
        .init(key: "tesla-apple",       title: "苹果和特斯拉",   symbol: "car.side.air.circulate"),
        .init(key: "ukraine-war",       title: "苏里亚克和渔夫", symbol: "map"),
        .init(key: "cross-strait",      title: "海峡两岸",       symbol: "globe.asia.australia"),
        .init(key: "santi",             title: "刘慈欣",         symbol: "sparkles.tv"),
        .init(key: "streaming-movies",  title: "流媒体上新",     symbol: "play.rectangle.on.rectangle"),
        .init(key: "mac-oss",           title: "Mac 开源",       symbol: "terminal"),
        .init(key: "ios-free-apps",     title: "iOS 限免",       symbol: "gift")
    ]

    static func info(for key: String) -> CategoryInfo? {
        all.first { $0.key == key }
    }

    static func title(for key: String) -> String {
        if key == "rss" { return "RSS" }
        return info(for: key)?.title ?? key
    }

    static func symbol(for key: String) -> String {
        info(for: key)?.symbol ?? "doc.text"
    }
}

// MARK: - 新闻条目

struct NewsItem: Codable, Identifiable, Hashable {
    var id: String
    var category: String
    var title: String
    var summary: String
    var content: String
    var sourceUrl: String
    var publishDate: String
    var sourceName: String

    private enum K: String, CodingKey {
        case id, category, title, summary, content
        case sourceUrl, source_url, sourceName, source_name, publishDate, publish_date, cover_image
    }

    init(id: String = UUID().uuidString,
         category: String,
         title: String,
         summary: String,
         content: String,
         sourceUrl: String,
         publishDate: String,
         sourceName: String) {
        self.id = id
        self.category = category
        self.title = title
        self.summary = summary
        self.content = content
        self.sourceUrl = sourceUrl
        self.publishDate = publishDate
        self.sourceName = sourceName
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        func str(_ keys: [K]) -> String {
            for k in keys {
                if let v = try? c.decode(String.self, forKey: k) { return v }
                if let v = try? c.decode(Int.self, forKey: k) { return String(v) }
                if let v = try? c.decode(Double.self, forKey: k) { return String(v) }
            }
            return ""
        }
        id = str([.id])
        if id.isEmpty { id = UUID().uuidString }
        category = str([.category])
        title = str([.title])
        summary = str([.summary])
        content = str([.content])
        sourceUrl = str([.sourceUrl, .source_url])
        publishDate = str([.publishDate, .publish_date])
        sourceName = str([.sourceName, .source_name])
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: K.self)
        try c.encode(id, forKey: .id)
        try c.encode(category, forKey: .category)
        try c.encode(title, forKey: .title)
        try c.encode(summary, forKey: .summary)
        try c.encode(content, forKey: .content)
        try c.encode(sourceUrl, forKey: .sourceUrl)
        try c.encode(publishDate, forKey: .publishDate)
        try c.encode(sourceName, forKey: .sourceName)
    }

    var date: Date? { DateParsing.parse(publishDate) }

    var categoryTitle: String { CategoryInfo.title(for: category) }

    var linkURL: URL? {
        let s = sourceUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        return URL(string: s)
    }

    /// 稳定键：栏目 + 标题 + 发布时间。
    /// 服务端条目的 id 会随重新发布/同步而变，已读状态改用这个键记录，升级 App、重新同步都不会丢。
    var stableKey: String { "\(category)|\(title)|\(publishDate)" }

    /// 去重键：同一篇稿子即使发布时间字符串写法不同（ISO 的 …Z 与 …+08:00），只要落点是同一分钟就算同一条
    var dedupeKey: String {
        if let d = date {
            return "\(category)|\(title)|\(Int(d.timeIntervalSince1970 / 60))"
        }
        return stableKey
    }

    /// 排序权重：日期优先，其次字符串
    var sortKey: (Date, String) {
        (date ?? Date(timeIntervalSince1970: 0), publishDate)
    }
}

// MARK: - 日期解析

enum DateParsing {
    private static let formats: [String] = [
        "yyyy-MM-dd HH:mm:ssZZZZZ",
        "yyyy-MM-dd HH:mm:ss Z",
        "yyyy-MM-dd HH:mm:ssZ",
        "yyyy-MM-dd HH:mm:ss",
        "yyyy-MM-dd'T'HH:mm:ssZZZZZ",
        "yyyy-MM-dd'T'HH:mm:ssZ",
        "yyyy-MM-dd'T'HH:mm:ss.SSSZZZZZ",
        "yyyy-MM-dd'T'HH:mm:ss.SSSZ",
        "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",
        "yyyy-MM-dd'T'HH:mm:ss'Z'",
        "yyyy-MM-dd HH:mm",
        "yyyy-MM-dd"
    ]

    /// 解析器只建一次：DateFormatter 创建开销很大，列表里每行都要取日期
    private static let formatters: [DateFormatter] = formats.map { f in
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(identifier: "Asia/Shanghai")
        df.isLenient = true
        df.dateFormat = f
        return df
    }

    private static let fallback: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(identifier: "Asia/Shanghai")
        df.isLenient = true
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return df
    }()

    /// 同一条时间字符串只解析一次（列表分组、排序、时间标签会反复问同一个值）
    private static let cacheLock = NSLock()
    private static var cache: [String: Date] = [:]
    private static var invalid: Set<String> = []

    static func parse(_ raw: String) -> Date? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }

        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let hit = cache[key] { return hit }
        if invalid.contains(key) { return nil }

        let value = parseUncached(key)
        if let value {
            cache[key] = value
            if cache.count > 4000 { cache.removeAll(keepingCapacity: true) }
        } else {
            invalid.insert(key)
        }
        return value
    }

    private static func parseUncached(_ s0: String) -> Date? {
        var s = s0
        // "…+08" 补齐成 "…+0800"
        if s.hasSuffix("+08") || s.hasSuffix("-08") { s += "00" }
        for df in formatters {
            if let d = df.date(from: s) { return d }
        }
        // 末尾只有 +08 的形式：拆开时区再解析
        if let r = s.range(of: "+0", options: .backwards) {
            let body = String(s[s.startIndex..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
            if let d = fallback.date(from: body) { return d }
        }
        return nil
    }

    static let dayHeader: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.timeZone = TimeZone(identifier: "Asia/Shanghai")
        df.dateFormat = "M月d日 EEEE"
        return df
    }()

    static let timeLabel: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.timeZone = TimeZone(identifier: "Asia/Shanghai")
        df.dateFormat = "HH:mm"
        return df
    }()

    static let fullLabel: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.timeZone = TimeZone(identifier: "Asia/Shanghai")
        df.dateFormat = "yyyy年M月d日 HH:mm"
        return df
    }()

    static let stamp: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.timeZone = TimeZone(identifier: "Asia/Shanghai")
        df.dateFormat = "M月d日 HH:mm"
        return df
    }()

    /// 紧凑日期（侧栏「内容更新至」用）
    static let shortDay: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.timeZone = TimeZone(identifier: "Asia/Shanghai")
        df.dateFormat = "M-d"
        return df
    }()
}
