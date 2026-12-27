import Foundation
import Combine

// MARK: - 订阅源

struct RSSFeed: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var url: String
    var title: String = ""
    var category: String = RSSStore.groupKey
    var enabled: Bool = true
    var lastFetched: Double = 0
    var lastError: String = ""
}

/// 订阅源在 iCloud 上的载荷：源列表 + 每个源的更新时间 + 删除墓碑（url → 删除时间）
struct RSSSyncPayload: Codable {
    var feeds: [RSSFeed] = []
    var updated: [String: Double] = [:]
    var removed: [String: Double] = [:]
}

@MainActor
final class RSSStore: ObservableObject {
    static let shared = RSSStore()

    @Published private(set) var feeds: [RSSFeed] = []
    @Published private(set) var isRefreshing = false

    private let key = "rssFeeds"
    private let updatedKey = "rssFeedUpdated"
    private let removedKey = "rssFeedRemoved"

    /// 每个源最后一次改动（新增/启停/改名）的时间，用于双向合并时判断谁新
    private var updated: [String: Double] = [:]
    /// 删除墓碑：url → 删除时间，保证在一台机器上删掉的源不会被另一台又同步回来
    private var removed: [String: Double] = [:]
    /// 正在套用云端结果时不再回推，避免自激
    private var applyingCloud = false

    /// 订阅源内容统一归到这个分组（不进新闻栏目）
    nonisolated static let groupKey = "rss"

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let list = try? JSONDecoder().decode([RSSFeed].self, from: data) {
            feeds = list
        }
        if let data = UserDefaults.standard.data(forKey: updatedKey),
           let dict = try? JSONDecoder().decode([String: Double].self, from: data) {
            updated = dict
        }
        if let data = UserDefaults.standard.data(forKey: removedKey),
           let dict = try? JSONDecoder().decode([String: Double].self, from: data) {
            removed = dict
        }
        // 旧版按新闻栏目归类，统一改挂到 RSS 分组，并迁移已入库条目
        var changed = false
        for i in feeds.indices where feeds[i].category != RSSStore.groupKey {
            let old = feeds[i].category
            feeds[i].category = RSSStore.groupKey
            changed = true
            _ = old
        }
        if changed { persist() }
        let titles = feeds.map(\.title).filter { !$0.isEmpty }
        for t in titles {
            NewsStore.shared.retag(category: RSSStore.groupKey, sourceName: t)
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(feeds) {
            UserDefaults.standard.set(data, forKey: key)
        }
        if let data = try? JSONEncoder().encode(updated) {
            UserDefaults.standard.set(data, forKey: updatedKey)
        }
        if let data = try? JSONEncoder().encode(removed) {
            UserDefaults.standard.set(data, forKey: removedKey)
        }
        if !applyingCloud { CloudSync.shared.localDidChange() }
    }

    /// 记一次本地改动时间（新增、启停、改名都算），并抵消曾经的删除墓碑
    private func touch(_ url: String) {
        updated[url] = Date().timeIntervalSince1970
        removed[url] = nil
    }

    // MARK: 增删改

    /// 添加订阅源；成功返回 nil，失败返回错误文本（供弹窗就地显示）
    @discardableResult
    func add(urlString: String) async -> String? {
        var raw = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        if !raw.lowercased().hasPrefix("http") { raw = "https://" + raw }
        guard let url = URL(string: raw) else {
            let msg = "订阅地址无效"
            NewsStore.shared.status = msg
            return msg
        }
        guard !feeds.contains(where: { $0.url == raw }) else {
            let msg = "这个地址已经订阅过了"
            NewsStore.shared.status = msg
            return msg
        }
        do {
            let parsed = try await RSSFetcher.fetch(url)
            var feed = RSSFeed(url: raw)
            feed.title = parsed.title.isEmpty ? (url.host ?? raw) : parsed.title
            feed.lastFetched = Date().timeIntervalSince1970
            feeds.append(feed)
            touch(raw)
            persist()
            let added = NewsStore.shared.merge(parsed.items(category: RSSStore.groupKey, sourceName: feed.title))
            NewsStore.shared.status = "已添加「\(feed.title)」，导入 \(added) 条"
            return nil
        } catch {
            let msg = "添加失败：\(error.localizedDescription)"
            NewsStore.shared.status = msg
            return error.localizedDescription
        }
    }

    func remove(_ feed: RSSFeed) {
        feeds.removeAll { $0.url == feed.url }
        removed[feed.url] = Date().timeIntervalSince1970
        updated[feed.url] = nil
        persist()
    }

    func setEnabled(_ feed: RSSFeed, _ value: Bool) {
        guard let i = feeds.firstIndex(where: { $0.id == feed.id }) else { return }
        feeds[i].enabled = value
        touch(feeds[i].url)
        persist()
    }


    // MARK: 云同步

    /// 交给云端的快照
    func cloudSnapshot() -> RSSSyncPayload {
        RSSSyncPayload(feeds: feeds, updated: updated, removed: removed)
    }

