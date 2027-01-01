import Foundation
import AppKit

// MARK: - 本地库

@MainActor
final class NewsStore: ObservableObject {
    static let shared = NewsStore()

    @Published private(set) var items: [NewsItem] = [] {
        didSet {
            plainCache.removeAll(keepingCapacity: true)
            // id → 条目索引：选中项查找 O(1)，不必每次 body 全量线性扫描 700+ 条
            var idx: [String: NewsItem] = [:]
            idx.reserveCapacity(items.count)
            for it in items where !it.id.isEmpty { idx[it.id] = it }
            itemsByID = idx
        }
    }
    /// 按服务端 id 索引的条目表（随 items 重建），供选中项 O(1) 查找
    private(set) var itemsByID: [String: NewsItem] = [:]
    @Published var syncURL: String = {
        let saved = UserDefaults.standard.string(forKey: "syncURL")
        // 旧版默认地址（raw.githubusercontent）在国内不可达，自动迁到可用镜像
        if let saved, !saved.isEmpty,
           saved != "https://raw.githubusercontent.com/iwinkers/shijing/main/data/news.json" {
            return saved
        }
        return NewsStore.defaultSyncURL
    }()
    /// 启动时与每隔 3 小时自动从 syncURL 拉取并合并（云数据源）
    @Published var autoSyncEnabled: Bool = (UserDefaults.standard.object(forKey: "autoSyncEnabled") as? Bool) ?? true
    /// 云数据源缺省地址：由每日新闻发布流程写入仓库的 JSON。
    /// GitHub raw 域名在国内不可达，默认走 jsDelivr CDN
    static let defaultSyncURL = "https://cdn.jsdelivr.net/gh/iwinkers/shijing@main/data/news.json"
    /// 备用镜像：前面失败时依次重试
    static let syncMirrors = [
        "https://ghproxy.net/https://raw.githubusercontent.com/iwinkers/shijing/main/data/news.json"
    ]
    private var autoSyncTimer: Timer?
    @Published var status: String = ""
    @Published var isBusy: Bool = false
    /// 侧边栏搜索关键词（与应用搭一致：放在可观察对象上，搜索框直接双向绑定）
    @Published var searchText: String = ""
    @Published private(set) var lastSync: Date? = {
        let t = UserDefaults.standard.double(forKey: "lastSync")
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }()
    /// 上一次发起同步的时刻（成功失败都算），用来给「切回应用补拉」做节流
    private var lastSyncAttempt: Date = .distantPast
    /// 正在同步：定时器、激活补拉和手动点按不叠加
    private var isSyncing = false

    /// 未读计数缓存：侧边栏每次重绘都要用，逐条扫描 700+ 条会拖慢切栏目
    private var unreadCache: [String: Int] = [:]
    /// 按来源（RSS 源标题）统计的未读数
    private var unreadBySource: [String: Int] = [:]
    /// 正文纯文本缓存（去掉 HTML 标签与实体），搜索正文时用
    private var plainCache: [String: String] = [:]

    /// 已读条目 id 集合（持久化到 read.json）
    @Published private(set) var readIDs: Set<String> = []

