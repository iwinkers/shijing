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

@MainActor
final class RSSStore: ObservableObject {
    static let shared = RSSStore()

    @Published private(set) var feeds: [RSSFeed] = []
    @Published private(set) var isRefreshing = false

    private let key = "rssFeeds"

    /// 订阅源内容统一归到这个分组（不进新闻栏目）
    static let groupKey = "rss"

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let list = try? JSONDecoder().decode([RSSFeed].self, from: data) {
            feeds = list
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
    }

    // MARK: 增删改

    func add(urlString: String) async {
        var raw = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        if !raw.lowercased().hasPrefix("http") { raw = "https://" + raw }
        guard let url = URL(string: raw) else {
            NewsStore.shared.status = "订阅地址无效"
            return
        }
        guard !feeds.contains(where: { $0.url == raw }) else {
            NewsStore.shared.status = "这个地址已经订阅过了"
            return
        }
        do {
            let parsed = try await RSSFetcher.fetch(url)
            var feed = RSSFeed(url: raw)
            feed.title = parsed.title.isEmpty ? (url.host ?? raw) : parsed.title
            feed.lastFetched = Date().timeIntervalSince1970
            feeds.append(feed)
            persist()
            let added = NewsStore.shared.merge(parsed.items(category: RSSStore.groupKey, sourceName: feed.title))
            NewsStore.shared.status = "已添加「\(feed.title)」，导入 \(added) 条"
        } catch {
            NewsStore.shared.status = "添加失败：\(error.localizedDescription)"
        }
    }

    func remove(_ feed: RSSFeed) {
        feeds.removeAll { $0.id == feed.id }
        persist()
    }

    func setEnabled(_ feed: RSSFeed, _ value: Bool) {
        guard let i = feeds.firstIndex(where: { $0.id == feed.id }) else { return }
        feeds[i].enabled = value
        persist()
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
                if feeds[i].title.isEmpty { feeds[i].title = parsed.title }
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
            throw NSError(domain: "RSS", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "内容里没解析到条目，可能不是 RSS / Atom"])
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
        var s = html
        s = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        let entities = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">",
                        "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&mdash;": "—", "&hellip;": "…"]
        for (k, v) in entities { s = s.replacingOccurrences(of: k, with: v) }
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parseDate(_ raw: String) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: s) { return d }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "EEE, d MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm Z",
            "dd MMM yyyy HH:mm:ss Z",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd"
        ]
        for f in formats {
            formatter.dateFormat = f
            if let d = formatter.date(from: s) { return d }
        }
        return nil
    }

    static func stamp(_ date: Date?) -> String {
        let d = date ?? Date()
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: d)
    }
}
