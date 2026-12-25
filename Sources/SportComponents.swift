import AppKit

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

    func load(urlString: String?, maxPixel: CGFloat = 480) {
        self.maxPixel = maxPixel
        pendingURL = urlString
        started = false
        guard let urlString, !urlString.isEmpty, let url = URL(string: urlString) else { return }
        let key = urlString as NSString
        currentKey = key
        if let cached = Self.cache.object(forKey: key) {
            image = cached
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
                self.image = img
                self.onLoad?(img)
            }
        }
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
        applySelection()
        onSelect?(selected)
    }

    func select(_ index: Int) {
        guard index >= 0, index < titles.count else { return }
        selected = index
        applySelection()
    }

    private func applySelection() {
        for (i, b) in chips.enumerated() {
            let on = i == selected
            b.layer?.backgroundColor = on
                ? NSColor.white.withAlphaComponent(0.26).cgColor
                : NSColor.clear.cgColor
            b.layer?.borderWidth = on ? 1 : 0
            b.layer?.borderColor = NSColor.white.withAlphaComponent(0.28).cgColor
            let f = NSFont.systemFont(ofSize: 12.5, weight: on ? .semibold : .medium)
            if i < chipWidths.count {
                let w = (titles[i] as NSString).size(withAttributes: [.font: f]).width
                chipWidths[i].constant = ceil(w) + 22
            }
            b.attributedTitle = NSAttributedString(
                string: titles[i],
                attributes: [
                    .foregroundColor: on ? NSColor.labelColor : NSColor.labelColor.withAlphaComponent(0.82),
                    .font: f,
                ]
            )
        }
        invalidateIntrinsicContentSize()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applySelection()
    }
}