    /// 套用云端快照，返回本地实际变化（新增/更新/删除）的源数量。
    /// 规则：按 url 认同一个源；同源按最后改动时间取新；删掉的源以墓碑时间为准双向传播。
    @discardableResult
    func absorbCloud(_ remote: RSSSyncPayload) -> Int {
        applyingCloud = true
        defer { applyingCloud = false }

        // 墓碑与时间戳先各取最大值，后面的判断都用合并后的值
        for (url, t) in remote.removed { removed[url] = max(removed[url] ?? 0, t) }
        for (url, t) in remote.updated { updated[url] = max(updated[url] ?? 0, t) }

        var order: [String] = []
        var byURL: [String: RSSFeed] = [:]
        for f in feeds where byURL[f.url] == nil {
            order.append(f.url)
            byURL[f.url] = f
        }
        var remoteHas: Set<String> = []
        var changed = 0

        for rf in remote.feeds {
            remoteHas.insert(rf.url)
            let remoteTime = remote.updated[rf.url] ?? 0
            if var local = byURL[rf.url] {
                let localTime = updated[rf.url] ?? 0
                if remoteTime > localTime {
                    if !rf.title.isEmpty { local.title = rf.title }
                    local.enabled = rf.enabled
                    local.category = RSSStore.groupKey
                    byURL[rf.url] = local
                    changed += 1
                }
            } else {
                // 本地没有：除非本地这边删得更晚，否则补进来
                if (removed[rf.url] ?? 0) > remoteTime { continue }
                var f = rf
                f.category = RSSStore.groupKey
                byURL[rf.url] = f
                order.append(rf.url)
                changed += 1
            }
        }

        var result: [RSSFeed] = []
        for url in order {
            guard let f = byURL[url] else { continue }
            // 云端侧更晚删掉了这个源，本地跟着删
            if !remoteHas.contains(url), (removed[url] ?? 0) > (updated[url] ?? 0) {
                changed += 1
                continue
            }
            result.append(f)
        }

        if changed > 0 { feeds = result }

        // 墓碑只留 60 天，避免无限增长
        let cutoff = Date().timeIntervalSince1970 - 60 * 24 * 3600
        removed = removed.filter { $0.value > cutoff }

        if changed > 0 { persist() }
        return changed
    }

    // MARK: 刷新

    func refreshAll() async {
        guard !feeds.isEmpty, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        var total = 0
        for i in feeds.indices where feeds[i].enabled {
            guard let url = URL(string: feeds[i].url) else { continue }
            do {
                let parsed = try await RSSFetcher.fetch(url)
                if feeds[i].title.isEmpty, !parsed.title.isEmpty {
                    feeds[i].title = parsed.title
                    touch(feeds[i].url)
                }
                let name = feeds[i].title.isEmpty ? (url.host ?? "RSS") : feeds[i].title
                total += NewsStore.shared.merge(parsed.items(category: RSSStore.groupKey, sourceName: name))
                feeds[i].lastError = ""
                feeds[i].lastFetched = Date().timeIntervalSince1970
            } catch {
                feeds[i].lastError = error.localizedDescription
            }
        }
        persist()
        NewsStore.shared.status = feeds.contains { !$0.lastError.isEmpty }
            ? "订阅源刷新完成：新增 \(total) 条，部分源出错"
            : "订阅源刷新完成：新增 \(total) 条"
    }

    /// 启动时静默刷新：距上次刷新超过 10 分钟才跑
    func refreshIfStale() async {
        guard !feeds.isEmpty else { return }
        let newest = feeds.map(\.lastFetched).max() ?? 0
        guard Date().timeIntervalSince1970 - newest > 600 else { return }
        await refreshAll()
    }
}

// MARK: - 抓取与解析

struct ParsedEntry {
    var title: String = ""
    var link: String = ""
    var summary: String = ""
    var contentHTML: String = ""
    var date: Date?
    var guid: String = ""
}

struct ParsedFeed {
    var title: String = ""
    var entries: [ParsedEntry] = []

    func items(category: String, sourceName: String) -> [NewsItem] {
        let newestFirst = entries.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        return newestFirst.prefix(30).compactMap { e in
            let title = e.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            let html = e.contentHTML.isEmpty ? "<p>\(e.summary)</p>" : e.contentHTML
            let plain = TextTools.plainText(html)
            let summary = e.summary.isEmpty ? plain : e.summary
            return NewsItem(
                id: "rss-" + TextTools.stableID(e.link.isEmpty ? title : e.link),
                category: category,
                title: title,
                summary: String(summary.prefix(160)),
                content: html,
                sourceUrl: e.link,
                publishDate: TextTools.stamp(e.date),
                sourceName: sourceName
            )
        }
    }
}

