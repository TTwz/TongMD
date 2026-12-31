import Foundation

struct SearchResult: Identifiable, Sendable {
    let note: Note
    let score: Int
    let matches: Int
    let snippet: String

    var id: URL { note.url }
}

/// 搜索里命中的文件夹结果（按名字/路径匹配，不进全文索引）
struct FolderSearchResult: Identifiable, Sendable, Equatable {
    let url: URL
    let name: String
    let relativePath: String
    /// 文件夹里（含子目录）的笔记数量
    let noteCount: Int
    let score: Int

    var id: URL { url }
}

/// 内存全文检索。
///
/// 为什么不用 FTS5：中文分词才是一等公民。`unicode61` 不分中文词，`trigram` 又要求
/// 至少 3 个字，"同步"这种两字词直接搜不到。笔记库通常就几 MB，直接对内存里的文本做
/// 大小写不敏感的匹配，语义精确（任意长度、任意语言），几十毫秒内出结果。
enum SearchEngine {

    static func terms(from query: String) -> [String] {
        query
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    /// 多关键词是 AND 关系；标题命中加权，命中次数多的排前面。
    static func search(query: String, in documents: [(note: Note, text: String)]) -> [SearchResult] {
        let keywords = terms(from: query)
        guard !keywords.isEmpty else { return [] }

        var results: [SearchResult] = []

        for document in documents {
            var total = 0
            var firstMatchOffset = -1
            var allFound = true

            for keyword in keywords {
                let count = occurrences(of: keyword, in: document.text)
                if count == 0 {
                    allFound = false
                    break
                }
                total += count
                if firstMatchOffset < 0,
                   let range = document.text.range(of: keyword, options: .caseInsensitive) {
                    firstMatchOffset = document.text.distance(
                        from: document.text.startIndex,
                        to: range.lowerBound
                    )
                }
            }

            guard allFound else { continue }

            var score = total
            if keywords.contains(where: {
                document.note.title.range(of: $0, options: .caseInsensitive) != nil
            }) {
                score += 50
            }
            if keywords.contains(where: {
                document.note.relativePath.range(of: $0, options: .caseInsensitive) != nil
            }) {
                score += 10
            }

            results.append(SearchResult(
                note: document.note,
                score: score,
                matches: total,
                snippet: snippet(from: document.text, around: max(0, firstMatchOffset))
            ))
        }

        return results.sorted {
            $0.score == $1.score
                ? $0.note.relativePath.localizedStandardCompare($1.note.relativePath) == .orderedAscending
                : $0.score > $1.score
        }
    }

    /// 文件夹按名称/相对路径匹配：关键词 AND、不区分大小写；名字命中权重高于路径。
    static func searchFolders(
        _ query: String,
        in folders: [VaultNode],
        notes: [Note]
    ) -> [FolderSearchResult] {
        let keywords = terms(from: query).map { $0.lowercased() }
        guard !keywords.isEmpty else { return [] }

        var results: [FolderSearchResult] = []
        for folder in folders where folder.isDirectory {
            let name = folder.name.lowercased()
            let path = folder.relativePath.lowercased()
            guard keywords.allSatisfy({ path.contains($0) }) else { continue }

            var score = 0
            for keyword in keywords {
                if name.contains(keyword) { score += 50 }
                if path.contains(keyword) { score += 10 }
            }

            let prefix = path + "/"
            let noteCount = notes.reduce(0) { count, note in
                count + (note.relativePath.lowercased().hasPrefix(prefix) ? 1 : 0)
            }
            results.append(FolderSearchResult(
                url: folder.url,
                name: folder.name,
                relativePath: folder.relativePath,
                noteCount: noteCount,
                score: score
            ))
        }

        return results.sorted {
            $0.score == $1.score
                ? $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending
                : $0.score > $1.score
        }
    }

    /// 多关键词里最早出现的位置（用于生成片段）
    static func firstMatchOffset(of terms: [String], in text: String) -> Int? {
        var earliest: Int?
        for term in terms {
            guard let range = text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) else { continue }
            let offset = text.distance(from: text.startIndex, to: range.lowerBound)
            if earliest == nil || offset < earliest! { earliest = offset }
        }
        return earliest
    }

    static func occurrences(of keyword: String, in text: String) -> Int {
        guard !keyword.isEmpty else { return 0 }
        var count = 0
        var searchRange = text.startIndex..<text.endIndex
        while let found = text.range(of: keyword, options: .caseInsensitive, range: searchRange) {
            count += 1
            guard found.upperBound < text.endIndex else { break }
            searchRange = found.upperBound..<text.endIndex
        }
        return count
    }

    /// 截取命中位置附近的文字，压平换行并去掉行首的 Markdown 记号
    static func snippet(from text: String, around offset: Int, radius: Int = 26) -> String {
        let characters = Array(text)
        guard !characters.isEmpty else { return "" }

        let center = min(max(0, offset), characters.count - 1)
        let start = max(0, center - radius)
        let end = min(characters.count, center + radius * 2)

        var slice = String(characters[start..<end])
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")

        // 片段是给列表看的，把 Markdown 记号压掉，避免出现 “### 代码 ```swift” 这种噪音
        slice = slice.replacingOccurrences(of: #"[#>*`_~]+"#, with: " ", options: .regularExpression)
        slice = slice.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        slice = slice.trimmingCharacters(in: .whitespaces)

        let prefix = start > 0 ? "…" : ""
        let suffix = end < characters.count ? "…" : ""
        return prefix + slice.trimmingCharacters(in: .whitespaces) + suffix
    }
}
