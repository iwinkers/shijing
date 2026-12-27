import Foundation
import SwiftUI
import AppKit

// MARK: - 正文重排
//
// 站内正文常常是一整段 HTML，落到同一个 ContentBlock 里就是「一大坨」：
// 小标题用【】、条目写成 1. 2. 3.、链接直接糊在句子里。这里把它重新拆成
// 小标题 / 段落 / 编号条目 / 说明小字，并把裸 URL 抽出来变成可点的链接胶囊，
// 字重与外边距只用来表达层级，不额外加装饰。

enum BodyFormatter {

    struct LinkRef: Identifiable {
        let id = UUID()
        var label: String
        var url: String
    }

    struct Segment: Identifiable {
        enum Kind { case subhead, paragraph, numbered, footnote }
        let id = UUID()
        var kind: Kind
        var text: String
        /// 小标题后面括号里的补充说明（如「（经微博转载）」）
        var suffix: String = ""
        /// 编号条目里的序号
        var number: String = ""
        var links: [LinkRef] = []
    }

    private static let urlRegex = try! NSRegularExpression(
        pattern: "https?://[A-Za-z0-9\\-._~:/?#\\[\\]@!$&'()*+,;=%]+"
    )
    /// 紧贴在链接前面的「链接：」「新浪聚合：」这类短标签
    private static let labelRegex = try! NSRegularExpression(
        pattern: "([^：:，。；\\s（(]{1,12})[：:]\\s*$"
    )
    private static let numberRegex = try! NSRegularExpression(
        pattern: "^([0-9]{1,2})[.、．)）]\\s*"
    )

    static func segments(from raw: String) -> [Segment] {
        var out: [Segment] = []
        /// 最近一个还能「续写」的段落/条目下标
        var openIndex: Int?

        func closeOpen() { openIndex = nil }

        for rawLine in raw.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { closeOpen(); continue }

            let (clean, links) = stripLinks(line)
            if clean.isEmpty && links.isEmpty { continue }

            // 1) 小标题：【SuriyakMaps】（经微博转载）
            if let head = subheadParts(line) {
                closeOpen()
                var seg = Segment(kind: .subhead, text: head.title)
                seg.suffix = head.suffix
                let headLinks = stripLinks(head.suffix).1
                seg.links = headLinks
                out.append(seg)
                continue
            }

            // 1.5) 「一、国内·社会要闻」「（一）……」这类中文序号小节标题
            if isOrdinalHead(line) {
                closeOpen()
                out.append(Segment(kind: .subhead, text: tidy(clean), links: links))
                continue
            }

            // 2) 编号条目：1. 12月23日……（续行并进同一条）
            let ns = clean as NSString
            if let m = numberRegex.firstMatch(in: clean, range: NSRange(location: 0, length: ns.length)) {
                let number = ns.substring(with: m.range(at: 1))
                let body = ns.substring(from: m.range.location + m.range.length)
                    .trimmingCharacters(in: .whitespaces)
                var seg = Segment(kind: .numbered, text: body, number: number, links: links)
                seg.text = tidy(body)
                out.append(seg)
                openIndex = out.count - 1
                continue
            }

            // 3) 说明、注、备注这类免责小字，降级为脚注
            let isNote = ["说明：", "说明:", "注：", "注:", "备注：", "备注:"].contains { clean.hasPrefix($0) }
            if isNote {
                closeOpen()
                out.append(Segment(kind: .footnote, text: tidy(clean), links: links))
                continue
            }

            // 4) 普通段落：同一段里的换行接起来，空行才算分段
            let piece = tidy(clean)
            if piece.isEmpty && links.isEmpty { continue }
            if let idx = openIndex {
                if !piece.isEmpty {
                    let sep = out[idx].text.hasSuffix("。") || out[idx].text.hasSuffix("；") ? "" : " "
                    out[idx].text += sep + piece
                }
                out[idx].links += links
            } else {
                var seg = Segment(kind: .paragraph, text: piece, links: links)
                if !links.isEmpty { seg.text = tidy(seg.text) }
                out.append(seg)
                openIndex = out.count - 1
            }
        }

