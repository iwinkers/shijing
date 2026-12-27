import Foundation

/// 体育内容按新闻模板拆分：短标题 + 摘要
enum SportText {
    // 拆分结果缓存：体育消息卡片（SwiftUI）每次重绘都会调 splitTitle，
    // 字符串扫描不便宜，按原文缓存只拆一次。
    private static let splitLock = NSLock()
    private static var splitCache: [String: (title: String, body: String)] = [:]
    private static var splitOrder: [String] = []
    private static let splitLimit = 400

    static func splitTitle(_ raw: String) -> (title: String, body: String) {
        splitLock.lock()
        if let hit = splitCache[raw] {
            splitLock.unlock()
            return hit
        }
        splitLock.unlock()

        let result = splitTitleUncached(raw)

        splitLock.lock()
        if splitCache[raw] == nil {
            splitCache[raw] = result
            splitOrder.append(raw)
            while splitOrder.count > splitLimit {
                let drop = splitOrder.removeFirst()
                splitCache.removeValue(forKey: drop)
            }
        }
        splitLock.unlock()
        return result
    }

    /// 把一整段文字拆成「标题」「摘要」两段，标题尽量落在第一个冒号或第一个句号之前
    private static func splitTitleUncached(_ raw: String) -> (title: String, body: String) {
        let s = raw.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return ("", "") }

        if let r = s.range(of: "：") {
            let head = String(s[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
            if head.count >= 6 && head.count <= 44 {
                let rest = String(s[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                // 「NBA常规赛：…」「WNBL常规赛：…」这类短前缀只是栏目名，标题改取冒号后的第一分句
                if head.count <= 10, !rest.isEmpty {
                    if let end = rest.firstIndex(where: { "，。；".contains($0) }) {
                        let clause = String(rest[..<end]).trimmingCharacters(in: .whitespaces)
                        if clause.count >= 6 {
                            let body = String(rest[rest.index(after: end)...]).trimmingCharacters(in: .whitespaces)
                            return (clause, body)
                        }
                    } else if rest.count <= 46 {
                        return (rest, "")
                    }
                }
                return (head, rest)
            }
        }

        if let r = s.range(of: "。") {
            let head = String(s[..<r.lowerBound])
            if head.count >= 6 && head.count <= 46 {
                let rest = String(s[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                return (head, rest)
            }
        }

        if s.count <= 46 { return (s, "") }

        let cut = s.index(s.startIndex, offsetBy: 40)
        let head = String(s[s.startIndex..<cut])
        if let sep = head.lastIndex(where: { "，；、,;".contains($0) }) {
            let t = String(s[s.startIndex..<sep]).trimmingCharacters(in: .whitespaces)
            if t.count >= 12 {
                let rest = String(s[s.index(after: sep)...]).trimmingCharacters(in: .whitespaces)
                return (t, rest)
            }
        }
        let rest = String(s[cut...]).trimmingCharacters(in: .whitespaces)
        return (head + "…", rest)
    }

    /// 摘要截断
    static func clip(_ s: String, _ limit: Int) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count <= limit { return t }
        return String(t.prefix(limit)) + "…"
    }

    /// 由若干片段拼摘要，自动去空
    static func join(_ parts: String?..., separator: String = " · ") -> String {
        parts.compactMap { $0 }.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: separator)
    }
}
