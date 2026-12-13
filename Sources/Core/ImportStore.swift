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

    /// 按 key 片段找一条，值会去掉 ioreg 的尖括号与引号。
    static func artifact(_ fragment: String) -> String? {
        let memory = load()
        guard let field = memory?.fields.first(where: {
            $0.key.lowercased().contains(fragment.lowercased())
        }) else { return nil }
        return clean(field.value)
    }

    static func clean(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while let first = text.first, first == "<" || first == "\"" {
            text.removeFirst()
        }
        while let last = text.last, last == ">" || last == "\"" {
            text.removeLast()
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// 面板：有厂商就「厂商（前缀）」，没有就只给序列号。
    static func panelValue() -> String? {
        guard let serial = artifact("raw-panel-serial-number"), !serial.isEmpty else { return nil }
        if let vendor = PanelID.vendor(serial) {
            return "\(vendor) · \(PanelID.prefix(serial))"
        }
        return "序列号 \(String(serial.prefix(12)))（厂商未收录）"
    }

    static func panelSerial() -> String? { artifact("raw-panel-serial-number") }
    static func coverglass() -> String? { artifact("coverglass-serial-number") }
    static func lightSensor() -> String? { artifact("ambient-light-sensor-serial-num") }
    static func memoryDate() -> Date? { load()?.date }
    static func memorySource() -> String? { load()?.source }
}
