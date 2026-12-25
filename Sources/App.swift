import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        // 体育数据在后台先解析好，避免第一次点体育栏目时才在主线程解 275KB JSON
        DispatchQueue.global(qos: .userInitiated).async {
            _ = DataStore.shared.news.count
        }
        // 内置体育数据只是兜底：启动后再去仓库拉一次，有更新就地替换
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            DataStore.shared.refreshRemote()
        }
        // 主面板左上角不再出现「市井」：窗口标题清空，只保留红绿灯
        Self.clearWindowTitles()
        for delay in [0.2, 0.6, 1.2] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { Self.clearWindowTitles() }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification,
                                               object: nil, queue: .main) { _ in
            Self.clearWindowTitles()
        }
        // 首次启动给一个合适大小并居中，之后尊重用户自己的窗口尺寸
        if !UserDefaults.standard.bool(forKey: "didSetInitialFrame") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                guard let window = NSApp.windows.first(where: { $0.isVisible }) else { return }
                let screen = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
                var size = NSSize(width: 1040, height: 720)
                if let screen {
                    size.width = min(size.width, screen.width - 80)
                    size.height = min(size.height, screen.height - 60)
                }
                window.setContentSize(size)
                window.center()
                UserDefaults.standard.set(true, forKey: "didSetInitialFrame")
            }
        }
    }

    /// 窗口标题置空并隐藏，避免 macOS 26 把「市井」画在主面板/侧栏左上角
    static func clearWindowTitles() {
        for window in NSApp.windows where window.canBecomeMain {
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            if !window.title.isEmpty { window.title = "" }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct DailyNewsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = NewsStore.shared
    @StateObject private var cloud = CloudSync.shared

    var body: some Scene {
        WindowGroup("") {
            RootView()
                .environmentObject(store)
                .frame(minWidth: 860, minHeight: 560)
        }
        .defaultSize(width: 1060, height: 700)
        .defaultPosition(.center)
        .commands {
            CommandGroup(replacing: .newItem) { }
            CommandGroup(after: .textEditing) {
                Divider()
                Button("搜索") {
                    NotificationCenter.default.post(name: .focusSidebarSearch, object: nil)
                }
                .keyboardShortcut("f", modifiers: .command)
            }
            CommandGroup(after: .toolbar) {
                Button("立即同步 iCloud") { CloudSync.shared.syncNow() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Toggle("iCloud 同步", isOn: Binding(
                    get: { cloud.enabled },
                    set: { cloud.setEnabled($0) }
                ))
                Divider()
                Button("同步设置…") {
                    NotificationCenter.default.post(name: .showSyncSettings, object: nil)
                }
                .keyboardShortcut(",", modifiers: .command)
                Button("同步数据") {
                    store.syncFromURL()
                    DataStore.shared.refreshRemote(force: true)
                }
                .keyboardShortcut("r", modifiers: .command)
                Button("打开网页版") { NSWorkspace.shared.open(Theme.siteURL) }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .appInfo) {
                Button("关于 市井") {
                    let options: [NSApplication.AboutPanelOptionKey: Any] = [
                        .applicationName: "市井",
                        .applicationVersion: Theme.appVersion,
                        .credits: NSAttributedString(
                            string: "8 个栏目 · 每日 12 时 / 23 时更新",
                            attributes: [.font: NSFont.systemFont(ofSize: 11)]
                        )
                    ]
                    NSApp.orderFrontStandardAboutPanel(options: options)
                }
            }
        }
    }
}
