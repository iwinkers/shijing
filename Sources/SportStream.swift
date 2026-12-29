import SwiftUI
import AppKit

private extension News {
    /// 列表稳定身份：数据刷新/前插时不重建已渲染的卡片（按日期+标题+链接区分）
    var streamKey: String { (date ?? "") + "|" + (title ?? "") + "|" + (url ?? "") }
}

/// 体育「最新消息」的已读键：复用新闻 read.json（含 iCloud 同步），
/// 统一加 `sport-news|` 命名空间前缀，避免与新闻栏目的 stableKey 撞键。
enum SportRead {
    static let prefix = "sport-news|"

    static func key(date: String?, title: String?, url: String?) -> String {
        if let u = url?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty {
            return prefix + "url|" + u
        }
        return prefix + "\(date ?? "")|\(title ?? "")"
    }

    static func key(_ n: News) -> String {
        key(date: n.date, title: n.title, url: n.url)
    }
}

/// 体育「最新消息」顶部分类筛选：标题行胶囊与卡片流共享的持久化键
enum SportNewsFilter {
    static let storageKey = "sport.news.filterIndex"
}

/// 体育「最新消息」：直接复用新闻「今日要闻」的卡片流样式——
/// 日期胶囊 → 标题 → 摘要 → 配图 →「查看来源」，卡片同样是白底 14 圆角 + 主题色细描边。
/// 顶部保留原有的分段胶囊筛选条（用 AppKit 那条，外观与其它体育栏目一致）。
struct SportNewsPage: View {
    @EnvironmentObject private var store: NewsStore
    /// 体育数据换新后 ticking 一下，让列表按新数据重算
    @State private var tick = 0
    /// 分类胶囊已提到主界面标题行，选中下标用 @AppStorage 与标题行共享并持久化
    @AppStorage(SportNewsFilter.storageKey) private var filterIndex = 0

    static let cats = ["全部", "男足", "男篮", "女足", "女篮", "U系列", "乒乓球", "海外球员"]

    private var filter: String { Self.cats[min(filterIndex, Self.cats.count - 1)] }

    private var items: [News] {
        DataStore.shared.news.filter { n in
            if filter == "全部" { return true }
            if filter == "海外球员" { return n.cat == "海外球员" }
            return n.cat == filter
        }.sorted { ($0.date ?? "") > ($1.date ?? "") }
    }

    var body: some View {
        // 分类胶囊在主界面标题行（与「最新消息」大标题同一行），这里只保留卡片流；
        // 顶部 20pt 与足篮/U/乒乓面板的 PanelContainer 顶距一致。
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if items.isEmpty {
                    ContentUnavailableView {
                        Label("暂无最新消息", systemImage: "newspaper")
                    } description: {
                        Text("这个分类暂时没有匹配的体育消息。")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 70)
                } else {
                    ForEach(items, id: \.streamKey) { news in
                        SportNewsCard(news: news)
                            // 卡片滚入视口即记为已读，侧边栏「最新消息」角标随之下降
                            .onAppear { store.markSportRead(news) }
                    }
                }
            }
            .frame(maxWidth: 840, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 26)
            .padding(.top, 20)
            .padding(.bottom, 48)
        }
        .scrollContentBackground(.hidden)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .onReceive(NotificationCenter.default.publisher(for: .sportDataUpdated)) { _ in tick += 1 }
    }
}

/// 一张体育消息卡片：排版与新闻卡片完全一致（日期胶囊 / 20pt 粗标题 / 13.5pt 摘要 / 查看来源）
struct SportNewsCard: View {
    let news: News

    private var dateText: String {
        guard let raw = news.date, !raw.isEmpty else { return "日期待定" }
        guard let date = DateParsing.parse(raw) else { return raw }
        let fmt = raw.contains(":") ? DateParsing.fullLabel : Self.dateOnly
        return fmt.string(from: date)
    }

    private static let dateOnly: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.timeZone = TimeZone(identifier: "Asia/Shanghai")
        df.dateFormat = "yyyy年M月d日"
        return df
    }()

    private var split: (title: String, body: String) {
        SportText.splitTitle(news.title ?? "")
    }

    /// 摘要末尾的「（来源/来源）」与右上角来源重复，去掉
    private var summary: String {
        var rest = split.body.trimmingCharacters(in: .whitespacesAndNewlines)
        if rest.hasSuffix("）"), let i = rest.lastIndex(of: "（") {
            let inner = rest[rest.index(after: i)..<rest.index(before: rest.endIndex)]
            if inner.contains("/") || inner.contains("·") { rest = String(rest[..<i]) }
        }
        return rest.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var linkURL: URL? {
        guard let s = news.url, !s.isEmpty, let url = URL(string: s), url.scheme != nil else { return nil }
        return url
    }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 11) {
                header
                Text(split.title)
                    .font(.system(size: 20, weight: .bold))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)

                if !summary.isEmpty {
                    Text(summary)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                }

                footer
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let img = news.img, !img.isEmpty {
                SportThumb(urlString: img)
            }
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

            if let cat = news.cat, !cat.isEmpty {
                Text(cat)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.accentSoft))
            }

            Spacer(minLength: 0)

            if let src = news.src, !src.isEmpty {
                Text(src)
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 20) {
            if let url = linkURL {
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

/// 卡片右侧配图：按比例填满裁切，不留灰边
private struct SportThumb: View {
    let urlString: String
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.05))
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            }
        }
        .frame(width: 132, height: 92)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .task(id: urlString) {
            image = await SportThumbCache.shared.image(for: urlString)
        }
    }
}

/// 配图缓存：同一地址只下一次，滚动回来直接命中。
/// 下载带超时；解码在后台按缩略图尺寸降采样（显示 132×92，取 3 倍足够），
/// 不再把整张原图搬上主线程解码；缓存设条数与内存上限，避免无限增长。
private final class SportThumbCache {
    static let shared = SportThumbCache()
    private let cache = NSCache<NSString, NSImage>()
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 30
        return URLSession(configuration: cfg)
    }()

    init() {
        cache.countLimit = 200
        cache.totalCostLimit = 64 * 1024 * 1024
    }

    func image(for urlString: String) async -> NSImage? {
        let key = urlString as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let url = URL(string: urlString), url.scheme != nil else { return nil }
        guard let (data, _) = try? await Self.session.data(from: url) else { return nil }
        let img = await Task.detached(priority: .userInitiated) {
            Self.downsample(data, maxPixel: 400)
        }.value
        if let img {
            cache.setObject(img, forKey: key, cost: Int(img.size.width * img.size.height * 4))
        }
        return img
    }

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
