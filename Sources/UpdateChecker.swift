import AppKit
import Foundation

/// 点侧边栏左上角的版本号触发：查 GitHub Releases 的最新版本，比对后给出提示。
enum UpdateChecker {
    static let repo = "iwinkers/shijing"
    static let releasesPage = "https://github.com/iwinkers/shijing/releases"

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
                alert.informativeText = "没能连上 GitHub（\(error.localizedDescription)）。可以稍后再试，或直接打开 \(releasesPage)。"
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

    /// 取最新 release 的 tag（形如 v1.40），去掉前缀
    private static func fetchLatestTag() async throws -> String {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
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
