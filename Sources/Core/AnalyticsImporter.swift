import Foundation

/// 把一份「分析数据」文件摊平成可搜索的字段表。
///
/// iOS 的分析文件不是单一 JSON：
/// - `Analytics-YYYY-MM-DD-*.ips`：一个巨大的 JSON 对象，里面 `Analytics` 是数组，
///   每项带 `timestamp` 与一串 `last_value_*` 键。
/// - 崩溃/卡死报告：第一行 header，空行之后是报告主体。
/// - 有些版本是逐行 JSON（JSONL）。
///
/// 三种都试一遍，能摊多少摊多少。读不到就照实说读不到，不猜键名。
enum AnalyticsImporter {
    struct Field: Identifiable {
        let id: String
        let key: String
        let value: String
        let category: String
    }

    struct Result {
        var fields: [Field] = []
        var fileName = ""
        var byteCount = 0
        var log: [String] = []
        var truncated = false
    }

    static let maximumBytes = 96 * 1024 * 1024
    static let maximumFields = 6000

    // MARK: - 入口

    static func parse(url: URL) -> Result {
        var result = Result()
        result.fileName = url.lastPathComponent

        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        guard let handle = try? FileHandle(forReadingFrom: url) else {
            result.log.append("打不开这个文件")
            return result
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        let data = handle.readData(ofLength: min(size == 0 ? maximumBytes : size, maximumBytes))
        try? handle.close()
        result.byteCount = data.count
        guard !data.isEmpty else {
            result.log.append("文件是空的")
            return result
        }

        if let object = wholeJSON(data) {
            result.log.append("按整体 JSON 解析")
            var fields: [Field] = []
            flatten(object, path: "", into: &fields, depth: 0)
            result.fields = fields
        } else if let (header, body) = twoPartIPS(data) {
            result.log.append("按两段式 .ips 解析")
            var fields: [Field] = []
            flatten(header, path: "header", into: &fields, depth: 0)
            flatten(body, path: "report", into: &fields, depth: 0)
            result.fields = fields
        } else {
            result.log.append("按逐行 JSON 解析")
            var fields: [Field] = []
            for line in data.split(separator: 0x0A) {
                guard let object = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any]
                else { continue }
                flatten(object, path: "", into: &fields, depth: 0)
                if fields.count > maximumFields { break }
            }
            result.fields = fields
        }

        if result.fields.count > maximumFields {
            result.fields = Array(result.fields.prefix(maximumFields))
            result.truncated = true
        }
        result.fields = result.fields.map {
            Field(id: $0.key, key: $0.key, value: $0.value, category: category(for: $0.key))
        }.sorted { $0.key < $1.key }

        result.log.append("字段 \(result.fields.count) 条")
        return result
    }

    // MARK: - 解析

    private static func wholeJSON(_ data: Data) -> Any? {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
        return object
    }

    private static func twoPartIPS(_ data: Data) -> ([String: Any], [String: Any])? {
        guard let newline = data.firstIndex(of: 0x0A) else { return nil }
        guard let header = (try? JSONSerialization.jsonObject(with: data[data.startIndex..<newline])) as? [String: Any]
        else { return nil }
        let body = (try? JSONSerialization.jsonObject(with: data[data.index(after: newline)...])) as? [String: Any] ?? [:]
        return (header, body)
    }

    private static func flatten(_ value: Any, path: String, into fields: inout [Field], depth: Int) {
        guard fields.count <= maximumFields else { return }
        guard depth <= 6 else { return }
        switch value {
        case let dictionary as [String: Any]:
            for (key, child) in dictionary {
                let next = path.isEmpty ? key : "\(path).\(key)"
                flatten(child, path: next, into: &fields, depth: depth + 1)
            }
        case let array as [Any]:
            for (index, child) in array.enumerated() {
                let next = "\(path)[\(index)]"
                flatten(child, path: next, into: &fields, depth: depth + 1)
            }
        case let number as NSNumber:
            fields.append(Field(id: path, key: path, value: number.stringValue, category: ""))
        case let text as String:
            fields.append(Field(id: path, key: path, value: text, category: ""))
        default:
            fields.append(Field(id: path, key: path, value: "\(value)", category: ""))
        }
    }

    /// 按关键字归类，纯粹为了让「面板 / 相机」这种字段在几千条里能被一眼找到。
    static func category(for key: String) -> String {
        let lower = key.lowercased()
        func has(_ words: [String]) -> Bool { words.contains { lower.contains($0) } }
        if has(["display", "panel", "screen", "backlight", "nits", "refresh", "gamut", "brightness"]) {
            return "显示"
        }
        if has(["camera", "lens", "sensor", "isp", "image", "photo"]) { return "相机" }
        if has(["battery", "capacity", "cycle", "gasgauge", "charge", "voltage", "temperature"]) {
            return "电池"
        }
        if has(["wifi", "wlan", "bt", "bluetooth", "baseband", "cellular", "modem"]) { return "网络" }
        return "其它"
    }

    static let categories = ["显示", "相机", "电池", "网络", "其它"]
}
