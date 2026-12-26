import SwiftUI
import AppKit

/// 窗口背景开关：默认是玻璃底（侧栏透出桌面的毛玻璃），
/// 打开「不透明」后整个窗口铺一层实色，背景里动的东西不会渗进来。
final class WindowStyle: ObservableObject {
    static let shared = WindowStyle()

    private static let key = "opaqueWindowBackground"
    private static let transparencyKey = "sidebarTransparency"
    static let didChange = Notification.Name("shijing.windowStyleDidChange")

    /// 侧栏透明度存储值 0…1：0 最实（白膜最重），1 最透（最能看到桌面）。
    /// 对外统一用 `sidebarOpacity`（不透明度）呈现，两者互为补值。
    @Published var sidebarTransparency: Double {
        didSet {
            let clamped = min(max(sidebarTransparency, 0), 1)
            if clamped != sidebarTransparency { sidebarTransparency = clamped; return }
            guard oldValue != sidebarTransparency else { return }
            UserDefaults.standard.set(sidebarTransparency, forKey: Self.transparencyKey)
            Self.applyToWindows()
            NotificationCenter.default.post(name: Self.didChange, object: nil)
        }
    }

    /// 侧栏不透明度 0…1：0 完全透明（只剩系统毛玻璃），1 完全实底。滑块就用这个语义。
    var sidebarOpacity: Double {
        get { 1 - sidebarTransparency }
        set { sidebarTransparency = 1 - newValue }
    }

    @Published var isOpaque: Bool {
        didSet {
            guard oldValue != isOpaque else { return }
            UserDefaults.standard.set(isOpaque, forKey: Self.key)
            Self.applyToWindows()
            NotificationCenter.default.post(name: Self.didChange, object: nil)
        }
    }

    private init() {
        isOpaque = UserDefaults.standard.bool(forKey: Self.key)
        if UserDefaults.standard.object(forKey: Self.transparencyKey) == nil {
            sidebarTransparency = 1
        } else {
            sidebarTransparency = min(max(UserDefaults.standard.double(forKey: Self.transparencyKey), 0), 1)
        }
    }

    /// 把所有主窗口的不透明属性与底色对齐当前设置
    static func applyToWindows() {
        let opaque = shared.isOpaque
        for window in NSApp.windows where window.canBecomeMain {
            window.isOpaque = opaque
            window.backgroundColor = opaque ? .windowBackgroundColor : .clear
        }
    }

    /// 给单个窗口用（窗口刚建出来时也要按设置摆好）
    static func apply(to window: NSWindow) {
        let opaque = shared.isOpaque
        window.isOpaque = opaque
        window.backgroundColor = opaque ? .windowBackgroundColor : .clear
    }
}
