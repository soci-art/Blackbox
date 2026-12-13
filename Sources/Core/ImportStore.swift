import Foundation

/// 导入结果的本地记忆。
///
/// sysdiagnose 十几兆，解析一次几十秒；不记住的话每次打开都要重来。
/// 这里只存「摊平后的字段」和来源信息，存在 Documents 里，几 MB 封顶。
struct ImportMemory: Codable {
    var source: String
    var date: Date
    var fields: [AnalyticsImporter.Field]
}

enum ImportStore {
    private static var fileURL: URL {
        let dir = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Documents", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("import-memory.json")
    }

    static func save(source: String, fields: [AnalyticsImporter.Field]) {
        let memory = ImportMemory(source: source, date: Date(), fields: Array(fields.prefix(4000)))
        guard let data = try? JSONEncoder().encode(memory) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    static func load() -> ImportMemory? {
        guard let data = try? Data(contentsOf: fileURL),
              let memory = try? JSONDecoder().decode(ImportMemory.self, from: data),
              !memory.fields.isEmpty else { return nil }
        return memory
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// 面板 / 厂商相关的那几条，硬件页直接拿来显示。
    static func panelHits() -> [AnalyticsImporter.Field] {
        (load()?.fields ?? []).filter {
            let key = $0.key.lowercased()
            return key.contains("panel") || key.contains("vendor") || key.contains("manufacturer")
        }
    }

    static func panelValue() -> String? {
        guard let first = panelHits().first else { return nil }
        let value = first.value.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
