import AppKit
import Foundation
import CryptoKit

/// 点侧边栏左上角的版本号触发：查 GitHub Releases 的最新版本，比对后给出提示。
enum UpdateChecker {
    static let repo = "iwinkers/shijing"
    static let releasesPage = "https://github.com/iwinkers/shijing/releases"

    /// 把网络错误翻成人话
    private static func errorText(_ error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .badServerResponse: return "GitHub 接口返回非正常响应（可能被限流）"
            case .notConnectedToInternet: return "当前设备没联网"
            case .timedOut: return "请求超时"
            case .cannotParseResponse: return "返回内容里没找到版本号"
            default: return urlError.localizedDescription
            }
        }
        return error.localizedDescription
    }

    /// 当前安装的版本号（取自 Info.plist，与品牌区显示一致）
    static var currentVersion: String {
        let info = Bundle.main.infoDictionary
        return info?["CFBundleShortVersionString"] as? String ?? Theme.appVersion
    }

    private static var isChecking = false

    /// 检查更新；结果用系统弹窗告知。已经在检查时直接忽略重复点击。
    static func check() {
        guard !isChecking else { return }
        isChecking = true
        Task { @MainActor in
            defer { isChecking = false }
            do {
                let latest = try await fetchLatestTag()
                let current = currentVersion
                if compare(latest, current) > 0 {
                    let alert = NSAlert()
                    alert.messageText = "发现新版本 \(latest)"
                    alert.informativeText = "当前版本 \(current)，GitHub 上已有 \(latest)。可以直接在应用内下载安装并自动重启。"
                    alert.addButton(withTitle: "立即更新")
                    alert.addButton(withTitle: "打开发布页")
                    alert.addButton(withTitle: "稍后")
                    NSApp.activate(ignoringOtherApps: true)
                    switch alert.runModal() {
                    case .alertFirstButtonReturn:
                        installUpdate(to: latest)
                    case .alertSecondButtonReturn:
                        if let url = URL(string: "\(releasesPage)/tag/v\(latest)") {
                            NSWorkspace.shared.open(url)
                        }
                    default:
                        break
                    }
                } else {
                    let alert = NSAlert()
                    alert.messageText = "已是最新版本"
                    alert.informativeText = "当前版本 \(current)，GitHub 上没有更新的版本。"
                    alert.addButton(withTitle: "好")
                    NSApp.activate(ignoringOtherApps: true)
                    alert.runModal()
                }
            } catch {
                let alert = NSAlert()
                alert.messageText = "检查更新失败"
                alert.informativeText = "线上版本号这次没拉到（\(errorText(error))）。可以稍后再试，或直接打开 \(releasesPage)。"
                alert.addButton(withTitle: "打开 GitHub")
                alert.addButton(withTitle: "好")
                NSApp.activate(ignoringOtherApps: true)
                if alert.runModal() == .alertFirstButtonReturn,
                   let url = URL(string: releasesPage) {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    /// 拉线上最新版本号。四个源并行取，各自成功就参与比较，取其中最大的版本号：
    /// 这样既不怕某个源被限流/拦成 403，也不会被某个 CDN 的旧缓存骗成「已是最新」。
    private static func fetchLatestTag() async throws -> String {
        let plistSources = [
            "https://raw.githubusercontent.com/iwinkers/shijing/main/Info.plist",
            "https://ghproxy.net/https://raw.githubusercontent.com/iwinkers/shijing/main/Info.plist",
            "https://cdn.jsdelivr.net/gh/iwinkers/shijing@main/Info.plist"
        ]
        var lastError: Error = URLError(.badServerResponse)

        let found: String? = await withTaskGroup(of: Result<String, Error>.self) { group -> String? in
            group.addTask {
                do { return .success(try await Self.fetchFromRedirect()) } catch { return .failure(error) }
            }
            group.addTask {
                do { return .success(try await Self.fetchFromAPI()) } catch { return .failure(error) }
            }
            group.addTask {
                do { return .success(try await Self.fetchFromAPI(mirror: true)) } catch { return .failure(error) }
            }
            for source in plistSources {
                group.addTask {
                    do { return .success(try await Self.fetchFromPlist(source)) } catch { return .failure(error) }
                }
            }
            var best: String?
            for await result in group {
                switch result {
                case .success(let tag):
                    if let current = best {
                        if compare(tag, current) > 0 { best = tag }
                    } else {
                        best = tag
                    }
                case .failure(let error):
                    lastError = error
                }
            }
            return best
        }
        if let found { return found }
        throw lastError
    }

    private static func fetchFromAPI(mirror: Bool = false) async throws -> String {
        let base = mirror
            ? "https://gh-proxy.com/https://api.github.com/repos/\(repo)/releases/latest"
            : "https://api.github.com/repos/\(repo)/releases/latest"
        guard let url = URL(string: base) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("shijing-mac", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        struct Release: Decodable { let tag_name: String }
        let release = try JSONDecoder().decode(Release.self, from: data)
        return release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
    }

    /// 直接访问 releases/latest 让 GitHub 跳到 /releases/tag/vX.Y.Z，从最终地址里读版本号：
    /// 这是发布后立即生效的一条，不占 api 配额，也不受 raw/jsDelivr 缓存影响。
    private static func fetchFromRedirect() async throws -> String {
        guard let url = URL(string: "https://github.com/\(repo)/releases/latest") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD" // 只为读跳转后的最终地址，不必把整页发布页 HTML 下载下来
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("shijing-mac", forHTTPHeaderField: "User-Agent")
        let (_, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let finalURL = http.url else {
            throw URLError(.badServerResponse)
        }
        let last = finalURL.lastPathComponent
        guard last.hasPrefix("v"), last.count > 1 else { throw URLError(.cannotParseResponse) }
        return String(last.dropFirst())
    }

    /// 从 Info.plist 文本里取版本号（不依赖 API 配额，也不会被 GitHub 网页限流）
    private static func fetchFromPlist(_ urlString: String) async throws -> String {
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("shijing-mac", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let text = String(data: data, encoding: .utf8) else {
            throw URLError(.badServerResponse)
        }
        guard let range = text.range(of: "<key>CFBundleShortVersionString</key>") else {
            throw URLError(.cannotParseResponse)
        }
        let tail = text[range.upperBound...]
        guard let open = tail.range(of: "<string>"),
              let close = tail.range(of: "</string>", range: open.upperBound..<tail.endIndex) else {
            throw URLError(.cannotParseResponse)
        }
        let value = String(tail[open.upperBound..<close.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw URLError(.cannotParseResponse) }
        return value.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
    }

    /// 按点分数字比较版本，返回 1 / 0 / -1
    static func compare(_ a: String, _ b: String) -> Int {
        let left = a.split(separator: ".").map { Int($0) ?? 0 }
        let right = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(left.count, right.count) {
            let l = i < left.count ? left[i] : 0
            let r = i < right.count ? right[i] : 0
            if l != r { return l > r ? 1 : -1 }
        }
        return 0
    }

    // MARK: - 应用内更新（下载 dmg → 挂载校验 → 暂存 → 后台脚本覆盖安装并重启）

    private enum UpdateError: LocalizedError {
        case network
        case install
        case checksum

        var errorDescription: String? {
            switch self {
            case .network: return "更新包下载失败（直连与加速镜像都没拿到）"
            case .install: return "安装包校验没通过（包内版本与线上版本不一致，或挂载失败）"
            case .checksum: return "下载到的更新包不完整（大小或指纹对不上）"
            }
        }
    }

    /// 仓库里的更新清单：指向本轮 dmg 的国内高速直链（豆包 CDN），并带大小与 SHA256
    struct UpdateManifest {
        var dmgURL: URL
        var size: Int?
        var sha256: String?
    }

    /// 读 data/update.json（三源并行），只有版本号与本轮目标一致才认，避免 CDN 缓存旧清单把下载带偏
    private static func fetchUpdateManifest(for version: String) async -> UpdateManifest? {
        // 四个源并行：raw 在国内时好时坏，jsDelivr 走 tag 版本（不带分支缓存，发布即生效），
        // 再用 ghproxy 兜一次；只要有一源拿到本轮版本的清单就能走直链下载
        let rawMain = "https://raw.githubusercontent.com/iwinkers/shijing/main/data/update.json"
        let sources = [
            "https://cdn.jsdelivr.net/gh/iwinkers/shijing@v\(version)/data/update.json",
            rawMain,
            "https://gh-proxy.com/" + rawMain,
            "https://cdn.jsdelivr.net/gh/iwinkers/shijing@main/data/update.json"
        ]
        struct ManifestJSON: Decodable {
            let version: String
            let dmg: String
            let size: Int?
            let sha256: String?
        }
        return await withTaskGroup(of: ManifestJSON?.self) { group -> UpdateManifest? in
            for source in sources {
                group.addTask {
                    guard let url = URL(string: source) else { return nil }
                    var request = URLRequest(url: url)
                    request.timeoutInterval = 12
                    request.cachePolicy = .reloadIgnoringLocalCacheData
                    request.setValue("shijing-mac", forHTTPHeaderField: "User-Agent")
                    guard let (data, response) = try? await URLSession.shared.data(for: request),
                          (response as? HTTPURLResponse)?.statusCode == 200,
                          let json = try? JSONDecoder().decode(ManifestJSON.self, from: data) else {
                        return nil
                    }
                    return json
                }
            }
            var picked: UpdateManifest?
            for await json in group {
                guard picked == nil, let json, compare(json.version, version) == 0,
                      let dmgURL = URL(string: json.dmg), dmgURL.scheme == "https" else { continue }
                picked = UpdateManifest(dmgURL: dmgURL, size: json.size, sha256: json.sha256)
                // 拿到就不再等其余源（raw 在国内常卡到超时，会把准备阶段拖十几秒）
                group.cancelAll()
                break
            }
            return picked
        }
    }

    private static var isInstalling = false

    /// 下载安装包并就地替换，完成后自动重启
    static func installUpdate(to version: String) {
        guard !isInstalling else { return }
        isInstalling = true
        let panel = ProgressPanel()
        panel.show("正在下载更新包…")
        Task { @MainActor in
            do {
                guard let dmgURL = URL(string:
                    "https://github.com/\(repo)/releases/download/v\(version)/shijing-\(version).dmg") else {
                    throw UpdateError.network
                }
                panel.show("正在准备更新包…")
                let manifest = await fetchUpdateManifest(for: version)
                let dmgPath = try await downloadDMG(url: dmgURL, version: version,
                                                   manifest: manifest, panel: panel)
                panel.show("正在校验安装包…")
                // 挂载 dmg / 拷贝 .app / 卸载都是同步阻塞活儿，丢到后台，别卡住主线程让进度转圈停摆
                let staged = try await Task.detached(priority: .userInitiated) {
                    try Self.prepareStagedApp(dmgPath: dmgPath, expectedVersion: version)
                }.value
                panel.show("正在安装，完成后将自动重启…")
                try installAndRelaunch(stagedApp: staged)
                // 覆盖安装已交给后台脚本，稍等片刻退出主进程，由脚本拉起新包
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                    NSApp.terminate(nil)
                }
            } catch {
                panel.close()
                isInstalling = false
                NSLog("✗ 应用内更新失败：%@", error.localizedDescription)
                let alert = NSAlert()
                alert.messageText = "应用内更新没成功"
                alert.informativeText = "\(error.localizedDescription)。可以改从发布页手动下载 \(version)。"
                alert.addButton(withTitle: "打开发布页")
                alert.addButton(withTitle: "好")
                NSApp.activate(ignoringOtherApps: true)
                if alert.runModal() == .alertFirstButtonReturn,
                   let url = URL(string: "\(releasesPage)/tag/v\(version)") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    /// 下载顺序：先走仓库清单里的国内直链（豆包 CDN，实测 8MB 约 3 秒），
    /// 再走两个 GitHub 加速镜像（实测 gh-proxy.com 约 120KB/s，ghproxy.net 更慢，所以给足超时），
    /// 最后才直连 GitHub（国内附件域名常年卡死，只留很短窗口）。
    private static func downloadCandidates(for url: URL, manifest: UpdateManifest?)
        -> [(label: String, url: URL, timeout: TimeInterval)] {
        var list: [(String, URL, TimeInterval)] = []
        if let manifest { list.append(("直链", manifest.dmgURL, 60)) }
        let raw = url.absoluteString
        if let mirror = URL(string: "https://gh-proxy.com/" + raw) { list.append(("加速镜像", mirror, 200)) }
        if let mirror = URL(string: "https://ghproxy.net/" + raw) { list.append(("备用镜像", mirror, 260)) }
        list.append(("直连", url, 25))
        return list
    }

    private static func downloadDMG(url: URL, version: String, manifest: UpdateManifest?,
                                    panel: ProgressPanel) async throws -> String {
        var lastError: Error = UpdateError.network
        for (index, candidate) in downloadCandidates(for: url, manifest: manifest).enumerated() {
            do {
                panel.show(index == 0 && manifest != nil
                           ? "正在下载更新包…"
                           : "正在通过加速镜像下载（包稍大，请稍等）…")
                var request = URLRequest(url: candidate.url)
                request.timeoutInterval = candidate.timeout
                request.cachePolicy = .reloadIgnoringLocalCacheData
                request.setValue("shijing-mac", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200, !data.isEmpty else {
                    throw UpdateError.network
                }
                // 完整性校验：大小必须完全一致；有指纹就再比一次 SHA256
                if let expected = manifest?.size, expected != data.count {
                    throw UpdateError.checksum
                }
                if let expected = manifest?.sha256, !expected.isEmpty {
                    let digest = SHA256.hash(data: data).compactMap { String(format: "%02x", $0) }.joined()
                    guard digest.lowercased() == expected.lowercased() else { throw UpdateError.checksum }
                }
                let dest = URL(fileURLWithPath: NSTemporaryDirectory())
                    .appendingPathComponent("shijing-update-\(version).dmg")
                try? FileManager.default.removeItem(at: dest)
                try data.write(to: dest)
                NSLog("✓ 更新包已下载：%d 字节（源 %@）", data.count, candidate.label)
                return dest.path
            } catch {
                lastError = error
                NSLog("✗ 更新包源 %@ 失败：%@", candidate.label, error.localizedDescription)
            }
        }
        throw lastError
    }

    /// 挂载 dmg → 找卷内 .app → 自检版本与目标一致 → 拷到暂存目录
    private static func prepareStagedApp(dmgPath: String, expectedVersion: String) throws -> URL {
        let out = try runProcess("/usr/bin/hdiutil",
                                 ["attach", "-nobrowse", "-readonly", "-plist", dmgPath])
        let plist = try PropertyListSerialization.propertyList(from: out, options: [], format: nil)
        let entities = (plist as? [String: Any])?["system-entities"] as? [[String: Any]] ?? []
        guard let mount = entities.compactMap({ $0["mount-point"] as? String }).first else {
            throw UpdateError.install
        }
        defer { _ = try? runProcess("/usr/bin/hdiutil", ["detach", mount]) }

        let fm = FileManager.default
        let mountURL = URL(fileURLWithPath: mount)
        let entries = try fm.contentsOfDirectory(atPath: mount)
        guard let appName = entries.first(where: { $0.hasSuffix(".app") }) else { throw UpdateError.install }
        let sourceApp = mountURL.appendingPathComponent(appName)

        guard let bundle = Bundle(url: sourceApp),
              let ver = bundle.infoDictionary?["CFBundleShortVersionString"] as? String,
              compare(expectedVersion, ver) == 0 else {
            throw UpdateError.install
        }

        let stagingRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("shijing-update-staging")
        try? fm.removeItem(at: stagingRoot)
        // 暂存目录里的名字要和当前运行包一致，脚本才能原样盖过去
        let currentName = URL(fileURLWithPath: Bundle.main.bundlePath).lastPathComponent
        let stagingApp = stagingRoot.appendingPathComponent(currentName)
        try fm.createDirectory(at: stagingApp.deletingLastPathComponent(),
                               withIntermediateDirectories: true)
        try fm.copyItem(at: sourceApp, to: stagingApp)
        return stagingApp
    }

    /// 后台脚本等主进程退出后覆盖安装并重开
    private static func installAndRelaunch(stagedApp: URL) throws {
        let dest = Bundle.main.bundlePath
        let script = """
        #!/bin/sh
        exec >> /tmp/shijing-update.log 2>&1
        sleep 1.6
        for pid in $(pgrep -x Shijing); do kill "$pid" 2>/dev/null; done
        sleep 0.8
        # 不删除整个 .app：原地合并覆盖。删包会被系统当成卸载，通知/TCC 授权可能被清掉。
        mkdir -p "\(dest)"
        /bin/cp -Rf "\(stagedApp.path)/." "\(dest)/"
        /usr/bin/xattr -dr com.apple.quarantine "\(dest)" 2>/dev/null
        INSTALLED_VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "\(dest)/Contents/Info.plist" 2>/dev/null)
        echo "installed version: $INSTALLED_VER"
        /usr/bin/open "\(dest)"
        """
        let scriptURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("shijing-update.sh")
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = [scriptURL.path]
        try proc.run()
    }

    @discardableResult
    private static func runProcess(_ launchPath: String, _ args: [String]) throws -> Data {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: launchPath)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw UpdateError.install }
        return data
    }

    /// 下载/安装过程中停在小面板上报进度，别让人以为点了没反应
    private final class ProgressPanel {
        private let window: NSWindow
        private let label: NSTextField

        init() {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 104),
                             styleMask: [.titled], backing: .buffered, defer: false)
            w.title = "正在更新市井"
            w.isReleasedWhenClosed = false
            w.level = .floating
            w.center()
            let holder = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 104))
            let spinner = NSProgressIndicator(frame: NSRect(x: 24, y: 42, width: 20, height: 20))
            spinner.style = .spinning
            spinner.startAnimation(nil)
            let l = NSTextField(labelWithString: "正在下载更新包…")
            l.font = .systemFont(ofSize: 13)
            l.frame = NSRect(x: 54, y: 42, width: 292, height: 20)
            holder.addSubview(spinner)
            holder.addSubview(l)
            w.contentView = holder
            window = w
            label = l
        }

        func show(_ text: String) {
            label.stringValue = text
            if !window.isVisible { window.makeKeyAndOrderFront(nil) }
            window.display()
        }

        func close() { window.orderOut(nil) }
    }
}
