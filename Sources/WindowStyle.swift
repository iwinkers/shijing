import SwiftUI
import AppKit

/// 窗口一律透明：底色交给内容层的玻璃材质，侧栏才能透出桌面。
/// （原「窗口背景」不透明开关已按需求删除，不再有整窗实色模式。）
final class WindowStyle: ObservableObject {
    static let shared = WindowStyle()

    private static let transparencyKey = "sidebarTransparency"
    static let didChange = Notification.Name("shijing.windowStyleDidChange")

    /// 侧栏透明度存储值 0…1：0 最实（色板盖满），1 最透（最能看到桌面）。
    /// 对外统一用 `sidebarOpacity`（不透明度）呈现，两者互为补值。
    @Published var sidebarTransparency: Double {
        didSet {
            let clamped = min(max(sidebarTransparency, 0), 1)
            if clamped != sidebarTransparency { sidebarTransparency = clamped; return }
            guard oldValue != sidebarTransparency else { return }
            UserDefaults.standard.set(sidebarTransparency, forKey: Self.transparencyKey)
            NotificationCenter.default.post(name: Self.didChange, object: nil)
        }
    }

    /// 侧栏不透明度 0…1：0 完全透明（只剩系统毛玻璃），1 完全实底。滑块就用这个语义。
    var sidebarOpacity: Double {
        get { 1 - sidebarTransparency }
        set { sidebarTransparency = 1 - newValue }
    }

    private init() {
        if UserDefaults.standard.object(forKey: Self.transparencyKey) == nil {
            sidebarTransparency = 1
        } else {
            sidebarTransparency = min(max(UserDefaults.standard.double(forKey: Self.transparencyKey), 0), 1)
        }
    }

    /// 把所有主窗口对齐「透明窗 + 清底色」，behindWindow 玻璃才能采到桌面
    static func applyToWindows() {
        for window in NSApp.windows where window.canBecomeMain {
            window.isOpaque = false
            window.backgroundColor = .clear
        }
    }

    /// 给单个窗口用（窗口刚建出来时也要摆好）
    static func apply(to window: NSWindow) {
        window.isOpaque = false
        window.backgroundColor = .clear
    }
}