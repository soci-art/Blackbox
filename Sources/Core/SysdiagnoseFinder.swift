import Foundation

struct SysdiagnoseItem: Identifiable {
    let id: String          // 完整路径
    let name: String
    let size: Int
    let date: Date?
    let isDirectory: Bool
}

/// 直接在磁盘上找 sysdiagnose，不经过系统选择器、也不经过分享扩展。
///
/// 这条路对 LiveContainer 尤其重要：它不支持文档选择器与分享扩展，
/// 但那两样只是「把文件递进来」的方式；文件本来就在这台机器上，
/// 有 hotd0g 的只读权限就能直接读。
enum SysdiagnoseFinder {
    static let roots = [
        "/private/var/mobile/Library/Logs/CrashReporter",
        "/private/var/mobile/Library/Logs/CrashReporter/DiagnosticLogs",
        "/private/var/mobile/Library/Logs/CrashReporter/Retired",
        "/private/var/mobile/Library/Logs",
    ]

    static func find() -> [SysdiagnoseItem] {
        ensureAccess()
        let manager = FileManager.default
        var items: [SysdiagnoseItem] = []

        for root in roots {
            guard let names = try? manager.contentsOfDirectory(atPath: root) else { continue }
            for name in names where name.lowercased().contains("sysdiagnose") {
                let path = (root as NSString).appendingPathComponent(name)
                let attributes = try? manager.attributesOfItem(atPath: path)
                let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0
                let isDirectory = (attributes?[.type] as? FileAttributeType) == .typeDirectory
                items.append(SysdiagnoseItem(id: path,
                                             name: name,
                                             size: size,
                                             date: attributes?[.modificationDate] as? Date,
                                             isDirectory: isDirectory))
            }
        }

        var seen = Set<String>()
        return items
            .filter { seen.insert($0.id).inserted }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    /// 电池那条线：磁盘上最近的几份 `Analytics-*`（当天那份是最新的）。
    static func recentAnalytics(limit: Int = 6) -> [SysdiagnoseItem] {
        ensureAccess()
        let manager = FileManager.default
        var items: [SysdiagnoseItem] = []
        for root in roots {
            guard let names = try? manager.contentsOfDirectory(atPath: root) else { continue }
            for name in names where name.hasPrefix("Analytics-") {
                let path = (root as NSString).appendingPathComponent(name)
                let attributes = try? manager.attributesOfItem(atPath: path)
                items.append(SysdiagnoseItem(id: path,
                                             name: name,
                                             size: (attributes?[.size] as? NSNumber)?.intValue ?? 0,
                                             date: attributes?[.modificationDate] as? Date,
                                             isDirectory: false))
            }
        }
        return items
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
            .prefix(limit)
            .map { $0 }
    }

    private static func ensureAccess() {
        let manager = FileManager.default
        if manager.isReadableFile(atPath: "/private/var/mobile/Library/Logs/CrashReporter") { return }
        _ = hd_grant_path("/private/var/mobile/Library")
    }
}
