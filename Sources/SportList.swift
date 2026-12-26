import AppKit

/// 体育列表统一排版：与新闻栏目的列表保持一致——
/// 日期分组标题 + 「标题 / 摘要 / 元信息」三行纯文本行，行间细分隔线，不再用圆角卡片。
enum SportStyle {
    static let title = NSFont.systemFont(ofSize: 15, weight: .semibold)
    static let summary = NSFont.systemFont(ofSize: 13)
    static let meta = NSFont.systemFont(ofSize: 12)
    static let section = NSFont.systemFont(ofSize: 12, weight: .semibold)
    static let inset: CGFloat = 2
    /// 最新消息每行的固定宽度：宽窗口下不再一路铺到栏尾，窄窗口自动收窄
    static let newsWidth: CGFloat = 640
    static let rowSpacing: CGFloat = 4
}

enum SportList {
    /// 分组标题：沿用新闻栏目的「12月24日 星期四」格式
    static func dayTitle(_ date: String?) -> String {
        guard let s = date, let d = DateFormatter.short.date(from: s) else { return "日期待定" }
        return DateParsing.dayHeader.string(from: d)
    }

    static func sectionHeader(_ text: String) -> NSView {
        let holder = NSView()
        let label = UI.label(text: text, font: SportStyle.section, color: .secondaryLabelColor)
        label.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: SportStyle.inset),
            label.trailingAnchor.constraint(lessThanOrEqualTo: holder.trailingAnchor, constant: -SportStyle.inset),
            label.topAnchor.constraint(equalTo: holder.topAnchor, constant: 14),
            label.bottomAnchor.constraint(equalTo: holder.bottomAnchor, constant: -2),
        ])
        return holder
    }

    static func separator() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.separatorColor.cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        v.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return v
    }
}

/// 一行内容：标题（15 半粗，最多两行）/ 摘要（13 次要色，最多两行）/ 元信息（12 三级色，一行）
class SportRowView: NSView {
    var onClick: (() -> Void)?

    /// 右侧配图尺寸（有图时文字列自动让出这块宽度）
    private var thumbWidth: CGFloat = 0

    init(title: String, summary: String?, meta: String?, titleLines: Int = 2, bodyLines: Int = 2,
         imageURL: String? = nil, imageSize: NSSize = NSSize(width: 104, height: 70)) {
        super.init(frame: .zero)
        wantsLayer = true

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = SportStyle.rowSpacing
        stack.translatesAutoresizingMaskIntoConstraints = false

        let root = NSStackView()
        root.orientation = .horizontal
        root.alignment = .top
        root.spacing = 12
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)
        root.addArrangedSubview(stack)
        stack.setContentHuggingPriority(.defaultLow, for: .horizontal)
        stack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        if let imageURL, let url = URL(string: imageURL), !imageURL.isEmpty, url.scheme != nil {
            let box = NSView()
            box.wantsLayer = true
            box.layer?.cornerRadius = 8
            box.layer?.masksToBounds = true
            box.layer?.backgroundColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.2).cgColor
            box.translatesAutoresizingMaskIntoConstraints = false
            let iv = AsyncImageView()
            iv.translatesAutoresizingMaskIntoConstraints = false
            iv.imageScaling = .scaleAxesIndependently
            iv.fillSize = imageSize
            iv.load(urlString: imageURL, maxPixel: max(imageSize.width, imageSize.height) * 3)
            box.addSubview(iv)
            NSLayoutConstraint.activate([
                iv.leadingAnchor.constraint(equalTo: box.leadingAnchor),
                iv.trailingAnchor.constraint(equalTo: box.trailingAnchor),
                iv.topAnchor.constraint(equalTo: box.topAnchor),
                iv.bottomAnchor.constraint(equalTo: box.bottomAnchor),
                box.widthAnchor.constraint(equalToConstant: imageSize.width),
                box.heightAnchor.constraint(equalToConstant: imageSize.height),
            ])
            root.addArrangedSubview(box)
            box.setContentHuggingPriority(.required, for: .horizontal)
            thumbWidth = imageSize.width + root.spacing
        }

        let titleLabel = UI.label(text: title, font: SportStyle.title, lines: titleLines)
        stack.addArrangedSubview(titleLabel)
        titleLabel.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        if let summary, !summary.isEmpty {
            let l = UI.label(text: summary, font: SportStyle.summary, color: .secondaryLabelColor, lines: bodyLines)
            stack.addArrangedSubview(l)
            l.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        if let meta, !meta.isEmpty {
            let l = UI.label(text: meta, font: SportStyle.meta, color: .tertiaryLabelColor, lines: 2)
            stack.addArrangedSubview(l)
            l.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SportStyle.inset),
            root.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -SportStyle.inset),
            root.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            root.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
        ])

        titleLabelRef = titleLabel
        labels = stack.arrangedSubviews.compactMap { $0 as? NSTextField }
        for l in labels {
            l.lineBreakMode = .byTruncatingTail
            l.cell?.lineBreakMode = .byTruncatingTail
            l.usesSingleLineMode = false
        }

        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    private var labels: [NSTextField] = []
    private weak var titleLabelRef: NSTextField?

    /// 让标签按真实宽度换行/截断，避免沿用默认宽度导致行高估多、摘要铺成好几行
    override func layout() {
        super.layout()
        let w = max(160, bounds.width - SportStyle.inset * 2 - thumbWidth)
        var changed = false
        for l in labels where abs(l.preferredMaxLayoutWidth - w) > 1 {
            l.preferredMaxLayoutWidth = w
            changed = true
        }
        if changed { super.layout() }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateLayer() {
        layer?.backgroundColor = hovered ? NSColor.labelColor.withAlphaComponent(0.06).cgColor : NSColor.clear.cgColor
    }

    private var hovered = false {
        didSet { needsDisplay = true; updateLayer() }
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func mouseDown(with event: NSEvent) { onClick?() }

    /// 整行可点，子控件不拦截
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard super.hitTest(point) != nil else { return nil }
        return self
    }
}
