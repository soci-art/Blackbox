import Foundation

/// 一次授权，长期复用。
///
/// hotd0g 每次都要跟 `siriactionsd` 走一次 XPC 往返换只读扩展；那个 daemon 是按需
/// 启动的，状态不好时连不上（探针里量到过 1ms 被作废）。所以拿到扩展之后立刻把它
/// 重新签成一个 token 存盘，下次启动直接 `sandbox_extension_consume`，不必再由
/// daemon 出面。token 不能凭空造权限：它只固化「此刻确实持有」的路径。
///
/// 这条取法借自 huami1314/Facet 的 `Hotd0g.swift`（GPL-3.0）：token 持久化、
/// 路径归一化、按根缓存。
enum LogAccess {
    private static let defaultsKey = "Blackbox.sandboxTokens.v1"
    private static let lock = NSLock()
    private static var consumed: Set<String> = []

    // MARK: - 授权

    /// 确保能读 `root`。顺序：已存 token → 本来就通 → 走 hotd0g（成功后签发 token）。
    @discardableResult
    static func ensure(_ root: String, log: (String) -> Void) -> Bool {
        let target = normalize(root)

        if hasCoverage(target) {
            log("沿用已存令牌 \(target)")
            return true
        }
        if consume(tokenFor: target, log: log) { return true }
        if FileManager.default.isReadableFile(atPath: target) {
            log("可直接读取 \(target)")
            return true
        }

        let result = hd_grant_path(target) as? [String: Any] ?? [:]
        guard result["ok"] as? Bool == true else {
            let detail = (result["detail"] as? String)
                ?? (result["error"] as? String) ?? "未知原因"
            log("grant 失败：\(detail)")
            return false
        }

        if let token = hd_issue_token(target), !token.isEmpty {
            remember(token, root: target, log: log)
        }
        mark(target)
        return true
    }

    static func isAvailable(_ path: String) -> Bool {
        hasCoverage(normalize(path)) || FileManager.default.isReadableFile(atPath: path)
    }

    // MARK: - 令牌

    private static func store() -> [String: String] {
        (UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: String]) ?? [:]
    }

    private static func tokenFor(_ root: String) -> String? {
        let value = store()[root]
        return (value?.isEmpty == false) ? value : nil
    }

    private static func consume(tokenFor root: String, log: (String) -> Void) -> Bool {
        guard let token = tokenFor(root) else { return false }
        if hd_consume_token(token) >= 0 {
            log("令牌有效 \(root)")
            mark(root)
            return true
        }
        forget(root, log: log)
        return false
    }

    private static func remember(_ token: String, root: String, log: (String) -> Void) {
        var all = store()
        all[root] = token
        if all.count > 8 {
            for key in all.keys.prefix(all.count - 8) { all.removeValue(forKey: key) }
        }
        UserDefaults.standard.set(all, forKey: defaultsKey)
        log("已签发令牌 \(root)")
    }

    private static func forget(_ root: String, log: (String) -> Void) {
        var all = store()
        all.removeValue(forKey: root)
        UserDefaults.standard.set(all, forKey: defaultsKey)
        log("令牌失效，已丢弃 \(root)")
    }

    // MARK: - 路径与缓存

    private static func normalize(_ path: String) -> String {
        var value = path
        while value.count > 1 && value.hasSuffix("/") { value.removeLast() }
        if value.hasPrefix("/var/") { value = "/private" + value }
        return value
    }

    private static func mark(_ root: String) {
        lock.lock(); consumed.insert(root); lock.unlock()
    }

    private static func hasCoverage(_ target: String) -> Bool {
        lock.lock()
        let roots = consumed
        lock.unlock()
        return roots.contains { target == $0 || target.hasPrefix($0 + "/") }
    }
}
