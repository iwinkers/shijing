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
