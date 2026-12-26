import SwiftUI
import AppKit

/// 窗口背景开关：默认是玻璃底（侧栏透出桌面的毛玻璃），
/// 打开「不透明」后整个窗口铺一层实色，背景里动的东西不会渗进来。
final class WindowStyle: ObservableObject {
    static let shared = WindowStyle()

    private static let key = "opaqueWindowBackground"
    static let didChange = Notification.Name("shijing.windowStyleDidChange")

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