    let dbURL: URL
    let inboxURL: URL
    let readURL: URL

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let base = support.appendingPathComponent("市井", isDirectory: true)
        let legacy = support.appendingPathComponent("每日新闻", isDirectory: true)
        if !FileManager.default.fileExists(atPath: base.path),
           FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.moveItem(at: legacy, to: base)
        }
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        dbURL = base.appendingPathComponent("news.json")
        inboxURL = base.appendingPathComponent("inbox", isDirectory: true)
        readURL = base.appendingPathComponent("read.json")
        try? FileManager.default.createDirectory(at: inboxURL, withIntermediateDirectories: true)
        load()
        loadRead()
        scanInbox()
        rebuildUnread()
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                              object: nil, queue: .main) { _ in
            Task { @MainActor in
                NewsStore.shared.scanInbox()
                NewsStore.shared.refreshIfStale()
                DataStore.shared.refreshRemote()
            }
        }
        // 初始化结束（shared 已就绪）后再启动 iCloud 同步
        DispatchQueue.main.async { CloudSync.shared.start() }
        startAutoSync()
    }

    // MARK: 云数据源自动同步

    /// 启动 2 秒后拉一次，之后每 20 分钟拉一次，切回应用时再补一次；
    /// 只在新内容时合并，失败只改状态不弹窗
    func startAutoSync() {
        autoSyncTimer?.invalidate()
        guard autoSyncEnabled else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, self.autoSyncEnabled else { return }
            self.syncFromURL(silent: true)
            DataStore.shared.refreshRemote()
        }
        let timer = Timer(timeInterval: 20 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.autoSyncEnabled else { return }
                self.syncFromURL(silent: true)
                DataStore.shared.refreshRemote()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        autoSyncTimer = timer
    }

    /// 切回应用时调用：上次成功同步超过 10 分钟就补一次，避免长时间挂着看到的还是老内容
    func refreshIfStale(minutes: Double = 10) {
        guard autoSyncEnabled else { return }
        let last = max(lastSync ?? .distantPast, lastSyncAttempt)
        guard Date().timeIntervalSince(last) > minutes * 60 else { return }
        syncFromURL(silent: true)
        DataStore.shared.refreshRemote()
    }

    func setAutoSync(_ on: Bool) {
        autoSyncEnabled = on
        UserDefaults.standard.set(on, forKey: "autoSyncEnabled")
        startAutoSync()
    }

    /// 收件箱：把 JSON 丢进 inbox 目录即自动并入本地库，导入后移到 已导入/
    func scanInbox() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil) else { return }
        let jsons = files.filter { $0.pathExtension.lowercased() == "json" }
        guard !jsons.isEmpty else { return }
        let done = inboxURL.appendingPathComponent("已导入", isDirectory: true)
        try? fm.createDirectory(at: done, withIntermediateDirectories: true)
        var added = 0
        for url in jsons {
            guard let data = try? Data(contentsOf: url), let list = decodeItems(data) else {
                status = "收件箱里有无法解析的文件：\(url.lastPathComponent)"
                continue
            }
            added += merge(list)
            let stamp = Int(Date().timeIntervalSince1970)
            let target = done.appendingPathComponent("\(stamp)-\(url.lastPathComponent)")
            try? fm.moveItem(at: url, to: target)
        }
        status = "收件箱导入 \(jsons.count) 个文件，新增 \(added) 条，共 \(items.count) 条"
    }

    // MARK: 读写

    private var decoder: JSONDecoder { JSONDecoder() }

    private func decodeItems(_ data: Data) -> [NewsItem]? {
        let dec = decoder
        if let arr = try? dec.decode([NewsItem].self, from: data) { return arr }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for key in ["items", "data", "records", "news_items", "results", "list"] {
                if let raw = obj[key],
                   let sub = try? JSONSerialization.data(withJSONObject: raw),
                   let arr = try? dec.decode([NewsItem].self, from: sub) {
                    return arr
                }
            }
        }
        return nil
    }

    func load() {
        if let data = try? Data(contentsOf: dbURL), let list = decodeItems(data) {
            let unique = deduped(list)
            items = sorted(unique)
            status = "本地库 \(items.count) 条"
            if unique.count != list.count || pruneExpired() > 0 { save() }
            return
        }
        // 首次启动：读取内置种子
        if let url = Bundle.main.url(forResource: "seed", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let list = decodeItems(data) {
            items = sorted(deduped(list))
            pruneExpired()
            status = "已载入内置内容 \(items.count) 条"
            save()
        } else {
            items = []
            status = "本地库为空"
        }
    }

    /// 栏目固定顺序索引：排序比较器里不再每次 firstIndex 线性扫栏目表
    private static let categoryOrder: [String: Int] = {
        var m: [String: Int] = [:]
        for (i, c) in CategoryInfo.all.enumerated() { m[c.key] = i }
        return m
    }()

    /// 严格按发布时间从新到旧；同一时刻再按栏目固定顺序、标题，保证每次打开顺序都一样
    private func sorted(_ list: [NewsItem]) -> [NewsItem] {
        list.sorted { a, b in
            let ka = a.sortKey, kb = b.sortKey
            if ka.0 != kb.0 { return ka.0 > kb.0 }
            let ia = Self.categoryOrder[a.category] ?? Int.max
            let ib = Self.categoryOrder[b.category] ?? Int.max
            if ia != ib { return ia < ib }
            if a.title != b.title { return a.title < b.title }
            return a.id < b.id
        }
    }

    /// 同一篇稿子只留内容更完整的那一条（老库里曾因 id 不同、时间字符串写法不同出现过重复）
    private func deduped(_ list: [NewsItem]) -> [NewsItem] {
        var map: [String: NewsItem] = [:]
        map.reserveCapacity(list.count)
        for it in list {
            let k = it.dedupeKey
            if let old = map[k] {
                if Self.isRicher(it, than: old) { map[k] = it }
            } else {
                map[k] = it
            }
        }
        return Array(map.values)
    }

    func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        do {
            let data = try enc.encode(items)
            try data.write(to: dbURL, options: .atomic)
            rebuildUnread()
            CloudSync.shared.localDidChange()
        } catch {
            status = "保存失败：\(error.localizedDescription)"
        }
    }

    /// 把某个订阅源的条目统一改挂到指定分组（用于旧数据迁移）
    func retag(category: String, sourceName: String) {
        guard !sourceName.isEmpty else { return }
        var changed = false
        for i in items.indices
        where items[i].sourceName == sourceName && items[i].category != category {
            items[i].category = category
            changed = true
        }
        guard changed else { return }
        items = sorted(items)
        save()
    }

    // MARK: 保留策略

    /// 只保留「本月 + 上月」，更早的内容自动清掉
    /// 例：12 月删掉 10 月及更早，1 月删掉 11 月及更早
    static var retentionCutoff: Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        let now = Date()
        guard let startOfThisMonth = cal.date(from: cal.dateComponents([.year, .month], from: now))
        else { return .distantPast }
        return cal.date(byAdding: .month, value: -1, to: startOfThisMonth) ?? .distantPast
    }

    /// 清掉过期内容；返回清掉的条数
    @discardableResult
    func pruneExpired() -> Int {
        let cutoff = Self.retentionCutoff
        let expiredKeys = Set(items.compactMap { item -> String? in
            guard let date = item.date, date < cutoff else { return nil }
            return item.stableKey
        })
        let before = items.count
        // 日期解析失败的条目保留，避免格式异常导致误删
        items = items.filter { item in
            guard let d = item.date else { return true }
            return d >= cutoff
        }
        let removed = before - items.count
        guard removed > 0 else { return 0 }
        // 已读状态按 stableKey 存储，且同一份 read.json 还包含体育消息键；
        // 只能精确删除本次过期新闻的键，不能用服务端 id 集合整体相减。
        if !expiredKeys.isEmpty {
            var readChanged = false
            for key in expiredKeys {
                if readStamps.removeValue(forKey: key) != nil { readChanged = true }
                if unreadStamps.removeValue(forKey: key) != nil { readChanged = true }
            }
            if readChanged {
                recomputeReadIDs()
                saveRead()
            }
        }
        status = "已清理 \(removed) 条过期内容，共 \(items.count) 条"
        return removed
    }

    // MARK: 合并

    /// 以 (栏目 + 标题 + 发布时间) 去重，新内容覆盖旧内容
    @discardableResult
    func merge(_ incoming: [NewsItem]) -> Int {
        var map: [String: NewsItem] = [:]
        for it in items { map[Self.key(it)] = it }
        var added = 0
        // 远端整包可能仍带着已过保留期的旧稿。它们随后会被 pruneExpired 清掉，
        // 不能在清理前计入“新增”，否则跨月后每次同步都会把同一批旧稿误报一次。
        for it in incoming where Self.isWithinRetention(it) {
            let k = Self.key(it)
            if map[k] == nil { added += 1 }
            map[k] = it
        }
        items = sorted(Array(map.values))
        pruneExpired()
        save()
        lastSync = Date()
        UserDefaults.standard.set(lastSync!.timeIntervalSince1970, forKey: "lastSync")
        return added
    }

    private static func key(_ it: NewsItem) -> String { it.dedupeKey }

    private static func isWithinRetention(_ it: NewsItem) -> Bool {
        guard let date = it.date else { return true }
        return date >= retentionCutoff
    }

    // MARK: 云同步支撑（供 CloudSync 调用）

    func decodeCloudData(_ data: Data) -> [NewsItem]? { decodeItems(data) }

    /// 当前新闻库序列化（与本地 news.json 同格式），用于上传 iCloud
    func cloudNewsData() -> Data? {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        return try? enc.encode(items)
    }

    /// 供 CloudSync 在后台线程解码/编码（纯函数，不碰实例状态），
    /// 让几 MB 的 iCloud JSON 读写与编解码不再占用主线程
    nonisolated static func decodeCloudItems(_ data: Data) -> [NewsItem]? { decodeItems(data) }
    nonisolated static func encodeCloudItems(_ list: [NewsItem]) -> Data? {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        return try? enc.encode(list)
    }

    /// 把云端新闻并入本地：按去重键取并集，同键取内容更完整的版本
    /// 返回新增条数
    @discardableResult
    func absorbCloudNews(_ incoming: [NewsItem]) -> Int {
        var map: [String: NewsItem] = [:]
        for it in items { map[Self.key(it)] = it }
        var added = 0
        var replaced = false
        for it in incoming where Self.isWithinRetention(it) {
            let k = Self.key(it)
            if let old = map[k] {
                if Self.isRicher(it, than: old) {
                    map[k] = it
                    replaced = true
                }
            } else {
                map[k] = it
                added += 1
            }
        }
        guard added > 0 || replaced else { return 0 }
        items = sorted(Array(map.values))
        pruneExpired()
        save()
        return added
    }

    private static func isRicher(_ a: NewsItem, than b: NewsItem) -> Bool {
        if a.content.count != b.content.count { return a.content.count > b.content.count }
        if a.summary.count != b.summary.count { return a.summary.count > b.summary.count }
        return false
    }

    /// 合并云端已读状态：同一条目取更晚的那次操作
    @discardableResult
    func absorbCloudRead(read: [String: Double], unread: [String: Double]) -> Bool {
        // 别的机子可能还是旧版（按服务端 id 记录），先映射成稳定键
        var idToKey: [String: String] = [:]
        for it in items where !it.id.isEmpty { idToKey[it.id] = it.stableKey }
        func mapped(_ src: [String: Double]) -> [String: Double] {
            var out: [String: Double] = [:]
            for (k, t) in src {
                let nk = idToKey[k] ?? k
                out[nk] = max(out[nk] ?? 0, t)
            }
            return out
        }
        let read = mapped(read), unread = mapped(unread)
        var changed = false
        for (id, t) in read where (readStamps[id] ?? -1) < t {
            readStamps[id] = t
            changed = true
        }
        for (id, t) in unread where (unreadStamps[id] ?? -1) < t {
            unreadStamps[id] = t
            changed = true
        }
        guard changed else { return false }
        recomputeReadIDs()
        saveRead()
        rebuildUnread()
        return true
    }

    // MARK: 同步

    /// silent = true 时是后台自动同步：失败只更新状态行，不弹任何提示
    func syncFromURL(silent: Bool = false) {
        let raw = syncURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            if !silent { status = "请先在「同步源」里填写数据地址" }
            return
        }
        guard !isSyncing else { return }
        isSyncing = true
        lastSyncAttempt = Date()
        if !silent {
            isBusy = true
            status = "正在同步…"
        }
        // 主地址和备用镜像一起拉，谁给的内容最新就用谁。
        // 只按「请求是否成功」挑地址会踩坑：CDN（jsDelivr）常把几小时前的旧内容当成功返回，
        // 于是永远停在老数据上，看起来就像新闻没更新。
        var seen = Set<String>()
        let candidates = ([raw] + NewsStore.syncMirrors).filter { !$0.isEmpty && seen.insert($0).inserted }
        Task { @MainActor in
            var best: [NewsItem]?
            var bestStamp = Date.distantPast
            await withTaskGroup(of: [NewsItem].self) { group in
                for candidate in candidates {
                    group.addTask { await NewsStore.download(candidate) ?? [] }
                }
                for await list in group where !list.isEmpty {
                    let stamp = list.compactMap(\.date).max() ?? .distantPast
                    if best == nil || stamp > bestStamp
                        || (stamp == bestStamp && list.count > (best?.count ?? 0)) {
                        best = list
                        bestStamp = stamp
                    }
                }
            }
            self.isSyncing = false
            self.isBusy = false
            guard let best else {
                self.status = "云数据源同步失败：地址都连不上，或返回的不是新闻数据"
                return
            }
            let added = self.merge(best)
            self.status = added > 0
                ? "云数据源已更新：新增 \(added) 条，共 \(self.items.count) 条"
                : "云数据源已检查：暂无新内容，共 \(self.items.count) 条"
            // 新闻栏目有新内容就发一条系统通知，别让人错过
            if added > 0 {
                Notifier.shared.post(key: "news", title: "市井 · 新闻有更新",
                                     body: "新增 \(added) 条消息")
            }
        }
    }

    /// 给 URL 加时间戳，绕开 CDN 缓存，保证每次都拿到最新数据
    private nonisolated static func bustedURL(_ urlString: String) -> URL? {
        let sep = urlString.contains("?") ? "&" : "?"
        return URL(string: urlString + sep + "t=\(Int(Date().timeIntervalSince1970))")
    }

    /// 单个地址拉数据：带时间戳 + 禁用本地缓存，失败或不是新闻数据都返回 nil
    private nonisolated static func download(_ urlString: String) async -> [NewsItem]? {
        guard let url = bustedURL(urlString) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        do {
            let (data, resp) = try await URLSession.shared.data(for: request)
            guard (resp as? HTTPURLResponse)?.statusCode ?? 200 == 200 else { return nil }
            let list = decodeItems(data)
            return (list?.isEmpty ?? true) ? nil : list
        } catch {
            return nil
        }
    }

    /// 解码新闻数组（对象里套 items / data 等键也认）
    private nonisolated static func decodeItems(_ data: Data) -> [NewsItem]? {
        let dec = JSONDecoder()
        if let arr = try? dec.decode([NewsItem].self, from: data) { return arr }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for key in ["items", "data", "records", "news_items", "results", "list"] {
                if let raw = obj[key],
                   let sub = try? JSONSerialization.data(withJSONObject: raw),
                   let arr = try? dec.decode([NewsItem].self, from: sub) {
                    return arr
                }
            }
        }
        return nil
    }

    /// 本地库里最新一条内容的发布时间（侧栏「内容更新至」用）
    var freshestDate: Date? {
        items.compactMap(\.date).max()
    }

    func importFile(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            guard let list = decodeItems(data) else {
                status = "导入失败：文件不是有效新闻数据"
                return
            }
            let added = merge(list)
            status = "导入完成：新增 \(added) 条，共 \(items.count) 条"
        } catch {
            status = "导入失败：\(error.localizedDescription)"
        }
    }

    func persistSyncURL() {
        UserDefaults.standard.set(syncURL, forKey: "syncURL")
    }

    // MARK: 已读
    //
    // 已读状态按条目分别记「最后一次标已读」和「最后一次标未读」的时间，
    // 多机同步时取更晚的那次操作，标已读、标未读都能双向传播。

    /// 最后一次标为已读的时间
    private var readStamps: [String: Double] = [:]
    /// 最后一次标为未读的时间
    private var unreadStamps: [String: Double] = [:]

    private func loadRead() {
        guard let data = try? Data(contentsOf: readURL) else { return }
        if let payload = CloudReadPayload.decode(data) {
            readStamps = payload.read
            unreadStamps = payload.unread
        }
        // 旧记录是按服务端 id 存的，迁移到稳定键（升级后不会因 id 变化丢失已读）
        migrateReadKeys()
        recomputeReadIDs()
        // 旧版是纯 id 数组，读进来后统一升成带时间戳的新格式
        if (try? JSONDecoder().decode(CloudReadPayload.self, from: data)) == nil {
            saveRead()
        }
    }

    /// 把按服务端 id 存的已读时间戳迁到稳定键上
    private func migrateReadKeys() {
        guard !items.isEmpty else { return }
        var idToKey: [String: String] = [:]
        for it in items where !it.id.isEmpty { idToKey[it.id] = it.stableKey }
        func convert(_ src: [String: Double]) -> [String: Double] {
            var out: [String: Double] = [:]
            for (k, t) in src {
                let nk = idToKey[k] ?? k
                out[nk] = max(out[nk] ?? 0, t)
            }
            return out
        }
        let read = convert(readStamps), unread = convert(unreadStamps)
        guard read != readStamps || unread != unreadStamps else { return }
        readStamps = read
        unreadStamps = unread
        saveRead()
    }

    /// 按时间戳重算「已读」集合：标已读晚于标未读才算已读
    private func recomputeReadIDs() {
        var ids: Set<String> = []
        for (id, t) in readStamps where t > (unreadStamps[id] ?? -Double.greatestFiniteMagnitude) {
            ids.insert(id)
        }
        readIDs = ids
    }

    private func saveRead() {
        guard let payload = cloudReadSnapshot(),
              let data = try? JSONEncoder().encode(payload) else { return }
        try? data.write(to: readURL, options: .atomic)
        CloudSync.shared.localDidChange()
    }

    /// 云同步用：当前已读状态快照
    func cloudReadSnapshot() -> CloudReadPayload? {
        CloudReadPayload(read: readStamps, unread: unreadStamps)
    }

    func isRead(_ id: String) -> Bool { readIDs.contains(id) }

    func markRead(_ id: String) {
        guard !id.isEmpty, !readIDs.contains(id) else { return }
        readStamps[id] = Date().timeIntervalSince1970
        recomputeReadIDs()
        saveRead()
        rebuildUnread()
    }

    func markUnread(_ id: String) {
        guard readIDs.contains(id) else { return }
        unreadStamps[id] = Date().timeIntervalSince1970
        recomputeReadIDs()
        saveRead()
        rebuildUnread()
    }

    func markAllRead(category: String) {
        markAllRead(ids: items.filter { $0.category == category }.map(\.stableKey))
    }

    /// 某个 RSS 订阅源下的全部条目
    func markAllRead(source: String) {
        markAllRead(ids: items.filter { $0.category == RSSStore.groupKey && $0.sourceName == source }.map(\.stableKey))
    }

    // MARK: 体育「最新消息」

    /// 体育消息是否已读（键带 sport-news| 前缀，与新闻共用 read.json）
    func isSportRead(_ news: News) -> Bool {
        readIDs.contains(SportRead.key(news))
    }

    func markSportRead(_ news: News) {
        markRead(SportRead.key(news))
    }

    /// 体育「最新消息」当前未读数（只统计传入的当前体育数据，已裁剪掉的旧消息不计）
    func sportUnreadCount(_ news: [News]) -> Int {
        var n = 0
        for item in news where !readIDs.contains(SportRead.key(item)) { n += 1 }
        return n
    }

    /// 体育「最新消息」全部标为已读（侧边栏右键入口）
    func markAllSportRead(_ news: [News]) {
        guard !news.isEmpty else { return }
        let now = Date().timeIntervalSince1970
        for item in news { readStamps[SportRead.key(item)] = now }
        recomputeReadIDs()
        saveRead()
    }

    /// 首次启用体育未读角标时，把当前（打包内置的）历史消息一次性标为已读，
    /// 避免全新计数把上百条历史全算未读；此后远端新到的消息没有已读键，正常计未读。
    func seedSportReadBaselineIfNeeded(_ news: [News]) {
        let flag = "sportReadBaselineSeeded.v1"
        guard !UserDefaults.standard.bool(forKey: flag) else { return }
        let now = Date().timeIntervalSince1970
        for item in news { readStamps[SportRead.key(item)] = now }
        recomputeReadIDs()
        saveRead()
        UserDefaults.standard.set(true, forKey: flag)
    }

    private func markAllRead(ids: [String]) {
        guard !ids.isEmpty else { return }
        let now = Date().timeIntervalSince1970
        for id in ids { readStamps[id] = now }
        recomputeReadIDs()
        saveRead()
        rebuildUnread()
        status = "已全部标为已读"
    }

    /// 批量标未读只保留给调试场景，界面上不再暴露
    func markAllUnread(category: String) {
        let ids = items.filter { $0.category == category }.map(\.stableKey)
        guard !ids.isEmpty else { return }
        let now = Date().timeIntervalSince1970
        for id in ids { unreadStamps[id] = now }
        recomputeReadIDs()
        saveRead()
        rebuildUnread()
        status = "已全部标为未读"
    }

    // MARK: 查询

    /// 侧边栏徽标只显示未读数
    var unreadCounts: [String: Int] { unreadCache }

    private func rebuildUnread() {
        var map: [String: Int] = [:]
        var bySource: [String: Int] = [:]
        for it in items where !readIDs.contains(it.stableKey) {
            map[it.category, default: 0] += 1
            if !it.sourceName.isEmpty { bySource[it.sourceName, default: 0] += 1 }
        }
        unreadCache = map
        unreadBySource = bySource
    }

    /// 某个 RSS 订阅源的未读数
    func unreadCount(sourceName: String) -> Int { unreadBySource[sourceName] ?? 0 }

    var categoryCounts: [String: Int] {
        Dictionary(grouping: items, by: { $0.category }).mapValues(\.count)
    }

    /// 正文转纯文本（去标签、去实体、压缩空白），按条目 id 缓存
    func plainText(of item: NewsItem) -> String {
        if let cached = plainCache[item.id] { return cached }
        var t = item.content
        if !t.isEmpty {
            t = t.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            let ents = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">",
                        "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&mdash;": "—",
                        "&ndash;": "–", "&hellip;": "…", "&middot;": "·", "&ldquo;": "“",
                        "&rdquo;": "”", "&lsquo;": "‘", "&rsquo;": "’", "&times;": "×"]
            for (k, v) in ents { t = t.replacingOccurrences(of: k, with: v) }
            t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        }
        let full = t.isEmpty ? item.summary : item.summary + " " + t
        plainCache[item.id] = full
        return full
    }

    /// 关键词检索：标题 / 摘要 / 正文纯文本，空格分隔多个词时须全部命中
    private func matches(_ item: NewsItem, keywords: [String]) -> Bool {
        let body = plainText(of: item)
        for k in keywords {
            if item.title.localizedCaseInsensitiveContains(k) { continue }
            if item.summary.localizedCaseInsensitiveContains(k) { continue }
            if body.localizedCaseInsensitiveContains(k) { continue }
            return false
        }
        return true
    }

    private func keywords(_ search: String) -> [String] {
        search.split(whereSeparator: { $0.isWhitespace })
            .map { String($0) }
            .filter { !$0.isEmpty }
    }

    /// 全库搜索（跨栏目，正文也算）
    func searchAll(_ search: String) -> [NewsItem] {
        let ks = keywords(search)
        guard !ks.isEmpty else { return items }
        return items.filter { matches($0, keywords: ks) }
    }

    /// 只看某个 RSS 源（条目按来源名归属）；搜索框有词时改为全库搜索正文
    func items(sourceName: String, search: String) -> [NewsItem] {
        let ks = keywords(search)
        if !ks.isEmpty { return searchAll(search) }
        return items.filter { $0.sourceName == sourceName }
    }

    func items(in category: String?, search: String) -> [NewsItem] {
        let ks = keywords(search)
        if !ks.isEmpty { return searchAll(search) }
        guard let category else { return items }
        return items.filter { $0.category == category }
    }

    var latestDayText: String {
        guard let first = items.first?.date else { return "暂无内容" }
        return DateParsing.dayHeader.string(from: first)
    }
}
