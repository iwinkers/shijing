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
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 14) {
                HStack(spacing: 2) {
                    ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                        tab(index: index, title: title)
                            .glassEffect(index == selected ? .regular.tint(.white.opacity(0.55)).interactive() : .identity, in: .capsule)
                            .glassEffectID(index == selected ? "glassTabPill" : "glassTabSlot\(index)",
                                           in: pillSpace)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
                .glassEffect(.regular, in: .capsule)
                .glassEffectID("glassTabTrack", in: pillSpace)
            }
            .animation(.spring(response: 0.42, dampingFraction: 0.74), value: selected)
        } else {
            legacyBar
        }
    }

    private func tab(index: Int, title: String) -> some View {
        Button {
            select(index)
        } label: {
            Text(title)
                .font(.system(size: 12.5, weight: index == selected ? .semibold : .medium))
                .foregroundStyle(index == selected ? Color.primary : Color.primary.opacity(0.72))
                .padding(.horizontal, 11)
                .frame(height: 25)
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
        HStack(spacing: 2) {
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
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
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
        return NSSize(width: max(1, fit.width), height: max(34, fit.height))
    }
}
