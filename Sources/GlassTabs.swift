import SwiftUI

/// Liquid Glass 标签栏：整条是玻璃胶囊，选中项是另一颗玻璃药丸，
/// 切换时靠 glassEffectID + GlassEffectContainer 让玻璃在新旧两格之间形变流动。
struct GlassTabsBar: View {
    let titles: [String]
    var onSelect: ((Int) -> Void)?

    @State private var selected: Int
    @Namespace private var pillSpace
    @Environment(\.colorScheme) private var scheme

    init(titles: [String], selected: Int = 0, onSelect: ((Int) -> Void)? = nil) {
        self.titles = titles
        self.onSelect = onSelect
        _selected = State(initialValue: titles.isEmpty ? 0 : min(max(0, selected), titles.count - 1))
    }

    var body: some View {
        // 轨道不再由 SwiftUI 自己铺液态玻璃：那层玻璃是奶白的，压在卡片上会把下面的
        // 底色和文字全部糊成一片。毛玻璃改由 AppKit 的 NSVisualEffectView（withinWindow）
        // 垫在背后，才能真的把下方卡片的颜色透上来；这里只放选中胶囊和细描边。
        track
    }

    private var track: some View {
        HStack(spacing: 3) {
            ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                tab(index: index, title: title)
                    .background {
                        if index == selected {
                            Capsule()
                                .fill(Color(nsColor: .textBackgroundColor).opacity(scheme == .dark ? 0.42 : 0.86))
                                .matchedGeometryEffect(id: "tabPill", in: pillSpace)
                                .shadow(color: .black.opacity(0.10), radius: 2, y: -1)
                        }
                    }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Color.white.opacity(scheme == .dark ? 0.04 : 0.10), in: Capsule())
        .overlay(
            Capsule().strokeBorder(
                LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.22 : 0.85),
                                        .white.opacity(scheme == .dark ? 0.06 : 0.25)],
                               startPoint: .top, endPoint: .bottom),
                lineWidth: 0.7)
        )
        .shadow(color: .black.opacity(scheme == .dark ? 0.30 : 0.10), radius: 8, y: 2)
        .animation(.spring(response: 0.42, dampingFraction: 0.74), value: selected)
    }

    private func tab(index: Int, title: String) -> some View {
        Button {
            select(index)
        } label: {
            Text(title)
                .font(.system(size: 14, weight: index == selected ? .semibold : .medium))
                .foregroundStyle(index == selected ? Color.primary : Color.primary.opacity(0.72))
                .padding(.horizontal, 14)
                .frame(height: 31)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .focusable(false)
    }

    private func select(_ index: Int) {
        guard index != selected else { return }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.74)) {
            selected = index
        }
        onSelect?(index)
    }

    // MARK: - macOS 25 及更早：毛玻璃轨道 + 白色药丸

    private var legacyBar: some View {
        HStack(spacing: 3) {
            ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                tab(index: index, title: title)
                    .background {
                        if index == selected {
                            Capsule()
                                .fill(Color(nsColor: .textBackgroundColor).opacity(scheme == .dark ? 0.35 : 0.95))
                                .matchedGeometryEffect(id: "tabPill", in: pillSpace)
                                .shadow(color: .black.opacity(0.10), radius: 2, y: -1)
                        }
                    }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.quaternary, lineWidth: 0.8))
        .animation(.spring(response: 0.42, dampingFraction: 0.74), value: selected)
    }
}

/// 把 Liquid Glass 标签栏塞进 AppKit 布局（各体育子面板还是 NSStackView 搭的）
class GlassTabsHostView: NSView {
    private let titles: [String]
    private let hosting: NSHostingView<GlassTabsBar>

    var onSelect: ((Int) -> Void)?

    init(titles: [String], selected: Int = 0) {
        self.titles = titles
        var picked = selected
        // 先占位建 hosting，再把点击回调接到自己身上，避免 init 里循环引用
        hosting = NSHostingView(rootView: GlassTabsBar(titles: titles, selected: selected))
        super.init(frame: .zero)
        hosting.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: trailingAnchor),
            hosting.topAnchor.constraint(equalTo: topAnchor),
            hosting.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        if hosting.rootView.titles.isEmpty { picked = 0 }
        rebuild(selected: picked)
        invalidateIntrinsicContentSize()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func rebuild(selected: Int) {
        hosting.rootView = GlassTabsBar(titles: titles, selected: selected) { [weak self] index in
            self?.onSelect?(index)
        }
    }

    override var intrinsicContentSize: NSSize {
        let fit = hosting.fittingSize
        return NSSize(width: max(1, fit.width), height: max(44, fit.height))
    }
}
