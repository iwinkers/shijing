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
            Self.applySidebarOpacity(force: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Self.applySidebarOpacity(force: true) }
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
        // 窗口缩放、侧栏折叠/展开、栏目切换后侧栏容器会重建，这里持续对齐实色板与玻璃透明度
        NotificationCenter.default.addObserver(forName: NSApplication.didUpdateNotification,
                                               object: nil, queue: .main) { _ in
            Self.applySidebarOpacity()
        }
    }

    /// 侧栏不透明度：侧栏列真正由 macOS 的 NSGlassEffectView（Liquid Glass）当底，
    /// SwiftUI 里叠颜色会被这层玻璃冲淡，所以改在 AppKit 层——
    /// 在侧栏容器最底层铺一块实色板（随容器自动伸缩），并让玻璃按不透明度淡出：
    /// 0% 玻璃原样（几乎全透）、100% 玻璃完全隐藏 + 实色板盖满（桌面透不进来）。
    static func dumpTreeIfNeeded() {
        guard ProcessInfo.processInfo.environment["SHIJING_DUMP"] != nil else { return }
        var dump = ""
        func walk(_ v: NSView, _ depth: Int) {
            dump += String(repeating: "  ", count: depth)
                + "\(type(of: v)) frame=\(v.frame) hidden=\(v.isHidden) alpha=\(v.alphaValue)\n"
            for sub in v.subviews where depth < 10 { walk(sub, depth + 1) }
        }
        for w in NSApp.windows where w.canBecomeMain {
            dump += "WINDOW \(w.frame)\n"
            if let root = w.contentView, let split = findSplitView(root) {
                if let col = sidebarColumn(in: split) {
                    dump += "SIDEBAR COLUMN \(col.frame) plate=\(col.subviews.contains { $0 is SidebarPlateView })\n"
                } else {
                    dump += "SIDEBAR COLUMN not found\n"
                }
            }
            if let c = w.contentView { walk(c, 1) }
        }
        do {
            try dump.write(toFile: NSHomeDirectory() + "/shijing_hierarchy.txt", atomically: true, encoding: .utf8)
        } catch {
            NSLog("SHIJING_DUMP hierarchy write failed: %@", error.localizedDescription)
        }
        applySidebarOpacity(force: true)
        // 离屏渲染窗口内容，用于在锁屏/无显示时确认侧栏实色板真的画出来了
        for w in NSApp.windows where w.canBecomeMain {
            guard let root = w.contentView else { continue }
            guard let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { continue }
            root.cacheDisplay(in: root.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                do {
                    try png.write(to: URL(fileURLWithPath: NSHomeDirectory() + "/shijing_window.png"))
                } catch {
                    NSLog("SHIJING_DUMP png write failed: %@", error.localizedDescription)
                }
            }
        }
    }

    private static var lastSidebarApply = Date.distantPast

    static func applySidebarOpacity(force: Bool = false) {
        let now = Date()
        if !force, now.timeIntervalSince(lastSidebarApply) < 0.25 { return }
        lastSidebarApply = now
        let opacity = CGFloat(shared.sidebarOpacity)
        for window in NSApp.windows where window.canBecomeMain {
            guard let root = window.contentView,
                  let split = findSplitView(root),
                  let sidebar = sidebarColumn(in: split) else { continue }
            // 侧栏容器本身可能是「玻璃层」，而侧栏内容就住在玻璃层的 ContentHolderView 里：
            // 直接把玻璃 alpha 调低会把内容一起冲淡（侧栏整片发灰、字看不清）。
            // 所以实色板塞进玻璃层自己的内容容器最底层——玻璃材质之上、内容之下——
            // 由它盖住玻璃，玻璃永远保持 alpha 1。
            let host = glassHost(for: sidebar) ?? sidebar
            let plate: SidebarPlateView
            if let existing = host.subviews.compactMap({ $0 as? SidebarPlateView }).first {
                plate = existing
            } else {
                plate = SidebarPlateView()
                plate.autoresizingMask = [.width, .height]
                plate.frame = host.bounds
                if let first = host.subviews.first {
                    host.addSubview(plate, positioned: .below, relativeTo: first)
                } else {
                    host.addSubview(plate)
                }
            }
            if plate.superview != host {
                plate.removeFromSuperview()
                plate.autoresizingMask = [.width, .height]
                plate.frame = host.bounds
                host.addSubview(plate, positioned: .below, relativeTo: host.subviews.first)
            }
            plate.frame = host.bounds
            plate.alphaValue = opacity
            for glass in glassViews(in: sidebar) {
                glass.isHidden = false
                glass.alphaValue = 1
            }
        }
    }

    /// 侧栏玻璃层里装载内容的容器（NSGlassEffectView → ContentHolderView）；
    /// 找不到就返回玻璃层自己，实色板照样能盖住材质。
    private static func glassHost(for sidebar: NSView) -> NSView? {
        guard let glass = glassViews(in: sidebar).first else { return nil }
        if let holder = glass.subviews.first(where: { String(describing: type(of: $0)).contains("ContentHolder") }) {
            return holder
        }
        return glass
    }

    /// 侧栏列容器：左起、比整列窄、且不是那个 15pt 宽的边缘交互条
    private static func sidebarColumn(in split: NSSplitView) -> NSView? {
        let total = split.bounds.width
        let candidates = split.subviews.filter {
            $0.frame.minX <= 1 && $0.frame.height >= split.bounds.height - 1
            && $0.frame.width >= 100 && $0.frame.width < total * 0.95
        }
        return candidates.min { $0.frame.width < $1.frame.width }
    }

    private static func findSplitView(_ view: NSView) -> NSSplitView? {
        if let split = view as? NSSplitView, split.subviews.count >= 2 { return split }
        for sub in view.subviews { if let found = findSplitView(sub) { return found } }
        return nil
    }

    /// 侧栏里的玻璃层（macOS 26 是 NSGlassEffectView，旧系统是 NSVisualEffectView）
    private static func glassViews(in view: NSView) -> [NSView] {
        var result: [NSView] = []
        let name = String(describing: type(of: view))
        if name.contains("GlassEffectView") || view is NSVisualEffectView { result.append(view) }
        for sub in view.subviews { result.append(contentsOf: glassViews(in: sub)) }
        return result
    }

    /// 把所有主窗口的不透明属性与底色对齐当前设置
    static func applyToWindows() {
        let opaque = shared.isOpaque
        for window in NSApp.windows where window.canBecomeMain {
            window.isOpaque = opaque
            window.backgroundColor = opaque ? .windowBackgroundColor : .clear
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            applySidebarOpacity(force: true)
            dumpTreeIfNeeded()
        }
    }

    /// 给单个窗口用（窗口刚建出来时也要按设置摆好）
    static func apply(to window: NSWindow) {
        let opaque = shared.isOpaque
        window.isOpaque = opaque
        window.backgroundColor = opaque ? .windowBackgroundColor : .clear
    }
}
