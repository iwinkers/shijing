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
    var statusLine: String {
        guard enabled else { return "iCloud 同步已关闭" }
        guard folderURL != nil else { return "未开启 iCloud 云盘" }
        guard let last = lastSync else { return "等待同步…" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return "iCloud 已同步 · \(f.string(from: last))"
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
        defer { busy = false }

        let store = NewsStore.shared
        let newsFile = directory.appendingPathComponent("news.json")
        let readFile = directory.appendingPathComponent("read.json")
        let feedsFile = directory.appendingPathComponent("feeds.json")

        var added = 0
        if let data = try? Data(contentsOf: newsFile),
           let list = store.decodeCloudData(data) {
            added = store.absorbCloudNews(list)
        }
        if let data = try? Data(contentsOf: readFile),
           let payload = CloudReadPayload.decode(data) {
            store.absorbCloudRead(read: payload.read, unread: payload.unread)
        }

        // RSS 订阅源：按 url 双向合并，删除也传播
        let rss = RSSStore.shared
        var feedChanges = 0
        if let data = try? Data(contentsOf: feedsFile),
           let payload = try? JSONDecoder().decode(RSSSyncPayload.self, from: data) {
            feedChanges = rss.absorbCloud(payload)
        }
        receivedCount += added

        // 写回：内容一致就不落盘
        applyingRemote = true
        if let data = store.cloudNewsData() { writeIfChanged(data, to: newsFile) }
        if let payload = store.cloudReadSnapshot(),
           let data = try? JSONEncoder().encode(payload) {
            writeIfChanged(data, to: readFile)
        }
        if let data = try? JSONEncoder().encode(rss.cloudSnapshot()) {
            writeIfChanged(data, to: feedsFile)
        }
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

    private func writeIfChanged(_ data: Data, to url: URL) {
        if let old = try? Data(contentsOf: url), old == data { return }
        try? data.write(to: url, options: .atomic)
    }
}
