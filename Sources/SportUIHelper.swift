import AppKit

enum UI {
    static let week = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]

    static func splitDate(_ s: String?) -> (md: String, wk: String) {
        guard let s = s, let d = DateFormatter.short.date(from: s) else { return ("", "") }
        let comp = Calendar.current.dateComponents([.month, .day, .weekday], from: d)
        let md = "\(comp.month ?? 0)/\(comp.day ?? 0)"
        let wk = week[(comp.weekday ?? 1) - 1]
        return (md, wk)
    }

    static func dateLabel(_ s: String?) -> String {
        let (md, wk) = splitDate(s)
        return "\(md)（\(wk)）"
    }

    static func label(text: String?, font: NSFont = .systemFont(ofSize: 13), color: NSColor = .labelColor, alignment: NSTextAlignment = .left, lines: Int = 0) -> NSTextField {
        let t = NSTextField(labelWithString: text ?? "")
        t.font = font
        t.textColor = color
        t.alignment = alignment
        t.isBezeled = false
        t.drawsBackground = false
        t.isEditable = false
        t.lineBreakMode = .byWordWrapping
        if lines > 0 {
            t.maximumNumberOfLines = lines
            t.cell?.truncatesLastVisibleLine = lines > 1
        }
        t.preferredMaxLayoutWidth = 600
        return t
    }

    /// 小徽章（分类/状态）
    static func badge(text: String?, color: NSColor = .controlAccentColor, bg: NSColor = NSColor.controlAccentColor.withAlphaComponent(0.12)) -> NSView {
        let lbl = NSTextField(labelWithString: text ?? "")
        lbl.font = .systemFont(ofSize: 11, weight: .semibold)
        lbl.textColor = color
        lbl.isBezeled = false
        lbl.drawsBackground = false
        lbl.isEditable = false
        let box = NSView()
        box.wantsLayer = true
        box.layer?.cornerRadius = 7
        box.layer?.backgroundColor = bg.cgColor
        lbl.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(lbl)
        NSLayoutConstraint.activate([
            lbl.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 7),
            lbl.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -7),
            lbl.topAnchor.constraint(equalTo: box.topAnchor, constant: 3),
            lbl.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -3),
        ])
        return box
    }
}

extension NSStackView {
    func removeAllArrangedSubviews() {
        arrangedSubviews.forEach { removeArrangedSubview($0); $0.removeFromSuperview() }
    }
}
