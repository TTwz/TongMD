import Foundation

/// 解析正文里的 `#标签`。跳过围栏代码、行内代码、Markdown 标题和 URL 锚点。
enum TagParser {
    static func tags(in text: String) -> [String] {
        var stripped = text
        stripped = stripped.replacingOccurrences(
            of: "```[\\s\\S]*?```", with: " ", options: .regularExpression
        )
        stripped = stripped.replacingOccurrences(
            of: "`[^`\\n]+`", with: " ", options: .regularExpression
        )

        guard let regex = try? NSRegularExpression(
            pattern: #"(?<![\p{L}\p{N}_&/])#([\p{L}\p{N}_-]{1,30})"#
        ) else { return [] }

        let ns = stripped as NSString
        var seen = Set<String>()
        var result: [String] = []
        for match in regex.matches(in: stripped, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: match.range(at: 1))
            // 设计稿里常见的十六进制颜色（#FF7100、#fff、#11223344）不是标签
            if isHexColor(tag) { continue }
            if seen.insert(tag.lowercased()).inserted {
                result.append(tag)
            }
        }
        return result
    }

    /// 6/8 位纯十六进制，或带字母的 3/4 位十六进制，按颜色码处理；
    /// 纯数字的 3/4 位（比如 #2026）仍当普通标签，避免误伤年份标签。
    static func isHexColor(_ token: String) -> Bool {
        let lower = token.lowercased()
        guard !lower.isEmpty, lower.allSatisfy({ $0.isHexDigit }) else { return false }
        switch lower.count {
        case 6, 8:
            return true
        case 3, 4:
            return lower.contains(where: { $0 >= "a" && $0 <= "f" })
        default:
            return false
        }
    }
}
