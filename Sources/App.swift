import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        // 新闻 / 体育拉到新内容时发系统通知，先在这里把授权与前台横幅准备好
        Notifier.shared.prepare()
        // 调试口：SHIJING_NOTIFY_TEST=1 启动时发一条测试通知，用来核对授权与横幅
        if ProcessInfo.processInfo.environment["SHIJING_NOTIFY_TEST"] == "1" {
            Notifier.shared.post(key: "test", title: "市井 · 通知测试",
                                 body: "新闻 / 体育有新内容时会这样提醒你")
        }
        // 调试口：SHIJING_UPDATE_TEST=<版本号> 启动后直接跑一次应用内更新（无人值守验证整条链路）
        if let target = ProcessInfo.processInfo.environment["SHIJING_UPDATE_TEST"], !target.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                UpdateChecker.installUpdate(to: target)
            }
        }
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
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
                                               object: nil, queue: .main) { note in
            guard let w = note.object as? NSWindow,
                  Self.mainWindows().first === w else { return }
            Self.saveMainWindowFrame()
        }
        // 记住上次关闭时的窗口大小与位置
        for delay in [0.05, 0.3, 0.7, 1.2] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { Self.attachFrameAutosave() }
        }
        // 首次启动且从未有记录时，给一个合适大小并居中；之后一律沿用用户自己的窗口尺寸
        if !UserDefaults.standard.bool(forKey: "didSetInitialFrame"),
           Self.savedFrameRect() == nil {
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

    static let frameKey = "mainWindowFrame"

    /// 给 SwiftUI 建出来的主窗口恢复上次关闭时的尺寸与位置
    static func attachFrameAutosave() {
        for window in mainWindows() {
            if let r = savedFrameRect(),
               r.width >= window.minSize.width, r.height >= window.minSize.height,
               frameIsOnScreen(r) {
                window.setFrame(r, display: true)
            }
            window.isRestorable = false // 关掉 SwiftUI 自带的窗口状态恢复，尺寸只认我们自己这份记录
        }
    }

    /// 读回上次保存的窗口 frame
    static func savedFrameRect() -> NSRect? {
        guard let s = UserDefaults.standard.string(forKey: frameKey) else { return nil }
        let r = NSRectFromString(s)
        return (r.width > 200 && r.height > 200) ? r : nil
    }

    /// 关闭窗口 / 退出时主动落盘（saveFrame(usingName:) 退出时来不及写盘，直接写 UserDefaults 并同步）
    static func saveMainWindowFrame() {
        guard let w = mainWindows().first else { return }
        UserDefaults.standard.set(NSStringFromRect(w.frame), forKey: frameKey)
        UserDefaults.standard.synchronize()
    }

    /// 找出真正的主窗口（排除设置、关于等辅助窗口，按面积取最大的一个）
    static func mainWindows() -> [NSWindow] {
        let candidates = NSApp.windows.filter {
            $0.canBecomeMain && !$0.isSheet && $0.styleMask.contains(.titled) && !($0 is NSPanel)
        }
        guard let biggest = candidates.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
        else { return [] }
        return [biggest]
    }

    /// 记录下的 frame 是否仍落在某块屏幕上
    static func frameIsOnScreen(_ frame: NSRect) -> Bool {
        let screens = NSScreen.screens.map(\.visibleFrame)
        guard !screens.isEmpty else { return true }
        return screens.contains { $0.intersects(frame) }
    }

    /// 窗口标题置空并隐藏，避免 macOS 26 把「市井」画在主面板/侧栏左上角
    static func clearWindowTitles() {
        for window in NSApp.windows where window.canBecomeMain {
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            // 默认窗口透明、底色交给内容层的玻璃材质；开了「窗口背景」不透明就一律实色
            WindowStyle.apply(to: window)
            if !window.title.isEmpty { window.title = "" }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        Self.saveMainWindowFrame()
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
