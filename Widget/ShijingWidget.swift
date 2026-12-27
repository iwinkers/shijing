import WidgetKit
import SwiftUI
import AppKit

// MARK: - 市井 · 最近赛程桌面小组件
// 足球 / 篮球 / 乒乓球各显示未来最近一场的日期；数据来自主 App 写的快照，
// 时间线按各场开球时刻与每日零点推进，App 不开也能自己翻到下一场。

struct SportScheduleEntry: TimelineEntry {
    let date: Date
    let rows: [SportWidgetRow]
}

struct SportScheduleProvider: TimelineProvider {
    func placeholder(in context: Context) -> SportScheduleEntry {
        // 画廊预览用示例，避免空板
        let cal = SportWidgetTime.calendar
        let now = Date()
        func day(_ offset: Int) -> Date { cal.date(byAdding: .day, value: offset, to: now) ?? now }
        let rows = [
            SportWidgetRow(emoji: "⚽️", headline: "中国男足 🇨🇳 vs 韩国男足 🇰🇷", compact: "男足 🇨🇳 vs 韩国 🇰🇷",
                           sub: "世预赛", date: day(2), endDate: nil, timeText: "19:30", live: false),
            SportWidgetRow(emoji: "🏀", headline: "中国男篮 🇨🇳 vs 日本男篮 🇯🇵", compact: "男篮 🇨🇳 vs 日本 🇯🇵",
                           sub: "亚预赛", date: day(5), endDate: nil, timeText: "19:30", live: false),
            SportWidgetRow(emoji: "🏓", headline: "WTT 冠军赛", compact: "WTT 冠军赛",
                           sub: nil, date: day(9), endDate: day(14), timeText: nil, live: false),
        ]
        return SportScheduleEntry(date: now, rows: rows)
    }

    func getSnapshot(in context: Context, completion: @escaping (SportScheduleEntry) -> Void) {
        let now = Date()
        completion(SportScheduleEntry(date: now, rows: sportWidgetRows(snapshot: loadSportWidgetSnapshot(), at: now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SportScheduleEntry>) -> Void) {
        let snap = loadSportWidgetSnapshot()
        let now = Date()
        let cal = SportWidgetTime.calendar

        // 时间线节点：现在 + 各场开球 / 开球后 3 小时（进行中窗口结束）+ 乒乓球起止日 + 未来 14 天零点
        var points: Set<Date> = [now]
        let horizon = cal.date(byAdding: .day, value: 60, to: now) ?? now
        if let snap {
            for item in snap.foot + snap.basket {
                guard let start = SportWidgetTime.start(of: item) else { continue }
                for p in [start, start.addingTimeInterval(3 * 3600)] where p > now && p < horizon {
                    points.insert(p)
                }
            }
            for e in snap.pp {
                if let s = SportWidgetTime.day(e.start), s > now, s < horizon { points.insert(s) }
                if let en = SportWidgetTime.day(e.end),
                   let next = cal.date(byAdding: .day, value: 1, to: en), next > now, next < horizon {
                    points.insert(next)
                }
            }
        }
        for i in 1...14 {
            if let d = cal.date(byAdding: .day, value: i, to: cal.startOfDay(for: now)) {
                points.insert(d)
            }
        }
        let sorted = points.sorted().prefix(60)
        let entries = sorted.map { SportScheduleEntry(date: $0, rows: sportWidgetRows(snapshot: snap, at: $0)) }
        // 每 3 小时重读一次快照文件，主 App 更新数据后也会主动 reload
        completion(Timeline(entries: Array(entries), policy: .after(now.addingTimeInterval(3 * 3600))))
    }
}

// MARK: - 主题色（与主 App 一致：浅色枣红 / 深色亮珊瑚红）

private let widgetAccent = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        ? NSColor(srgbRed: 0.98, green: 0.55, blue: 0.57, alpha: 1)
        : NSColor(srgbRed: 0.60, green: 0.14, blue: 0.17, alpha: 1)
})

// MARK: - 文案

private func dateLabel(_ row: SportWidgetRow) -> String {
    guard let d = row.date else { return "待定" }
    if row.live { return "进行中" }
    return SportWidgetTime.label.string(from: d)
}