enum RSSFetcher {
    static func fetch(_ url: URL) async throws -> ParsedFeed {
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Shijing/1.0",
                     forHTTPHeaderField: "User-Agent")
        req.setValue("application/rss+xml, application/atom+xml, application/xml;q=0.9, text/xml;q=0.9, */*;q=0.8",
                     forHTTPHeaderField: "Accept")

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw NSError(domain: "RSS", code: Int(http.statusCode),
                          userInfo: [NSLocalizedDescriptionKey: "服务器返回 \(http.statusCode)"])
        }
        let parser = FeedParser()
        let parsed = parser.parse(data)
        guard !parsed.entries.isEmpty else {
            // 抓回来的是网页而不是订阅源（站点没有 RSS、或地址被重定向到首页）时，
            // 把话说清楚，别只留一句「没解析到条目」让人摸不着头脑
            let head = String(data: data.prefix(1024), encoding: .utf8)?.lowercased() ?? ""
            var msg: String
            if head.contains("<!doctype html") || head.contains("<html") {
                msg = "这个地址返回的是网页而不是 RSS/Atom 订阅源（站点可能不提供 RSS）"
                if let finalURL = (resp as? HTTPURLResponse)?.url, finalURL != url {
                    msg += "，实际被重定向到了 \(finalURL.absoluteString)"
                }
            } else {
                msg = "内容里没解析到条目，可能不是 RSS / Atom"
            }
            throw NSError(domain: "RSS", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: msg])
        }
        return parsed
    }
}

final class FeedParser: NSObject, XMLParserDelegate {
    private var entries: [ParsedEntry] = []
    private var feedTitle = ""
    private var inEntry = false
    private var inChannelTitle = false
    private var current = ParsedEntry()
    private var element = ""
    private var buffer = ""

    func parse(_ data: Data) -> ParsedFeed {
        let p = XMLParser(data: data)
        p.delegate = self
        p.shouldProcessNamespaces = true
        p.shouldResolveExternalEntities = false
        _ = p.parse()
        var out = ParsedFeed()
        out.title = feedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        out.entries = entries
        return out
    }

    private func localName(_ name: String) -> String {
        name.split(separator: ":").last.map(String.init)?.lowercased() ?? name.lowercased()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        let name = localName(elementName)
        element = name
        buffer = ""
        switch name {
        case "item", "entry":
            inEntry = true
            current = ParsedEntry()
        case "link":
            if inEntry, let href = attributeDict["href"], !href.isEmpty {
                current.link = href
            }
        case "title":
            if !inEntry { inChannelTitle = true }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let s = String(data: CDATABlock, encoding: .utf8) { buffer += s }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        let name = localName(elementName)
        let text = buffer.trimmingCharacters(in: .whitespacesAndNewlines)

        if inEntry {
            switch name {
            case "title":
                if current.title.isEmpty { current.title = text }
            case "link":
                if current.link.isEmpty { current.link = text }
            case "guid", "id":
                if current.guid.isEmpty { current.guid = text }
            case "description", "summary":
                if current.summary.isEmpty { current.summary = TextTools.plainText(text) }
                if current.contentHTML.isEmpty { current.contentHTML = text }
            case "encoded", "content":
                if text.contains("<") { current.contentHTML = text }
                if current.summary.isEmpty { current.summary = TextTools.plainText(text) }
            case "pubdate", "published", "updated", "date":
                if current.date == nil { current.date = TextTools.parseDate(text) }
            case "item", "entry":
                entries.append(current)
                inEntry = false
            default:
                break
            }
        } else if inChannelTitle, name == "title" {
            if feedTitle.isEmpty { feedTitle = text }
            inChannelTitle = false
        }

        buffer = ""
        element = ""
    }
}

// MARK: - 文本工具

enum TextTools {
    /// 稳定 id（避免 hashValue 每次启动变化）
    static func stableID(_ s: String) -> String {
        var hash: UInt64 = 5381
        for byte in s.utf8 {
            hash = (hash &* 33) &+ UInt64(byte)
        }
        return String(hash, radix: 36)
    }

    static func plainText(_ html: String) -> String {
        var s = tagRegex.stringByReplacingMatches(in: html, range: NSRange(location: 0, length: (html as NSString).length), withTemplate: " ")
        let entities = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">",
                        "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&mdash;": "—", "&hellip;": "…"]
        for (k, v) in entities { s = s.replacingOccurrences(of: k, with: v) }
        s = wsRegex.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: " ")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // 格式化器与正则全部静态复用：抓取解析在后台线程跑，逐条目新建 DateFormatter / 现编译正则很贵
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let rfcFormatters: [DateFormatter] = [
        "EEE, dd MMM yyyy HH:mm:ss Z",
        "EEE, d MMM yyyy HH:mm:ss Z",
        "EEE, dd MMM yyyy HH:mm Z",
        "dd MMM yyyy HH:mm:ss Z",
        "yyyy-MM-dd HH:mm:ss",
        "yyyy-MM-dd HH:mm",
        "yyyy-MM-dd"
    ].map { format in
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        f.dateFormat = format
        return f
    }
    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()
    private static let tagRegex = try! NSRegularExpression(pattern: "<[^>]+>")
    private static let wsRegex = try! NSRegularExpression(pattern: "\\s+")

    static func parseDate(_ raw: String) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if let d = isoFrac.date(from: s) { return d }
        if let d = isoPlain.date(from: s) { return d }
        for f in rfcFormatters { if let d = f.date(from: s) { return d } }
        return nil
    }

    static func stamp(_ date: Date?) -> String {
        stampFormatter.string(from: date ?? Date())
    }
}
