import Foundation
import SwiftUI

// MARK: - 正文分块：把站内 HTML 拆成原生可渲染的块，并保留行内链接

struct InlineRun: Hashable {
    var text: String
    var link: String?
    var bold: Bool = false
}

struct ContentBlock: Identifiable, Hashable {
    enum Kind: Hashable {
        case heading2      // 大节
        case heading3      // 小条目标题
        case paragraph
        case bullet
    }

    let id = UUID()
    let kind: Kind
    let runs: [InlineRun]
    let href: String?

    /// 纯文本（搜索、复制用）
    var text: String { runs.map(\.text).joined() }
}

enum HTMLBlockParser {
    private static let entityMap: [String: String] = [
        "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"",
        "&#39;": "'", "&apos;": "'", "&nbsp;": " ", "&mdash;": "—",
        "&ndash;": "–", "&hellip;": "…", "&middot;": "·", "&ldquo;": "“",
        "&rdquo;": "”", "&lsquo;": "‘", "&rsquo;": "’", "&times;": "×"
    ]

    static func decode(_ s: String) -> String {
        var out = s
        for (k, v) in entityMap { out = out.replacingOccurrences(of: k, with: v) }
        if out.contains("&#") {
            let regex = try? NSRegularExpression(pattern: "&#(\\d{2,6});")
            if let regex {
                let ns = out as NSString
                var result = ""
                var last = 0
                regex.enumerateMatches(in: out, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
                    guard let m else { return }
                    let r = m.range
                    result += ns.substring(with: NSRange(location: last, length: r.location - last))
                    if let code = Int(ns.substring(with: m.range(at: 1))), let scalar = Unicode.Scalar(code) {
                        result.append(Character(scalar))
                    }
                    last = r.location + r.length
                }
                result += ns.substring(from: last)
                out = result
            }
        }
        return out
    }

    private static func firstHref(_ s: String) -> String? {
        guard let r = s.range(of: "href=\"", options: .caseInsensitive) else { return nil }
        let rest = s[r.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        let url = String(rest[rest.startIndex..<end]).trimmingCharacters(in: .whitespaces)
        guard url.hasPrefix("http") else { return nil }
        return url
    }

    /// 解析块内的行内 HTML，保留 <a href>、加粗、换行
    static func inlineRuns(_ html: String) -> [InlineRun] {
        var runs: [InlineRun] = []
        var buffer = ""
        var link: String?
        var bold = false

        func flush() {
            guard !buffer.isEmpty else { return }
            let text = decode(buffer).replacingOccurrences(of: "  ", with: " ")
            buffer = ""
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && link == nil { return }
            runs.append(InlineRun(text: text, link: link, bold: bold))
        }

        var index = html.startIndex
        while index < html.endIndex {
            guard let lt = html[index...].firstIndex(of: "<") else {
                buffer += String(html[index...])
                break
            }
            buffer += String(html[index..<lt])
            guard let gt = html[lt...].firstIndex(of: ">") else {
                buffer += String(html[lt...])
                break
            }
            let tag = String(html[html.index(after: lt)..<gt]).trimmingCharacters(in: .whitespaces)
            let lower = tag.lowercased()

            if lower == "a" || lower.hasPrefix("a ") {
                flush()
                link = firstHref("<" + tag + ">")
            } else if lower.hasPrefix("/a") {
                flush()
                link = nil
            } else if !lower.hasPrefix("/") && (lower.hasPrefix("strong") || lower == "b" || lower.hasPrefix("b ")) {
                flush(); bold = true
            } else if lower.hasPrefix("/strong") || lower.hasPrefix("/b") {
                flush(); bold = false
            } else if lower.hasPrefix("br") {
                flush()
                runs.append(InlineRun(text: "\n", link: nil, bold: false))
            }
            // 其余标签（span / div / img / style）忽略

            index = html.index(after: gt)
        }
        flush()
        return runs
    }

    private static func trimmedRuns(_ runs: [InlineRun]) -> [InlineRun] {
        guard var last = runs.last else { return runs }
        let suffixes = ["（原文）", "(原文)", "查看原文", "原文链接", "原文"]
        for suffix in suffixes where last.text.hasSuffix(suffix) {
            let cut = String(last.text.dropLast(suffix.count))
            if !cut.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                last.text = cut
                var out = runs
                out[out.count - 1] = last
                return out
            }
            break
        }
        return runs
    }

