import AppKit
import QuartzCore

/// 异步加载网络图：可见才下载（列表里卡片成百上千，一次全发请求会拖死主线程），
/// 下载后按显示尺寸缩图再交给 NSImageView，滚动时不必再解大图。
final class AsyncImageView: NSImageView {
    private static let cache = NSCache<NSString, NSImage>()
    private static let queue = DispatchQueue(label: "shijing.image.decode", qos: .userInitiated, attributes: .concurrent)

    private var currentKey: NSString?
    private var pendingURL: String?
    private var started = false
    private var watching = false
    private var maxPixel: CGFloat = 480
    var onLoad: ((NSImage?) -> Void)?
    /// 设为某个尺寸时，把图按「填满」方式居中裁剪成该尺寸（列表缩略图不再留灰边）
    var fillSize: NSSize?

    func load(urlString: String?, maxPixel: CGFloat = 480) {
        self.maxPixel = maxPixel
        pendingURL = urlString
        started = false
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
        Self.queue.async {
            guard let data = try? Data(contentsOf: url) else {
                DispatchQueue.main.async { [weak self] in self?.onLoad?(nil) }
                return
            }
            let img = Self.downsample(data, maxPixel: limit)
            if let img { Self.cache.setObject(img, forKey: key) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.currentKey == key else { return }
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
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        let tracking = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(tracking)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        layer?.backgroundColor = NSColor.controlColor.cgColor
    }
    override func mouseExited(with event: NSEvent) {
        hovered = false
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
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

final class GlassChipsBar: NSView {
    private let titles: [String]
    private(set) var selected: Int = 0
    var onSelect: ((Int) -> Void)?

    private let row = NSStackView()
    private var chips: [NSButton] = []
    private var chipWidths: [NSLayoutConstraint] = []
    private let chipHeight: CGFloat = 26
    private let inset: CGFloat = 3
    private let pillRadius: CGFloat = 11

    /// 跟着选中项滑动的液态玻璃药丸（对应 iOS 26 Apple Music 底部那种选中高亮）
    private let pillLayer = CALayer()
    private let pillBody = CALayer()
    private let pillSheen = CAGradientLayer()
    /// 下一次布局要不要做滑动动画（程序内改选中时也用）
    private var animatePill = false
    private var pillReady = false
    private weak var padView: NSView?

    init(titles: [String], selected: Int = 0) {
        self.titles = titles
        self.selected = titles.isEmpty ? 0 : min(max(0, selected), titles.count - 1)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        build()
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        let s = row.fittingSize
        return NSSize(width: max(1, s.width + inset * 2), height: max(chipHeight + inset * 2, s.height))
    }

    private func build() {
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 4
        row.translatesAutoresizingMaskIntoConstraints = false

        for (i, title) in titles.enumerated() {
            let b = NSButton(title: title, target: self, action: #selector(tap(_:)))
            b.tag = i
            b.isBordered = false
            b.bezelStyle = .regularSquare
            b.focusRingType = .none
            b.wantsLayer = true
            b.layer?.cornerRadius = 11
            b.layer?.masksToBounds = true
            b.translatesAutoresizingMaskIntoConstraints = false
            b.heightAnchor.constraint(equalToConstant: chipHeight).isActive = true
            // 宽度按文字实测，别用按钮默认内边距，否则整条会超出面板宽度
            let wc = b.widthAnchor.constraint(equalToConstant: 52)
            wc.isActive = true
            chipWidths.append(wc)
            chips.append(b)
            row.addArrangedSubview(b)
        }

        // 玻璃胶囊里再留一圈内边距，点按区域不贴边
        let pad = NSView()
        pad.translatesAutoresizingMaskIntoConstraints = false
        pad.addSubview(row)
        pad.wantsLayer = true
        padView = pad
        configurePill()
        pad.layer?.insertSublayer(pillLayer, at: 0)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: pad.leadingAnchor, constant: inset),
            row.trailingAnchor.constraint(equalTo: pad.trailingAnchor, constant: -inset),
            row.topAnchor.constraint(equalTo: pad.topAnchor, constant: inset),
            row.bottomAnchor.constraint(equalTo: pad.bottomAnchor, constant: -inset),
        ])

        let host: NSView
        let radius = (chipHeight + inset * 2) / 2
        if #available(macOS 26.0, *) {
            let g = NSGlassEffectView()
            g.cornerRadius = radius
            g.style = .regular
            g.tintColor = NSColor.white.withAlphaComponent(0.06)
            g.contentView = pad
            host = g
        } else {
            let v = NSVisualEffectView()
            v.material = .menu
            v.blendingMode = .withinWindow
            v.state = .active
            v.wantsLayer = true
            v.layer?.cornerRadius = (chipHeight + inset * 2) / 2
            v.layer?.masksToBounds = true
            v.addSubview(pad)
            NSLayoutConstraint.activate([
                pad.leadingAnchor.constraint(equalTo: v.leadingAnchor),
                pad.trailingAnchor.constraint(equalTo: v.trailingAnchor),
                pad.topAnchor.constraint(equalTo: v.topAnchor),
                pad.bottomAnchor.constraint(equalTo: v.bottomAnchor),
            ])
            host = v
        }
        host.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host)

        // 高光层压在玻璃之上，让胶囊看起来有厚度、有反光
        let sheen = GlassSheenView()
        sheen.radius = radius
        sheen.translatesAutoresizingMaskIntoConstraints = false
        addSubview(sheen)

        // 外层柔和投影，玻璃条从内容里「浮」起来
        wantsLayer = true
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.28
        layer?.shadowRadius = 10
        layer?.shadowOffset = CGSize(width: 0, height: -2)

        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: leadingAnchor),
            host.trailingAnchor.constraint(equalTo: trailingAnchor),
            host.topAnchor.constraint(equalTo: topAnchor),
            host.bottomAnchor.constraint(equalTo: bottomAnchor),
            sheen.leadingAnchor.constraint(equalTo: leadingAnchor),
            sheen.trailingAnchor.constraint(equalTo: trailingAnchor),
            sheen.topAnchor.constraint(equalTo: topAnchor),
            sheen.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        applySelection()
    }

    @objc private func tap(_ sender: NSButton) {
        guard sender.tag != selected else { return }
        selected = sender.tag
        animatePill = pillReady
        applySelection()
        needsLayout = true
        layoutSubtreeIfNeeded()
        onSelect?(selected)
    }

    func select(_ index: Int) {
        guard index >= 0, index < titles.count, index != selected else { return }
        selected = index
        animatePill = pillReady
        applySelection()
        needsLayout = true
    }

    // MARK: - 液态玻璃药丸

    private func configurePill() {
        pillLayer.masksToBounds = false
        pillLayer.cornerRadius = pillRadius
        pillLayer.backgroundColor = NSColor.clear.cgColor
        // 微微的投影，让药丸像一片浮在玻璃上的薄片
        pillLayer.shadowColor = NSColor.black.cgColor
        pillLayer.shadowOpacity = 0.20
        pillLayer.shadowRadius = 4
        pillLayer.shadowOffset = CGSize(width: 0, height: -1)
        pillLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        pillLayer.bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
        pillLayer.opacity = 0

        // 玻璃本体：半透明白 + 竖向高光渐变，圆角裁切
        pillBody.cornerRadius = pillRadius
        pillBody.masksToBounds = true
        pillBody.borderWidth = 1
        pillBody.backgroundColor = NSColor.white.withAlphaComponent(0.24).cgColor
        pillBody.borderColor = NSColor.white.withAlphaComponent(0.45).cgColor
        pillBody.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        pillLayer.addSublayer(pillBody)

        pillSheen.colors = [
            NSColor.white.withAlphaComponent(0.34).cgColor,
            NSColor.white.withAlphaComponent(0.10).cgColor,
            NSColor.white.withAlphaComponent(0.0).cgColor,
        ]
        pillSheen.locations = [0, 0.55, 1]
        pillSheen.startPoint = CGPoint(x: 0.5, y: 1.0)
        pillSheen.endPoint = CGPoint(x: 0.5, y: 0.0)
        pillSheen.cornerRadius = pillRadius
        pillSheen.masksToBounds = true
        pillSheen.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        pillBody.addSublayer(pillSheen)
    }

    override func layout() {
        super.layout()
        layoutPill(animated: animatePill)
        animatePill = false
    }

    private func layoutPill(animated: Bool) {
        guard selected >= 0, selected < chips.count, let pad = padView else { return }
        let chip = chips[selected]
        // 药丸是纯图层，坐标直接取 pad 坐标系（与视图坐标一致）
        var target = chip.convert(chip.bounds, to: pad)
        guard target.width > 1, target.height > 1 else { return }
        target = target.insetBy(dx: 1, dy: 1)
        let newPos = CGPoint(x: target.midX, y: target.midY)
        let newBounds = CGRect(origin: .zero, size: target.size)
        let oldPos = pillLayer.position
        let oldBounds = pillLayer.bounds

        pillLayer.removeAllAnimations()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pillLayer.position = newPos
        pillLayer.bounds = newBounds
        pillBody.frame = newBounds
        pillSheen.frame = newBounds
        pillLayer.opacity = 1
        CATransaction.commit()

        guard animated, pillReady, oldBounds.width > 1 else {
            pillReady = true
            return
        }
        // 位置与宽度一起用弹簧跟过去：走的过程自然「拉长—回弹」
        let springPos = CASpringAnimation(keyPath: "position")
        springPos.fromValue = NSValue(point: oldPos)
        springPos.toValue = NSValue(point: newPos)
        springPos.mass = 1
        springPos.stiffness = 340
        springPos.damping = 26
        springPos.duration = springPos.settlingDuration
        pillLayer.add(springPos, forKey: "pill.position")

        let springSize = CASpringAnimation(keyPath: "bounds")
        springSize.fromValue = NSValue(rect: oldBounds)
        springSize.toValue = NSValue(rect: newBounds)
        springSize.mass = 1
        springSize.stiffness = 340
        springSize.damping = 26
        springSize.duration = springSize.settlingDuration
        pillLayer.add(springSize, forKey: "pill.bounds")
        pillReady = true
    }

    private func applySelection() {
        for (i, b) in chips.enumerated() {
            let on = i == selected
            // 选中底交给会滑动的玻璃药丸，按钮自己不再涂色块
            b.layer?.backgroundColor = NSColor.clear.cgColor
            b.layer?.borderWidth = 0
            b.layer?.borderColor = NSColor.clear.cgColor
            let f = NSFont.systemFont(ofSize: 12.5, weight: on ? .semibold : .medium)
            if i < chipWidths.count {
                let w = (titles[i] as NSString).size(withAttributes: [.font: f]).width
                chipWidths[i].constant = ceil(w) + 22
            }
            b.attributedTitle = NSAttributedString(
                string: titles[i],
                attributes: [
                    .foregroundColor: on ? NSColor.labelColor : NSColor.labelColor.withAlphaComponent(0.78),
                    .font: f,
                ]
            )
        }
        invalidateIntrinsicContentSize()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        pillBody.backgroundColor = NSColor.white.withAlphaComponent(dark ? 0.24 : 0.60).cgColor
        pillBody.borderColor = NSColor.white.withAlphaComponent(dark ? 0.45 : 0.95).cgColor
        pillLayer.shadowOpacity = dark ? 0.20 : 0.10
        applySelection()
    }
}
