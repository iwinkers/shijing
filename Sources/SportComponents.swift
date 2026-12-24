import AppKit

/// 异步加载网络图，带内存缓存
final class AsyncImageView: NSImageView {
    private static let cache = NSCache<NSString, NSImage>()
    private var currentKey: NSString?
    var onLoad: ((NSImage?) -> Void)?

    func load(urlString: String?, placeholder: NSImage? = nil) {
        self.image = placeholder
        guard let urlString = urlString, let url = URL(string: urlString) else { return }
        let key = urlString as NSString
        currentKey = key
        if let cached = Self.cache.object(forKey: key) {
            self.image = cached
            onLoad?(cached)
            return
        }
        let task = URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, let img = NSImage(data: data) else {
                DispatchQueue.main.async { self?.onLoad?(nil) }
                return
            }
            Self.cache.setObject(img, forKey: key)
            DispatchQueue.main.async {
                guard self?.currentKey == key else { return }
                self?.image = img
                self?.onLoad?(img)
            }
        }
        task.resume()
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
