import Foundation
import AppKit

// MARK: - iCloud 云盘同步

/// 已读状态在 iCloud 上的载荷：两个方向各自带时间戳，按条目取更新的那一次操作，
/// 所以「标为已读」和「标为未读」都能双向同步。
struct CloudReadPayload: Codable {
    var read: [String: Double]
    var unread: [String: Double]

    static func decode(_ data: Data) -> CloudReadPayload? {
        if let p = try? JSONDecoder().decode(CloudReadPayload.self, from: data) { return p }
        // 旧格式：[id, id, ...]
        if let ids = try? JSONDecoder().decode([String].self, from: data) {
            return CloudReadPayload(read: Dictionary(uniqueKeysWithValues: ids.map { ($0, 0) }),
                                    unread: [:])
        }
        return nil
    }
}

/// iCloud 云盘同步
///
/// 市井没有走 CloudKit / ubiquity 容器（那需要开发者证书与 iCloud entitlement），
/// 而是直接用 iCloud 云盘目录：`~/Library/Mobile Documents/com~apple~CloudDocs/市井/`。
/// 登录同一 Apple ID 的多台 Mac 会通过 iCloud Drive 自动互传 `news.json` 与 `read.json`，
/// 应用定期（以及回到前台、本地有改动时）做一次双向合并：
/// - 新闻：按（栏目 + 标题 + 发布时间）并集补齐，缺失条目补进来，内容更完整的一方优先；
/// - 已读：按条目各自的最后操作时间取新，标为已读 / 标为未读都会传播；
/// - 合并结果写回本地与云端，云端内容没变就不落盘，避免无谓的 iCloud 流量。
@MainActor
final class CloudSync: ObservableObject {
    static let shared = CloudSync()

    private static let enabledKey = "cloudSyncEnabled"
    private static let interval: TimeInterval = 120

    @Published private(set) var state: String = "未同步"
    @Published private(set) var healthy = false
    @Published private(set) var lastSync: Date?
    /// 本次运行期间从其它设备合并进来的条数
    @Published private(set) var receivedCount = 0
    @Published private(set) var enabled: Bool

    private var timer: Timer?
    private var activationObserver: NSObjectProtocol?
    private var pendingPush: DispatchWorkItem?
    private var busy = false
    /// 正在把云端结果写回本地/云端时，不再把这次保存当成「本地改动」再推一次
    private var applyingRemote = false

    private init() {
        enabled = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    // MARK: 位置

    /// iCloud 云盘里的同步目录；没登录 iCloud 或未开启「iCloud 云盘」时为 nil
    var folderURL: URL? {
        let fm = FileManager.default
        let drive = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: drive.path, isDirectory: &isDir), isDir.boolValue else { return nil }
        let dir = drive.appendingPathComponent("市井", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    var newsURL: URL? { folderURL?.appendingPathComponent("news.json") }
    var readURL: URL? { folderURL?.appendingPathComponent("read.json") }
    var feedsURL: URL? { folderURL?.appendingPathComponent("feeds.json") }

    /// 侧边栏一行状态：文字 + 是否正常
    private static let statusTime: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f
    }()

    var statusLine: String {
        guard enabled else { return "iCloud 同步已关闭" }
        guard folderURL != nil else { return "未开启 iCloud 云盘" }
        guard let last = lastSync else { return "等待同步…" }
        return "iCloud 已同步 · \(Self.statusTime.string(from: last))"
    }

    // MARK: 启停

    func start() {
        guard enabled else { return }
        stop()
        let t = Timer(timeInterval: Self.interval, repeats: true) { _ in
            Task { @MainActor in CloudSync.shared.syncNow(reason: "定时") }
        }
        t.tolerance = 20
        RunLoop.main.add(t, forMode: .common)
        timer = t
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil, queue: .main
        ) { _ in
            Task { @MainActor in CloudSync.shared.syncNow(reason: "回到前台") }
        }
        syncNow(reason: "启动")
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let ob = activationObserver {
            NotificationCenter.default.removeObserver(ob)
            activationObserver = nil
        }
        pendingPush?.cancel()
        pendingPush = nil
    }

