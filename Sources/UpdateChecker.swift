import AppKit
import Foundation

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
                    alert.informativeText = "当前版本 \(current)，GitHub 上已有 \(latest)。是否打开发布页下载？"
                    alert.addButton(withTitle: "打开发布页")
                    alert.addButton(withTitle: "稍后")
                    NSApp.activate(ignoringOtherApps: true)
                    if alert.runModal() == .alertFirstButtonReturn,
                       let url = URL(string: "\(releasesPage)/tag/v\(latest)") {
                        NSWorkspace.shared.open(url)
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
}
