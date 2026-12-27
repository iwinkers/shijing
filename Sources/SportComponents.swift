import AppKit
import QuartzCore

/// 异步加载网络图：可见才下载（列表里卡片成百上千，一次全发请求会拖死主线程），
/// 下载后按显示尺寸缩图再交给 NSImageView，滚动时不必再解大图。
final class AsyncImageView: NSImageView {
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 300
        c.totalCostLimit = 96 * 1024 * 1024
        return c
    }()
    private static let queue = DispatchQueue(label: "shijing.image.decode", qos: .userInitiated, attributes: .concurrent)
    /// 带超时的会话：慢图源/挂起的连接不再无限占住线程（旧 Data(contentsOf:) 无超时也无取消）
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 30
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    private var currentKey: NSString?
    private var pendingURL: String?
    private var started = false
    private var watching = false
    private var maxPixel: CGFloat = 480
    /// 当前下载任务：卡片复用换图时取消上一张，避免旧图回填与新图竞争
    private var task: URLSessionDataTask?
    var onLoad: ((NSImage?) -> Void)?
    /// 设为某个尺寸时，把图按「填满」方式居中裁剪成该尺寸（列表缩略图不再留灰边）
    var fillSize: NSSize?

    func load(urlString: String?, maxPixel: CGFloat = 480) {
        self.maxPixel = maxPixel
        pendingURL = urlString
        started = false
        task?.cancel(); task = nil
        guard let urlString, !urlString.isEmpty, let url = URL(string: urlString) else { return }
        let key = urlString as NSString
        currentKey = key
        if let cached = Self.cache.object(forKey: key) {
            image = fillSize.map { Self.filled(cached, to: $0) } ?? cached
            started = true
            return
        }
        _ = url
        watch()
        // 先按可见性判断一次（视图可能已经在屏上），否则等滚动/布局通知
        DispatchQueue.main.async { [weak self] in self?.checkVisible() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        watch()
        checkVisible()
    }

    private func watch() {
        guard !watching else { return }
        watching = true
        if let clip = enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(checkVisible),
                                                   name: NSView.boundsDidChangeNotification, object: clip)
        }
        postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(checkVisible),
                                               name: NSView.frameDidChangeNotification, object: self)
    }

    /// 开始下载后就不再需要监听滚动/布局，避免几百个卡片视图在每次滚动时都被回调
    private func stopWatching() {
        guard watching else { return }
        watching = false
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func checkVisible() {
        guard !started, pendingURL != nil, window != nil else { return }
        guard visibleRect.height > 0, visibleRect.width > 0 else { return }
        started = true
        stopWatching()
        start()
    }

    private func start() {
        guard let urlString = pendingURL, let url = URL(string: urlString) else { return }
        let key = urlString as NSString
        let limit = maxPixel
        task?.cancel()
        let t = Self.session.dataTask(with: url) { [weak self] data, _, _ in
            guard let self else { return }
            guard let data, !data.isEmpty else {
                DispatchQueue.main.async { self.onLoad?(nil) }
                return
            }
            // 解码缩图仍在并发队列，不占主线程；完成后回主线程按当前 key 回填
            Self.queue.async {
                let img = Self.downsample(data, maxPixel: limit)
                if let img { Self.cache.setObject(img, forKey: key, cost: Int(img.size.width * img.size.height * 4)) }
                DispatchQueue.main.async {
                    guard self.currentKey == key else { return }
                    let shown: NSImage? = {
                        guard let img else { return nil }
                        guard let s = self.fillSize else { return img }
                        return Self.filled(img, to: s)
                    }()
                    self.image = shown
                    self.onLoad?(shown)
                }
            }
        }
        task = t
        t.resume()
    }

    /// 等比放大到铺满目标框后居中裁掉多余部分（相当于 aspectFill）
    private static func filled(_ img: NSImage, to size: NSSize) -> NSImage {
        guard size.width > 0, size.height > 0, img.size.width > 0, img.size.height > 0 else { return img }
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                        pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return img }
        rep.size = size
        let dstAspect = size.width / size.height
        let srcAspect = img.size.width / img.size.height
        var src = NSRect(origin: .zero, size: img.size)
        if srcAspect > dstAspect {
            let w = img.size.height * dstAspect
            src = NSRect(x: (img.size.width - w) / 2, y: 0, width: w, height: img.size.height)
        } else if srcAspect < dstAspect {
            let h = img.size.width / dstAspect
            src = NSRect(x: 0, y: (img.size.height - h) / 2, width: img.size.width, height: h)
        }
        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            img.draw(in: NSRect(origin: .zero, size: size), from: src, operation: .copy, fraction: 1)
            ctx.flushGraphics()
        }
        NSGraphicsContext.restoreGraphicsState()
        let out = NSImage(size: size)
        out.addRepresentation(rep)
        return out
    }

    /// 按最大边缩图，避免把原图整张解码到内存
    private static func downsample(_ data: Data, maxPixel: CGFloat) -> NSImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return NSImage(data: data) }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
            return NSImage(data: data)
        }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
    }
}

