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
        // 各栏目已不再在左上角显示栏目名与条数，标题栏只保留红绿灯，不显示窗口标题
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            for window in NSApp.windows where window.canBecomeMain {
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
            }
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
        WindowGroup("市井") {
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
                Button("同步数据") { store.syncFromURL() }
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
