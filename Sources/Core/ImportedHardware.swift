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
