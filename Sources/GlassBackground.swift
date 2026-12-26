import SwiftUI
import AppKit

/// 与应用搭一致的窗口玻璃底：底层是 NSVisualEffectView(.underWindowBackground)，
/// 上面盖一层很淡的白，让整体色阶贴近应用搭那种「浅灰玻璃」，而不是纯白或深灰。
/// 打开「窗口背景」开关后改为实色底，桌面里动的东西不再透进来。
struct GlassBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground
    /// 玻璃上叠加的白色比例（0＝只用系统材质，1＝纯白）
    var tint: CGFloat = 0.5

    func makeNSView(context: Context) -> GlassHostView {
        let v = GlassHostView()
        v.material = material
        v.tint = tint
        return v
    }

    func updateNSView(_ v: GlassHostView, context: Context) {
        v.material = material
        v.tint = tint
    }
}

/// 玻璃底的实际宿主：跟随「窗口背景」开关在毛玻璃与实色之间切换
final class GlassHostView: NSView {
    private let fx = NSVisualEffectView()
    private let tintView = NSView()
    private let solidView = SolidFillView()
    private var token: NSObjectProtocol?

    var material: NSVisualEffectView.Material = .underWindowBackground {
        didSet { fx.material = material }
    }
    /// 玻璃上那层白的比例。深色下必须很轻，否则整窗被冲成脏灰（深色观感差的主因）。
    var tint: CGFloat = 0.5 {
        didSet { applyTint() }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true

        solidView.autoresizingMask = [.width, .height]
        solidView.frame = bounds
        addSubview(solidView)

        fx.blendingMode = .behindWindow
        fx.state = .active
        fx.material = material
        fx.autoresizingMask = [.width, .height]
        fx.frame = bounds
        addSubview(fx)

        tintView.wantsLayer = true
        tintView.autoresizingMask = [.width, .height]
        tintView.frame = bounds
        addSubview(tintView)
        applyTint()

        token = NotificationCenter.default.addObserver(forName: WindowStyle.didChange,
                                                       object: nil,
                                                       queue: .main) { [weak self] _ in
            self?.applyMode()
        }
        applyMode()
        if ProcessInfo.processInfo.environment["SHIJING_DUMP"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { WindowStyle.dumpTreeIfNeeded() }
        }
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        if let token { NotificationCenter.default.removeObserver(token) }
    }

    private func applyTint() {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        // 深色：只留一点点白雾提亮玻璃，别把整窗压成灰；浅色：原来的 0.5 白让色阶接近应用搭
        let alpha = dark ? min(tint * 0.18, 0.09) : tint
        tintView.layer?.backgroundColor = NSColor.white.withAlphaComponent(alpha).cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyTint()
        (subviews.compactMap { $0 as? SidebarPlateView }.first)?.needsDisplay = true
    }

    override func layout() {
        super.layout()
        fx.frame = bounds
        tintView.frame = bounds
        solidView.frame = bounds
    }

    private func applyMode() {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        // 深色下背后玻璃会把亮桌面壁纸采进来，整窗被洗成脏灰；深色一律走系统窗口实底
        let opaque = WindowStyle.shared.isOpaque || dark
        fx.isHidden = opaque
        tintView.isHidden = opaque
        solidView.isHidden = !opaque
        solidView.needsDisplay = true
    }
}

/// 实色底：用窗口底色直接绘制，跟随浅色/深色外观自动取色
final class SolidFillView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        (dark ? NSColor(srgbRed: 0.102, green: 0.102, blue: 0.107, alpha: 1)
              : NSColor.windowBackgroundColor).setFill()
        dirtyRect.fill()
    }
}

/// 侧栏实色板：铺在侧栏列最底层，透明度跟随「侧边栏不透明度」。
/// 颜色取窗口底色，随浅色/深色外观自动切换。
final class SidebarPlateView: NSView {
    override var isFlipped: Bool { true }

    /// 深色用比窗口底色更浅一点的炭灰（死黑会显得脏），浅色用干净的浅灰
    private var plateColor: NSColor {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return dark
            ? NSColor(srgbRed: 0.148, green: 0.150, blue: 0.158, alpha: 1)
            : NSColor(srgbRed: 0.930, green: 0.929, blue: 0.922, alpha: 1)
    }

    override func draw(_ dirtyRect: NSRect) {
        plateColor.setFill()
        dirtyRect.fill()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
