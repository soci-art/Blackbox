import Foundation

/// 把一份「分析数据」文件——或者一个 sysdiagnose 包——摊平成可搜索的字段表。
///
/// 三种输入：
/// - **sysdiagnose 包**（文件夹）：里面有 ioreg、plist、txt 几百上千份，
///   硬件配置（显示、相机、传感器）就散在这些文件里。这里整包遍历。
/// - **Analytics-*.ips**：一个巨大的 JSON；崩溃/卡死报告：第一行 header 加报告体。
/// - **普通文本 / plist**：按 `key = value` 或 `key: value` 抽。
///
/// 读不到的字段就让它读不到——不按机型去猜厂家。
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
        var fileCount = 0
        var parsedFiles = 0
        var log: [String] = []
        var truncated = false
        var isBundle = false
        var battery: BatteryReading?
    }

    static let maximumBytes = 400 * 1024 * 1024
    static let maximumFileBytes = 24 * 1024 * 1024
    static let maximumFiles = 900
    static let maximumFields = 6000

    // MARK: - 入口

    static func parse(url: URL) -> Result {
        var result = Result()
        result.fileName = url.lastPathComponent

        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        let isDirectory = values?.isDirectory ?? false
        result.isBundle = isDirectory

        if isDirectory {
            walk(url, into: &result)
            let analytics = analyticsFiles(in: url)
            if !analytics.isEmpty {
                result.battery = BatteryReader.read(paths: analytics, log: { _ in })
            }
        } else {
            result.fileCount = 1
            if let fields = parseFile(url, base: ""), !fields.isEmpty {
                result.fields = fields
                result.parsedFiles = 1
                result.byteCount = (values?.fileSize ?? 0)
            } else {
                result.log.append("这份文件里没有可读的字段")
            }
        }

        if result.fields.count > maximumFields {
            result.fields = Array(result.fields.prefix(maximumFields))
            result.truncated = true
        }
        result.fields = result.fields
            .map { Field(id: $0.key, key: $0.key, value: $0.value, category: category(for: $0.key)) }
            .sorted { $0.key < $1.key }
        result.log.append("文件 \(result.fileCount) 份，解析成功 \(result.parsedFiles) 份，字段 \(result.fields.count) 条")
        return result
    }

    /// 包里那些 `Analytics-*`：电池那套解析可以直接跑在上面。
    private static func analyticsFiles(in root: URL) -> [String] {
        let manager = FileManager.default
        guard let enumerator = manager.enumerator(at: root, includingPropertiesForKeys: nil,
                                                  options: [.skipsHiddenFiles]) else { return [] }
        var found: [String] = []
        for case let url as URL in enumerator {
            if url.lastPathComponent.hasPrefix("Analytics-") {
                found.append(url.path)
                if found.count >= 60 { break }
            }
        }
        return found
    }

    private static func walk(_ root: URL, into result: inout Result) {
        let manager = FileManager.default
        guard let enumerator = manager.enumerator(at: root,
                                                  includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                                  options: [.skipsHiddenFiles]) else {
            result.log.append("打不开这个文件夹")
            return
        }
        var total = 0
        var budget = maximumBytes
        for case let url as URL in enumerator {
            if result.fields.count >= maximumFields { break }
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else { continue }
            let size = values.fileSize ?? 0
            if result.fileCount >= maximumFiles { break }
            if budget - size < 0 { result.log.append("达到体积上限，后面的没读"); break }
            budget -= size
            result.fileCount += 1
            let relative = url.path.replacingOccurrences(of: root.path, with: "")
            if let fields = parseFile(url, base: relative), !fields.isEmpty {
                result.fields.append(contentsOf: fields)
                result.parsedFiles += 1
                total += size
            }
        }
        result.byteCount = total
    }

    // MARK: - 单个文件

    private static func parseFile(_ url: URL, base: String) -> [Field]? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        let data = handle.readData(ofLength: min(size == 0 ? maximumFileBytes : size, maximumFileBytes))
        try? handle.close()
        guard !data.isEmpty else { return nil }

        var fields: [Field] = []
        func add(_ path: String, _ value: String) {
            let key = base.isEmpty ? path : "\(base)│\(path)"
            fields.append(Field(id: key, key: key, value: value, category: ""))
        }

        // 1) JSON（整体、两段式 .ips、逐行 JSONL）
        if let object = try? JSONSerialization.jsonObject(with: data) {
            flatten(object, path: "", into: &fields, depth: 0, prefix: base)
            return fields.isEmpty ? nil : fields
        }
        if let newline = data.firstIndex(of: 0x0A),
           let header = try? JSONSerialization.jsonObject(with: data[data.startIndex..<newline]) as? [String: Any] {
            flatten(header, path: "header", into: &fields, depth: 0, prefix: base)
            if let body = try? JSONSerialization.jsonObject(with: data[data.index(after: newline)...]) {
                flatten(body, path: "report", into: &fields, depth: 0, prefix: base)
            }
            return fields.isEmpty ? nil : fields
        }

        // 2) plist（sysdiagnose 里大量是这个）
        if let object = try? PropertyListSerialization.propertyList(from: data, format: nil) {
            flatten(object, path: "", into: &fields, depth: 0, prefix: base)
            if !fields.isEmpty { return fields }
        }

        // 3) 文本：`key = value` / `key: value`，或者 ioreg 那种多级缩进
        guard !data.contains(0) else { return nil }   // 二进制跳过
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        else { return nil }

        var count = 0
        for raw in text.split(separator: "\n", omittingEmptySubsequences: true) {
            if count >= 1500 { break }
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if let range = line.range(of: " = ") {
                add(String(line[line.startIndex..<range.lowerBound]), String(line[range.upperBound...]))
                count += 1
            } else if let range = line.range(of: ": ") {
                let key = String(line[line.startIndex..<range.lowerBound])
                if key.count < 120 {
                    add(key, String(line[range.upperBound...]))
                    count += 1
                }
            }
        }
        return fields.isEmpty ? nil : fields
    }

    private static func flatten(_ value: Any, path: String, into fields: inout [Field],
                                depth: Int, prefix: String) {
        guard fields.count <= maximumFields, depth <= 8 else { return }
        switch value {
        case let dictionary as [String: Any]:
            for (key, child) in dictionary {
                let next = path.isEmpty ? key : "\(path).\(key)"
                flatten(child, path: next, into: &fields, depth: depth + 1, prefix: prefix)
            }
        case let array as [Any]:
            for (index, child) in array.enumerated() {
                flatten(child, path: "\(path)[\(index)]", into: &fields, depth: depth + 1, prefix: prefix)
            }
        case let number as NSNumber:
            fields.append(Field(id: path, key: key(path, prefix), value: number.stringValue, category: ""))
        case let text as String:
            fields.append(Field(id: path, key: key(path, prefix), value: text, category: ""))
        case let date as Date:
            fields.append(Field(id: path, key: key(path, prefix),
                                value: ISO8601DateFormatter().string(from: date), category: ""))
        default:
            fields.append(Field(id: path, key: key(path, prefix), value: "\(value)", category: ""))
        }
    }

    private static func key(_ path: String, _ prefix: String) -> String {
        prefix.isEmpty ? path : "\(prefix)│\(path)"
    }

    /// 按关键字归类，只为了让「面板 / 相机」在几千条里能被一眼找到。
    static func category(for key: String) -> String {
        let lower = key.lowercased()
        func has(_ words: [String]) -> Bool { words.contains { lower.contains($0) } }
        if has(["display", "panel", "screen", "backlight", "nits", "refresh", "gamut", "brightness", "lcd", "oled"]) {
            return "显示"
        }
        if has(["camera", "lens", "sensor", "isp", "image", "photo", "front", "rear"]) { return "相机" }
        if has(["battery", "capacity", "cycle", "gasgauge", "charge", "voltage", "temperature"]) { return "电池" }
        if has(["wifi", "wlan", "bt", "bluetooth", "baseband", "cellular", "modem", "antenna"]) { return "网络" }
        if has(["serial", "vendor", "manufacturer", "model", "board", "chip", "soc"]) { return "标识" }
        return "其它"
    }

    static let categories = ["显示", "相机", "电池", "网络", "标识", "其它"]
}
