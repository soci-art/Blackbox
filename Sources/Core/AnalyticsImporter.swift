import Foundation

/// 把一份「分析数据」文件——或者一个 sysdiagnose 包——摊平成可搜索的字段表。
///
/// 四种输入：
/// - **`.tar.gz` / `.tar`**：sysdiagnose 落盘就是这个。先 zlib 解压再拆 tar。
/// - **文件夹**：解压后的同一种东西。
/// - **Analytics-*.ips**：一个巨大的 JSON；崩溃/卡死报告：header 加报告体。
/// - **普通文本 / plist**：按 `key = value` 或 `key: value` 抽。
///
/// 读不到的字段就让它读不到——不按机型去猜厂家。
enum AnalyticsImporter {
    struct Field: Identifiable, Codable {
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
        var wasArchive = false
        var battery: BatteryReading?
    }

    static let maximumBytes = 96 * 1024 * 1024
    static let maximumFileBytes = 16 * 1024 * 1024
    static let maximumEntryBytes = 16 * 1024 * 1024
    static let maximumFiles = 900
    static let maximumFields = 6000

    // MARK: - 入口

    static func parse(url: URL) -> Result {
        var result = Result()
        result.fileName = url.lastPathComponent

        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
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

            // 归档走流式解包：内存里只留白名单里的小文件
            let extracted = BBExtractArchiveAtPath(url.path,
                                                   UInt(maximumEntryBytes),
                                                   UInt(maximumBytes),
                                                   200) as? [String: Data]

            if let entries = extracted, !entries.isEmpty {
                // 压缩包：解开后每一份都当成一个文件来读
                result.wasArchive = true
                result.isBundle = true
                result.fileCount = entries.count
                for (name, content) in entries {
                    if result.fields.count >= maximumFields { break }
                    let focus = name.lowercased().contains("ioreg")
                    guard let fields = parseData(content, base: name, focus: focus), !fields.isEmpty else { continue }
                    result.fields.append(contentsOf: fields)
                    result.parsedFiles += 1
                    result.byteCount += content.count
                }
                result.battery = batteryFrom(entries)
                let names = entries.keys.sorted().prefix(6).joined(separator: "、")
                result.log.append("压缩包解开 \(entries.count) 份：\(names)")
            } else if let data = readAll(url),
                      let fields = parseData(data, base: ""), !fields.isEmpty {
                result.fields = fields
                result.parsedFiles = 1
                result.byteCount = data.count
                // 单份 Analytics 就是电池遥测的来源，别等整包才跑。
                if url.lastPathComponent.hasPrefix("Analytics-") {
                    result.battery = BatteryReader.read(paths: [url.path], log: { _ in })
                }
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

    private static func readAll(_ url: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        let data = handle.readData(ofLength: min(size == 0 ? maximumFileBytes : size, maximumFileBytes))
        return data.isEmpty ? nil : data
    }

    /// 包里那些 `Analytics-*`：电池那套解析可以直接跑在上面。
    /// 归档里的内容是内存里的 Data，所以先落到临时目录再交给 BatteryReader（它按路径读）。
    private static func batteryFrom(_ entries: [String: Data]) -> BatteryReading? {
        let analytics = entries.filter { name, _ in
            (name as NSString).lastPathComponent.hasPrefix("Analytics-")
        }
        guard !analytics.isEmpty else { return nil }

        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("bb-import-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        var paths: [String] = []
        for (name, content) in analytics.prefix(60) {
            let file = dir.appendingPathComponent((name as NSString).lastPathComponent)
            try? content.write(to: file)
            paths.append(file.path)
        }
        return BatteryReader.read(paths: paths, log: { _ in })
    }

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
        for case let url as URL in enumerator {
            if result.fields.count >= maximumFields { break }
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else { continue }

            // 只读有信息量的那几类，别在几千个 plist 上耗时间
            guard wanted(url.lastPathComponent) else { continue }

            let size = values.fileSize ?? 0
            // 单个文件过大就跳过这一份，而不是放弃整个包
            if size > maximumEntryBytes {
                result.log.append("跳过过大文件：\(url.lastPathComponent)")
                continue
            }
            if total + size > maximumBytes {
                result.log.append("预算用尽，后面的没读")
                break
            }

            result.fileCount += 1
            let relative = url.path.replacingOccurrences(of: root.path, with: "")
            guard let data = readAll(url) else { continue }
            let focus = relative.lowercased().contains("ioreg")
            if let fields = parseData(data, base: relative, focus: focus), !fields.isEmpty {
                result.fields.append(contentsOf: fields)
                result.parsedFiles += 1
                total += data.count
            }
        }
        result.byteCount = total
    }

    /// 与 C 里那份白名单一致：ioreg / 设备树 / Analytics / 系统版本。
    static func wanted(_ name: String) -> Bool {
        let lower = name.lowercased()
        if lower.contains("ioreg") || lower.contains("iodevicetree")
            || lower.contains("ioservice") || lower.contains("devicetree") { return true }
        if name.hasPrefix("Analytics-") { return true }
        if lower == "systemversion.txt" || lower.contains("sysdiagnose.log") { return true }
        return false
    }

    // MARK: - 单份内容

    private static func parseData(_ data: Data, base: String, focus: Bool = false) -> [Field]? {
        guard !data.isEmpty else { return nil }
        var fields: [Field] = []

        // 1) JSON（整体、两段式 .ips、逐行 JSONL 的头部）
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

        // 3) 文本：`key = value` / `key: value`
        guard !data.contains(0) else { return nil }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        else { return nil }

        let keywords = ["panel", "display", "vendor", "manufacturer", "sensor", "camera",
                        "lcd", "oled", "backlight", "serial", "product", "model", "board",
                        "chip", "soc", "nits", "gamut",
                        "batterydata", "cyclecount", "designcapacity", "nominalchargecapacity",
                        "chem", "gasgauge", "max-nit-value", "wifi-chipset", "dram-vendor"]
        var count = 0
        for raw in text.split(separator: "\n", omittingEmptySubsequences: true) {
            if count >= (focus ? 4000 : 1500) { break }
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if focus {
                let lower = line.lowercased()
                guard keywords.contains(where: { lower.contains($0) }) else { continue }
            }
            if let range = line.range(of: " = ") {
                fields.append(Field(id: base, key: fieldKey(String(line[line.startIndex..<range.lowerBound]), base),
                                    value: String(line[range.upperBound...]), category: ""))
                count += 1
            } else if let range = line.range(of: ": ") {
                let key = String(line[line.startIndex..<range.lowerBound])
                if key.count < 120 {
                    fields.append(Field(id: base, key: fieldKey(key, base),
                                        value: String(line[range.upperBound...]), category: ""))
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
            fields.append(Field(id: path, key: fieldKey(path, prefix), value: number.stringValue, category: ""))
        case let text as String:
            fields.append(Field(id: path, key: fieldKey(path, prefix), value: text, category: ""))
        case let date as Date:
            fields.append(Field(id: path, key: fieldKey(path, prefix),
                                value: ISO8601DateFormatter().string(from: date), category: ""))
        default:
            fields.append(Field(id: path, key: fieldKey(path, prefix), value: "\(value)", category: ""))
        }
    }

    private static func fieldKey(_ path: String, _ prefix: String) -> String {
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