    func setEnabled(_ on: Bool) {
        guard enabled != on else { return }
        enabled = on
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        if on {
            state = "正在同步…"
            start()
        } else {
            stop()
            state = "已关闭"
            healthy = false
        }
    }

    // MARK: 本地改动 → 延迟上传

    /// 本地数据刚变化（导入、同步源、标已读…），合并一次后再推上云端
    func localDidChange() {
        guard enabled, !applyingRemote else { return }
        pendingPush?.cancel()
        let work = DispatchWorkItem {
            Task { @MainActor in CloudSync.shared.syncNow(reason: "本地改动") }
        }
        pendingPush = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    // MARK: 同步

    /// 云端三个文件解码后的载荷（在后台线程读盘+解码，再回主线程合并）
    private struct CloudFiles {
        var news: [NewsItem]?
        var read: CloudReadPayload?
        var feeds: RSSSyncPayload?
    }

    func syncNow(reason: String = "手动") {
        guard enabled else {
            state = "已关闭"
            healthy = false
            return
        }
        guard !busy else { return }
        guard let directory = folderURL else {
            state = "未开启 iCloud 云盘"
            healthy = false
            return
        }
        busy = true
        let store = NewsStore.shared
        let rss = RSSStore.shared
        let newsFile = directory.appendingPathComponent("news.json")
        let readFile = directory.appendingPathComponent("read.json")
        let feedsFile = directory.appendingPathComponent("feeds.json")

        Task { @MainActor in
            defer { busy = false }
            // 1) 读盘 + 解码全部离主线程：iCloud 按需下载、几 MB JSON 解码不再卡 UI
            let files: CloudFiles = await Task.detached(priority: .utility) {
                CloudFiles(
                    news: (try? Data(contentsOf: newsFile)).flatMap { NewsStore.decodeCloudItems($0) },
                    read: (try? Data(contentsOf: readFile)).flatMap { CloudReadPayload.decode($0) },
                    feeds: (try? Data(contentsOf: feedsFile)).flatMap { try? JSONDecoder().decode(RSSSyncPayload.self, from: $0) }
                )
            }.value

            // 2) 合并在主线程（要改 store / rss 状态）
            var added = 0
            if let list = files.news { added = store.absorbCloudNews(list) }
            if let p = files.read { store.absorbCloudRead(read: p.read, unread: p.unread) }
            var feedChanges = 0
            if let p = files.feeds { feedChanges = rss.absorbCloud(p) }
            receivedCount += added

            // 3) 主线程取快照（值拷贝），编码 + 写盘离主线程；内容一致就不落盘
            applyingRemote = true
            let newsSnapshot = store.items
            let readSnapshot = store.cloudReadSnapshot()
            let feedsSnapshot = rss.cloudSnapshot()
            await Task.detached(priority: .utility) {
                if let data = NewsStore.encodeCloudItems(newsSnapshot) { Self.writeIfChanged(data, to: newsFile) }
                if let p = readSnapshot, let data = try? JSONEncoder().encode(p) { Self.writeIfChanged(data, to: readFile) }
                if let data = try? JSONEncoder().encode(feedsSnapshot) { Self.writeIfChanged(data, to: feedsFile) }
            }.value
            applyingRemote = false

            lastSync = Date()
            healthy = true
            if added > 0 || feedChanges > 0 {
                var parts: [String] = []
                if added > 0 { parts.append("\(added) 条新闻") }
                if feedChanges > 0 { parts.append("\(feedChanges) 个订阅源") }
                state = "已同步 · 从其它设备合并 " + parts.joined(separator: "、")
            } else {
                state = "已同步"
            }
        }
    }

    private nonisolated static func writeIfChanged(_ data: Data, to url: URL) {
        if let old = try? Data(contentsOf: url), old == data { return }
        try? data.write(to: url, options: .atomic)
    }
}
