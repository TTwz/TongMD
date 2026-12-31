import Foundation

/// Token 存储在 Application Support 下的 0600 文件里。
///
/// 为什么不用钥匙串：App 是 ad-hoc 签名，身份每次构建都会变，macOS 无法校验
/// 访问者身份，于是每次启动读 token 都会弹「想要使用钥匙串中的机密信息」。
/// 文件方案没有 ACL 校验，启动静默；代价是 token 以明文存在于本机，
/// 仅靠 POSIX 权限（0600）保护，同用户的其它进程理论上可读。
enum TokenStore {
    /// 测试用：把目录指到临时位置，避免污染真实配置
    static var directoryOverride: URL?

    static var directory: URL {
        if let directoryOverride { return directoryOverride }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        return base.appendingPathComponent("TongMD", isDirectory: true)
    }

    static var fileURL: URL {
        directory.appendingPathComponent("credentials.json")
    }

    private static func readJSON() -> [String: Any] {
        guard let data = try? Data(contentsOf: fileURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return json
    }

    private static func writeJSON(_ json: [String: Any]) -> Bool {
        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            if json.isEmpty {
                try? fileManager.removeItem(at: fileURL)
                return true
            }
            let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted])
            try data.write(to: fileURL, options: [.atomic])
            try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            return true
        } catch {
            return false
        }
    }

    /// 旧版全局 Token（保留用于读取已有配置和迁移）
    static func load() -> String {
        readJSON()["githubToken"] as? String ?? ""
    }

    @discardableResult
    static func save(_ token: String) -> Bool {
        var json = readJSON()
        if token.isEmpty {
            json.removeValue(forKey: "githubToken")
        } else {
            json["githubToken"] = token
        }
        return writeJSON(json)
    }

    /// 所有按笔记库保存的 Token：[笔记库绝对路径: Token]
    static func loadAllVaultTokens() -> [String: String] {
        guard let raw = readJSON()["vaultTokens"] as? [String: Any] else { return [:] }
        return raw.compactMapValues { $0 as? String }
    }

    /// 读某个笔记库自己的 Token（没有单独配置时返回 nil）
    static func load(vault path: String) -> String? {
        loadAllVaultTokens()[path]
    }

    /// 保存某个笔记库自己的 Token；空字符串表示清除该库的 Token
    @discardableResult
    static func save(_ token: String, forVault path: String) -> Bool {
        guard !path.isEmpty else { return save(token) }
        var json = readJSON()
        var tokens = (json["vaultTokens"] as? [String: Any])?.compactMapValues { $0 as? String } ?? [:]
        if token.isEmpty {
            tokens.removeValue(forKey: path)
        } else {
            tokens[path] = token
        }
        if tokens.isEmpty {
            json.removeValue(forKey: "vaultTokens")
        } else {
            json["vaultTokens"] = tokens
        }
        return writeJSON(json)
    }
}
