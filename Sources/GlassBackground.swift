import SwiftUI
import AppKit

/// 与应用搭一致的窗口玻璃底：底层是 NSVisualEffectView(.underWindowBackground)，
/// 上面盖一层很淡的白，让整体色阶贴近应用搭那种「浅灰玻璃」，而不是纯白或深灰。
/// 深色下背后玻璃会把亮桌面壁纸采进来、整窗被洗成脏灰，所以深色用系统窗口实底；
/// 侧栏不受影响——侧栏自带 behindWindow 玻璃（SidebarGlass），照样透出桌面。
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

/// 玻璃底的实际宿主：浅色毛玻璃、深色实底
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
        applyMode()
    }

    override func layout() {
        super.layout()
        fx.frame = bounds
        tintView.frame = bounds
        solidView.frame = bounds
    }

    private func applyMode() {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        // 深色一律走系统窗口实底，避免亮壁纸把整窗洗成脏灰；浅色走毛玻璃
        fx.isHidden = dark
        tintView.isHidden = dark
        solidView.isHidden = !dark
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

/// 侧栏自己的 behindWindow 毛玻璃（与应用搭完全一致）：
/// 系统 sidebar 材质不可调，侧栏底色改由「这层玻璃 + 一层可调不透明度的窗口底色」接管，
/// 滑杆 0% 时只剩这层玻璃，桌面直接透进来。
struct SidebarGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .underWindowBackground
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.material = .underWindowBackground
        v.blendingMode = .behindWindow
        v.state = .active
    }
}