/// 可点击圆角卡片底板
class CardView: NSView {
    var onClick: (() -> Void)?
    var hovered = false
    var cornerRadius: CGFloat = 14

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        applyBackground()
        let tracking = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(tracking)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 深色下用白色微提亮的浮层，别用 controlBackgroundColor 铺成死黑块
    private func applyBackground() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let color = dark
                ? NSColor.white.withAlphaComponent(hovered ? 0.16 : 0.10)
                : (hovered ? NSColor.controlColor : NSColor.controlBackgroundColor)
            layer?.backgroundColor = color.cgColor
            layer?.borderWidth = 1
            layer?.borderColor = (dark
                ? NSColor.white.withAlphaComponent(hovered ? 0.16 : 0.10)
                : NSColor.black.withAlphaComponent(0.07)).cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyBackground()
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        applyBackground()
    }
    override func mouseExited(with event: NSEvent) {
        hovered = false
        applyBackground()
    }
    override func mouseDown(with event: NSEvent) { onClick?() }

    /// 子控件不拦截点击，整张卡片接收点击
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }
}

extension NSStackView {
    /// 纵向栈内让子视图与栈同宽（NSStackView 默认只按固有宽度排布，会居中留白）
    func addFullWidth(_ view: NSView) {
        addArrangedSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    }
}

// MARK: - 液态玻璃分组条

/// 胶囊分组条：外层是系统原生液态玻璃（NSGlassEffectView），选中项是一枚浅色胶囊 + 强调色文字，
/// 对齐系统「音乐」「App Store」顶部那排分段的样子，替代 NSSegmentedControl 的默认灰底。
/// 玻璃条上的高光/描边层：不接收点击，只负责把「液态玻璃」的镜面反光画出来
private final class GlassSheenView: NSView {
    var radius: CGFloat = 16
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var isOpaque: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        guard r.width > 2, r.height > 2 else { return }
        let path = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
        // 上半部的镜面渐变（液态玻璃在深色底上主要靠这一层反光）
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        let top = NSRect(x: r.minX, y: r.maxY - r.height * 0.62, width: r.width, height: r.height * 0.62)
        let grad = NSGradient(colors: [NSColor.white.withAlphaComponent(0.20),
                                       NSColor.white.withAlphaComponent(0.05),
                                       NSColor.white.withAlphaComponent(0.0)])
        grad?.draw(in: top, angle: -90)
        // 底部一点环境反光
        let bottom = NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height * 0.3)
        NSGradient(colors: [NSColor.white.withAlphaComponent(0.07),
                            NSColor.white.withAlphaComponent(0.0)])?.draw(in: bottom, angle: 90)
        NSGraphicsContext.restoreGraphicsState()
        // 细描边
        NSColor.white.withAlphaComponent(0.18).setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

/// 体育各面板的筛选条：内部已换成 Liquid Glass 标签栏（实现在 GlassTabs.swift），
/// 类名保留，原先 5 处 AppKit 调用点不用动。
final class GlassChipsBar: GlassTabsHostView {}