private func badgeLabel(_ row: SportWidgetRow, now: Date) -> String? {
    guard let d = row.date, !row.live else { return nil }
    let n = SportWidgetTime.daysFromToday(d, now: now)
    switch n {
    case ..<0: return nil
    case 0: return "今天"
    case 1: return "明天"
    case 2: return "后天"
    default: return "\(n)天后"
    }
}

// MARK: - 视图

struct SportScheduleWidgetView: View {
    let entry: SportScheduleEntry
    /// 预览/离屏渲染时显式传尺寸；真实小组件走环境变量
    var familyOverride: WidgetFamily?
    @Environment(\.widgetFamily) private var envFamily
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var family: WidgetFamily { familyOverride ?? envFamily }

    var body: some View {
        VStack(alignment: .leading, spacing: family == .systemSmall ? 8 : 10) {
            header
            ForEach(Array(entry.rows.enumerated()), id: \.offset) { _, row in
                family == .systemSmall ? AnyView(smallRow(row)) : AnyView(mediumRow(row))
            }
            if family != .systemSmall { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: family == .systemSmall ? .leading : .topLeading)
        .containerBackground(for: .widget) {
            // 默认外观下系统按不透明渲染，用实底保证可读；
            // 桌面选「透明/着色」外观时系统走 accented 模式，自动移除本背景换成原生 Liquid Glass。
            Color(.windowBackgroundColor)
        }
    }

    /// 右上角年份：取各行最近一场日期的年份；跨年时显示区间
    private var yearLabel: String? {
        let cal = SportWidgetTime.calendar
        let years = Set(entry.rows.compactMap { row in row.date.map { cal.component(.year, from: $0) } })
        guard let lo = years.min(), let hi = years.max() else { return nil }
        return lo == hi ? "\(lo)" : "\(lo)–\(hi)"
    }

    private var header: some View {
        HStack(spacing: 5) {
            Text("市井")
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(widgetAccent)
                .widgetAccentable()
            Text("最近赛程")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            if let year = yearLabel {
                Text(year)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// 小卡：两行——上行 emoji + 紧凑对阵（男篮 🇨🇳 vs 卡塔尔 🇶🇦），下行日期
    private func smallRow(_ row: SportWidgetRow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Text(row.emoji).font(.system(size: 12))
                Text(row.compact)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            HStack(spacing: 4) {
                Text(dateLabel(row))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(row.live ? AnyShapeStyle(widgetAccent)
                                     : row.date == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                    .lineLimit(1)
                if row.live {
                    Text("进行中")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(widgetAccent)
                        .widgetAccentable()
                } else if let badge = badgeLabel(row, now: entry.date) {
                    Text(badge)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(widgetAccent)
                        .widgetAccentable()
                }
            }
            .padding(.leading, 17)
        }
    }

    /// 中卡：emoji + 完整对阵（中国男篮 🇨🇳 vs 卡塔尔男篮 🇶🇦）+ 日期与倒计时
    private func mediumRow(_ row: SportWidgetRow) -> some View {
        HStack(spacing: 8) {
            Text(row.emoji).font(.system(size: 15))
            VStack(alignment: .leading, spacing: 1) {
                Text(row.headline)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let sub = row.sub, !sub.isEmpty, row.date != nil {
                    Text(sub)
                        .font(.system(size: 9.5))
                        .foregroundStyle(renderingMode == .accented ? Color.primary.opacity(0.8) : Color.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 1) {
                HStack(spacing: 3) {
                    Text(dateLabel(row))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(row.live ? AnyShapeStyle(widgetAccent)
                                         : row.date == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                    if let t = row.timeText, !t.isEmpty, !row.live {
                        Text(t)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                if row.live {
                    Text("正在进行")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(widgetAccent)
                        .widgetAccentable()
                } else if let badge = badgeLabel(row, now: entry.date) {
                    Text(badge)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(widgetAccent)
                        .widgetAccentable()
                }
            }
            .lineLimit(1)
        }
    }
}

// MARK: - 配置

struct SportScheduleWidget: Widget {
    let kind = "ShijingSportSchedule"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SportScheduleProvider()) { entry in
            SportScheduleWidgetView(entry: entry)
        }
        .configurationDisplayName("最近赛程")
        .description("足球、篮球、乒乓球未来最近一场的赛事日期")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

#if !PREVIEW
@main
struct ShijingWidgetBundle: WidgetBundle {
    var body: some Widget {
        SportScheduleWidget()
    }
}
#endif