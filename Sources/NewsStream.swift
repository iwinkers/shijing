import SwiftUI
import AppKit

/// 两栏版新闻流：右侧直接把条目铺成卡片（照着网页版的样子），
/// 不再有中间那一列浮起来的列表抽屉，也不再需要「未选择内容」占位。
struct NewsStreamView: View {
    let items: [NewsItem]
    let title: String
    /// 是否处于搜索结果态：搜索只是检索旧内容，卡片曝光不自动标已读
    let showCategory: Bool

    @EnvironmentObject private var store: NewsStore
    @State private var expanded: Set<String> = []

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if items.isEmpty {
                    ContentUnavailableView {
                        Label("暂无内容", systemImage: "newspaper")
                    } description: {
                        Text("这个栏目暂时没有匹配的条目。")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 70)
                } else {
                    ForEach(items) { item in
                        StreamCard(
                            item: item,
                            expanded: expanded.contains(item.id),
                            showCategory: showCategory
                        ) {
                            if expanded.contains(item.id) {
                                expanded.remove(item.id)
                            } else {
                                expanded.insert(item.id)
                            }
                        }
                        // 正常浏览时卡片滚入视口即记已读（卡片流没有旧版的「选中」动作，
                        // 只靠 selectedItemID 会漏掉大量条目，导致角标残留）；搜索结果不自动标。
                        .onAppear {
                            if !showCategory { store.markRead(item.stableKey) }
                        }
                    }
                }
            }
            .frame(maxWidth: 840, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 26)
            .padding(.top, 14)
            .padding(.bottom, 48)
        }
        .scrollContentBackground(.hidden)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
    }
}

/// 一张新闻卡片：日历日期 → 标题 → 摘要 → 正文开头 →「展开全文 / 查看来源」
struct StreamCard: View {
    let item: NewsItem
    let expanded: Bool
    let showCategory: Bool
    let onToggle: () -> Void

    /// 收起状态最多展示的正文体量（按字数，长文卡片不至于铺满一整屏）
    private static let collapsedCharBudget = 240

    private var blocks: [ContentBlock] {
        HTMLBlockParser.cachedBlocks(id: item.id, html: item.content)
    }

    private var totalChars: Int { blocks.reduce(0) { $0 + $1.text.count } }

    private var shownBlocks: [ContentBlock] {
        guard !expanded else { return blocks }
        var budget = Self.collapsedCharBudget
        var out: [ContentBlock] = []
        for block in blocks {
            if budget <= 0 { break }
            let length = block.text.count
            if length <= budget {
                out.append(block)
                budget -= length
            } else {
                out.append(clipped(block, limit: budget))
                budget = 0
            }
        }
        return out
    }

    private var hasMore: Bool { totalChars > Self.collapsedCharBudget }

    /// 把一段过长的正文按字数裁到 limit，末尾接省略号
    /// 尽量断在句号/分号处，避免出现「《20…」这种半截括注
    private func clipped(_ block: ContentBlock, limit: Int) -> ContentBlock {
        let kept = String(block.text.prefix(max(limit, 16)))
        var cut = kept
        if let idx = cut.lastIndex(where: { "。；！？".contains($0) }),
           cut.distance(from: cut.startIndex, to: idx) >= cut.count / 2 {
            cut = String(cut[cut.startIndex...idx])
        } else {
            // 截断处若正卡在未闭合的括号/引号里（如「《20…」），退回到开括号之前
            let openers: [Character] = ["《", "（", "“", "「", "『", "("]
            if let open = cut.lastIndex(where: { openers.contains($0) }),
               cut.distance(from: cut.index(after: open), to: cut.endIndex) <= 24 {
                cut = String(cut[cut.startIndex..<open])
            }
            let trailing: Set<Character> = ["《", "（", "“", "「", "『", ",", "，", "、", "：", ":", "；", " ", "．", "."]
            while let last = cut.last, trailing.contains(last) { cut.removeLast() }
        }
        return ContentBlock(kind: .paragraph,
                            runs: [InlineRun(text: cut + "…")],
                            href: nil)
    }

    private var dateText: String {
        guard let d = item.date else { return item.publishDate.isEmpty ? "日期待定" : item.publishDate }
        return DateParsing.fullLabel.string(from: d)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            header
            Text(item.title)
                .font(.system(size: 20, weight: .bold))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            if !item.summary.isEmpty {
                Text(item.summary)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !shownBlocks.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(shownBlocks.enumerated()), id: \.offset) { _, block in
                        BlockView(block: block, scale: 0.88, showsDividers: expanded)
                    }
                }
                .padding(.top, 2)
            }

            footer
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(GlassCard())
    }

    private var header: some View {
        HStack(spacing: 8) {
            Label(dateText, systemImage: "calendar")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.primary.opacity(0.055)))
            if showCategory {
                Text(item.categoryTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.accentSoft))
            }
            Spacer(minLength: 0)
            if !item.sourceName.isEmpty {
                Text(item.sourceName)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 20) {
            if hasMore {
                Button(action: onToggle) {
                    Label(expanded ? "收起" : "展开全文",
                          systemImage: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .modifier(GlassChip())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.accent)
            }
            if let url = item.linkURL {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label("查看来源", systemImage: "arrow.up.right")
                        .font(.system(size: 13, weight: .semibold))
                        .modifier(GlassChip())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.accent)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 4)
    }
}
