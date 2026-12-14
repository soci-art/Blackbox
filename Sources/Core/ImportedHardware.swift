import Foundation

/// 从导入的 sysdiagnose 字段里，挑出能确证的硬件事实。
///
/// 每条都对应真包里的原始键（本机实测）：
/// - `dram-vendor` = <53616d73756e67…> → ASCII "Samsung"
/// - `wifi-chipset` = "4387"
/// - `BatteryData` = {…"CycleCount"=79,"DesignCapacity"=4297,"Serial"="F5D63…","MfgData"=<47574c…>…}
/// - `max-nit-value` = <7f080000> → 2175（小端）
/// 解不出来的一律返回 nil，界面上就不显示，不拿近似值凑。
struct ImportedHardware {
    var dramVendor: String?
    var wifiChipset: String?
    var batterySerial: String?
    var batteryMaker: String?
    var cycleCount: Int?
    var designCapacity: Int?
    var nominalCapacity: Int?
    var maxNits: Int?
    var nandVendor: String?
    var nandChip: String?

    var isEmpty: Bool {
        dramVendor == nil && wifiChipset == nil && batterySerial == nil
            && cycleCount == nil && maxNits == nil
    }

    static func read() -> ImportedHardware? {
        guard let memory = ImportStore.load() else { return nil }
        let fields = memory.fields
        var result = ImportedHardware()

        func value(_ fragment: String) -> String? {
            fields.first { $0.key.lowercased().contains(fragment.lowercased()) }
                .map { ImportStore.clean($0.value) }
        }

        if let raw = value("dram-vendor"), let text = ascii(raw) {
            result.dramVendor = text
        }
        if let chip = value("wifi-chipset"), chip.rangeOfCharacter(from: .decimalDigits) != nil {
            result.wifiChipset = chip
        }
        if let nits = value("max-nit-value"), let number = littleEndian(nits) {
            result.maxNits = number
        }

        // 存储：ioreg 里 NAND 节点的 vendor-name / chip-id
        for field in fields {
            let text = field.value
            if result.nandVendor == nil,
               let name = rawValue(in: text, key: "vendor-name") {
                result.nandVendor = nandName(name)
            }
            if result.nandChip == nil,
               let chip = rawValue(in: text, key: "chip-id") {
                result.nandChip = chip
            }
            if result.nandVendor != nil && result.nandChip != nil { break }
        }

        if let battery = value("BatteryData") {
            result.cycleCount = int(battery, "CycleCount")
            result.designCapacity = int(battery, "DesignCapacity")
            result.nominalCapacity = int(battery, "NominalChargeCapacity")
            result.batterySerial = quoted(battery, "Serial")
            if let hex = angleHex(battery, "MfgData") { result.batteryMaker = ascii(hex) }
        }

        return result.isEmpty ? nil : result
    }

    // MARK: - 解码

    /// `<53616d73756e67…>` 这种十六进制串 → ASCII（"Samsung"）。
    private static func ascii(_ raw: String) -> String? {
        let hex = raw.filter { $0.isHexDigit }
        guard hex.count >= 6, hex.count % 2 == 0 else { return nil }
        var bytes: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        while bytes.last == 0 { bytes.removeLast() }
        guard let text = String(bytes: bytes, encoding: .ascii) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.allSatisfy({ $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" }) else {
            return nil
        }
        return trimmed
    }

    private static func littleEndian(_ raw: String) -> Int? {
        let hex = raw.replacingOccurrences(of: "\"", with: "").uppercased()
        guard hex.count >= 8 else { return nil }
        var value = 0
        for offset in stride(from: 6, through: 0, by: -2) {
            let start = hex.index(hex.startIndex, offsetBy: offset)
            let end = hex.index(start, offsetBy: 2)
            guard let byte = UInt8(hex[start..<end], radix: 16) else { return nil }
            value = value << 8 | Int(byte)
        }
        return value > 0 ? value : nil
    }

    /// 从一段 ioreg 字典文本里取 `"key"="value"`。
    private static func rawValue(in text: String, key: String) -> String? {
        guard let range = text.range(of: "\"\(key)\"=\"") else { return nil }
        let tail = text[range.upperBound...]
        guard let end = tail.firstIndex(of: "\"") else { return nil }
        let value = String(tail[tail.startIndex..<end]).trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }

    private static func nandName(_ raw: String) -> String? {
        let lower = raw.lowercased()
        if lower.contains("hynix") { return "海力士" }
        if lower.contains("kioxia") || lower.contains("toshiba") { return "铠侠" }
        if lower.contains("sandisk") { return "闪迪" }
        if lower.contains("micron") { return "美光" }
        if lower.contains("samsung") { return "三星" }
        if lower.contains("ymtc") { return "长江存储" }
        return raw
    }

    /// 电芯厂：`MfgData` 前三位的厂商码，社区对照。
    static func batteryVendor(_ code: String?) -> String? {
        guard let code, code.count >= 3 else { return nil }
        switch String(code.prefix(3)).uppercased() {
        case "GWL": return "惠州德赛"
        case "SWD": return "欣旺达"
        case "SMP": return "新普科技"
        case "SDI": return "三星 SDI"
        case "ATL": return "新能源科技"
        default: return nil
        }
    }

    private static func int(_ text: String, _ key: String) -> Int? {
        guard let range = text.range(of: "\"\(key)\"=") else { return nil }
        let tail = text[range.upperBound...]
        let digits = tail.prefix { $0.isNumber }
        return Int(digits)
    }

    private static func quoted(_ text: String, _ key: String) -> String? {
        guard let range = text.range(of: "\"\(key)\"=\"") else { return nil }
        let tail = text[range.upperBound...]
        guard let end = tail.firstIndex(of: "\"") else { return nil }
        let value = String(tail[tail.startIndex..<end])
        return value.isEmpty ? nil : value
    }

    private static func angleHex(_ text: String, _ key: String) -> String? {
        guard let range = text.range(of: "\(key)\"=<") else { return nil }
        let tail = text[range.upperBound...]
        guard let end = tail.firstIndex(of: ">") else { return nil }
        return String(tail[tail.startIndex..<end])
    }
}