        // 相邻小标题之间没有正文的话（很少见），丢掉空壳
        return out.filter { !$0.text.isEmpty || $0.kind == .subhead }
    }

    // MARK: 分段结果缓存
    // 正文重排含逐行正则与多次字符串扫描，长文一次要几十毫秒；SwiftUI 每次重绘都会重算，
    // 且 Segment.id 每次新生成会让 ForEach 整棵重建。按原文缓存后只排一次、身份也稳定。
    private static let segLock = NSLock()
    private static var segCache: [String: [Segment]] = [:]
    private static var segOrder: [String] = []
    private static let segLimit = 120

    static func cachedSegments(from raw: String) -> [Segment] {
        segLock.lock()
        if let hit = segCache[raw] {
            segLock.unlock()
            return hit
        }
        segLock.unlock()

        let parsed = segments(from: raw)

        segLock.lock()
        if segCache[raw] == nil {
            segCache[raw] = parsed
            segOrder.append(raw)
            while segOrder.count > segLimit {
                let drop = segOrder.removeFirst()
                segCache.removeValue(forKey: drop)
            }
        }
        segLock.unlock()
        return parsed
    }

    /// 中文序号小节标题：一、xxx ／ （一）xxx，且明显是一行标题
    private static func isOrdinalHead(_ line: String) -> Bool {
        guard line.count <= 34 else { return false }
        let ordinals: [Character] = Array("一二三四五六七八九十")
        if let first = line.first, ordinals.contains(first), line.dropFirst().hasPrefix("、") {
            return true
        }
        if line.hasPrefix("（"), line.count > 3 {
            let after = line.dropFirst()
            if let second = after.first, ordinals.contains(second), after.dropFirst().hasPrefix("）") {
                return true
            }
        }
        return false
    }

    /// 【标题】后面跟着的括号补充
    private static func subheadParts(_ line: String) -> (title: String, suffix: String)? {
        guard line.hasPrefix("【"), let end = line.firstIndex(of: "】") else { return nil }
        let title = String(line[line.index(after: line.startIndex)..<end])
            .trimmingCharacters(in: .whitespaces)
        let suffix = String(line[line.index(after: end)...]).trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return nil }
        return (title, suffix)
    }

    /// 抽出链接，顺手把紧贴着的「链接：」标签一起摘掉
    private static func stripLinks(_ line: String) -> (String, [LinkRef]) {
        let ns = NSMutableString(string: line)
        let matches = urlRegex.matches(in: line, range: NSRange(location: 0, length: (line as NSString).length))
        guard !matches.isEmpty else { return (line, []) }

        var links: [LinkRef] = []
        for m in matches.reversed() {
            let urlRange = m.range
            let url = (line as NSString).substring(with: urlRange)
            var label = URL(string: url)?.host ?? "链接"
            var labelRange = NSRange(location: NSNotFound, length: 0)

            let prefix = ns.substring(to: min(urlRange.location, ns.length)) as NSString
            if let lm = labelRegex.firstMatch(in: prefix as String,
                                              range: NSRange(location: 0, length: prefix.length)) {
                label = prefix.substring(with: lm.range(at: 1))
                labelRange = lm.range
            }

            if labelRange.location != NSNotFound, labelRange.location != NSNotFound,
               labelRange.location < ns.length {
                ns.deleteCharacters(in: NSUnionRange(labelRange, urlRange))
            } else if urlRange.location < ns.length {
                ns.deleteCharacters(in: NSUnionRange(urlRange, urlRange))
            }
            links.append(LinkRef(label: label, url: url))
        }

        let cleaned = tidy(ns as String)
        return (cleaned, Array(links.reversed()))
    }

    /// 收拾删掉链接后留下的孤立标点和多余空格
    static func tidy(_ s: String) -> String {
        var out = s
        let dangling = ["；", ";", "，", ",", "、", "：", ":", "·", " ", "（", "(", "）", ")"]
        while let last = out.last, dangling.contains(String(last)) {
            out.removeLast()
        }
        out = out.replacingOccurrences(of: "[ \\t]{2,}", with: " ", options: .regularExpression)
        out = out.replacingOccurrences(of: "。 ；", with: "。")
        out = out.replacingOccurrences(of: "  ", with: " ")
        out = out.trimmingCharacters(in: .whitespaces)
        return out
    }
}

// MARK: - 渲染

struct BodyTextView: View {
    let text: String
    /// 正文字号（卡片里传入缩放后的字号，详情页是 17）
    var size: CGFloat = 17

    private var segments: [BodyFormatter.Segment] {
        BodyFormatter.cachedSegments(from: text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(segments) { seg in
                switch seg.kind {
                case .subhead:
                    subhead(seg)
                case .paragraph:
                    paragraph(seg, bottom: size * 0.62)
                case .numbered:
                    numbered(seg)
                case .footnote:
                    footnote(seg)
                }
                if !seg.links.isEmpty {
                    linkRow(seg.links)
                        .padding(.top, 6)
                        .padding(.bottom, size * 0.72)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func subhead(_ seg: BodyFormatter.Segment) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(Theme.accent.opacity(0.75))
                .frame(width: 3, height: size + 1)
                .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - size * 0.9 }
            Text(seg.text)
                .font(.system(size: size + 1.5, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if !seg.suffix.isEmpty {
                Text(seg.suffix)
                    .font(.system(size: size - 2.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, size * 1.05)
        .padding(.bottom, size * 0.45)
    }

    private func paragraph(_ seg: BodyFormatter.Segment, bottom: CGFloat) -> some View {
        Text(seg.text)
            .font(.system(size: size))
            .lineSpacing(size * 0.44)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .padding(.bottom, seg.links.isEmpty ? bottom : 0)
    }

    private func numbered(_ seg: BodyFormatter.Segment) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text("\(seg.number).")
                .font(.system(size: size, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.accent)
            Text(seg.text)
                .font(.system(size: size))
                .lineSpacing(size * 0.44)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(.bottom, seg.links.isEmpty ? size * 0.42 : 0)
    }

    private func footnote(_ seg: BodyFormatter.Segment) -> some View {
        Text(seg.text)
            .font(.system(size: size - 2.5))
            .lineSpacing(size * 0.4)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.tintFill)
            )
            .padding(.bottom, size * 0.5)
    }

    private func linkRow(_ links: [BodyFormatter.LinkRef]) -> some View {
        HStack(spacing: 6) {
            ForEach(links) { link in
                Button {
                    if let url = URL(string: link.url) { NSWorkspace.shared.open(url) }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: size - 6, weight: .semibold))
                        Text(link.label)
                            .font(.system(size: size - 4.5, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.accentSoft))
                }
                .buttonStyle(.plain)
                .help(link.url)
            }
            Spacer(minLength: 0)
        }
    }
}