    private static func tidy(_ runs: [InlineRun]) -> [InlineRun] {
        guard !runs.isEmpty else { return runs }
        var out = runs
        var first = out[0]
        first.text = String(first.text.drop(while: { $0 == " " }))
        out[0] = first
        var last = out[out.count - 1]
        last.text = String(last.text.reversed().drop(while: { $0 == " " }).reversed())
        out[out.count - 1] = last
        return out.filter { !$0.text.isEmpty }
    }

    // MARK: 解析结果缓存
    // 正文解析包含正则与多次字符串扫描，一篇长稿要几十毫秒；
    // 详情页每次重绘都会重算，所以按条目 id 缓存，只解析一次。

    private static let cacheLock = NSLock()
    private static var cache: [String: [ContentBlock]] = [:]
    private static var order: [String] = []
    private static let cacheLimit = 60

    static func cachedBlocks(id: String, html: String) -> [ContentBlock] {
        cacheLock.lock()
        if let hit = cache[id] {
            cacheLock.unlock()
            return hit
        }
        cacheLock.unlock()

        let parsed = blocks(from: html)

        cacheLock.lock()
        if cache[id] == nil {
            cache[id] = parsed
            order.append(id)
            while order.count > cacheLimit {
                let drop = order.removeFirst()
                cache.removeValue(forKey: drop)
            }
        }
        cacheLock.unlock()
        return parsed
    }

    static func blocks(from html: String) -> [ContentBlock] {
        let raw = html.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return [] }

        let cleaned = raw
            .replacingOccurrences(of: "<script[\\s\\S]*?</script>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "<style[\\s\\S]*?</style>", with: "", options: .regularExpression)

        let pattern = "<(h1|h2|h3|h4|p|li|blockquote)([^>]*)>(.*?)</\\1>"
        var out: [ContentBlock] = []
        if let regex = try? NSRegularExpression(pattern: pattern,
                                                options: [.caseInsensitive, .dotMatchesLineSeparators]) {
            let ns = cleaned as NSString
            regex.enumerateMatches(in: cleaned, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
                guard let m else { return }
                let tag = ns.substring(with: m.range(at: 1)).lowercased()
                let inner = ns.substring(with: m.range(at: 3))
                let runs = tidy(trimmedRuns(inlineRuns(inner)))
                guard !runs.isEmpty else { return }
                let href = firstHref(inner)
                let kind: ContentBlock.Kind
                switch tag {
                case "h1", "h2": kind = .heading2
                case "h3", "h4": kind = .heading3
                case "li": kind = .bullet
                default: kind = .paragraph
                }
                if let last = out.last, last.kind == kind, kind == .paragraph,
                   last.href == nil, href == nil,
                   last.runs.allSatisfy({ $0.link == nil }),
                   runs.allSatisfy({ $0.link == nil }) {
                    let merged = last.runs + [InlineRun(text: "\n", link: nil)] + runs
                    out[out.count - 1] = ContentBlock(kind: kind, runs: merged, href: nil)
                } else {
                    out.append(ContentBlock(kind: kind, runs: runs, href: href))
                }
            }
        }

        if out.isEmpty {
            let pieces = cleaned.components(separatedBy: "<br")
            var acc: [InlineRun] = []
            for p in pieces {
                let r = tidy(inlineRuns(p))
                guard !r.isEmpty else { continue }
                if !acc.isEmpty { acc.append(InlineRun(text: "\n", link: nil)) }
                acc += r
            }
            if !acc.isEmpty {
                out = [ContentBlock(kind: .paragraph, runs: acc, href: nil)]
            }
        }

        if out.isEmpty {
            let plain = decode(cleaned.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression))
            out = [ContentBlock(kind: .paragraph, runs: [InlineRun(text: plain)], href: nil)]
        }
        return out
    }
}

// MARK: - 行内富文本 → AttributedString（链接可点）

enum RichText {
    static func make(_ runs: [InlineRun], size: CGFloat, weight: Font.Weight, accent: Color) -> AttributedString {
        var out = AttributedString()
        for run in runs {
            var piece = AttributedString(run.text)
            piece.font = .system(size: size, weight: run.bold ? .semibold : weight)
            if let link = run.link, let url = URL(string: link) {
                piece.link = url
                piece.foregroundColor = accent
                piece.underlineStyle = .single
            }
            out += piece
        }
        return out
    }
}
