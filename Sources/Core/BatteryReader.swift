import Foundation

/// 从每天的 `Analytics-*.ips` 里把电池遥测捞出来。
///
/// 这些文件不是「一条 JSON」，是很多行 JSON，每行一个采样，`message` 里带
/// `last_value_*` 字段。整文件解析会很慢，所以在内存映射的字节流上找
/// `last_value_CycleCount` / `last_value_NominalChargeCapacity`，只解命中行。
/// 这一层的取法来自 huami1314/BattLab（GPL-3.0）。
enum BatteryReader {
    /// 最多看多少天。够画趋势，也不至于把老机器拖死。
    static let maximumFiles = 45

    struct Metrics {
        var cycleCount: Int?
        var designCapacity: Int?
        var nominalCapacity: Int?
        var rawMaxCapacity: Int?
        var healthPercent: Double?
        var maxFCC: Int?
        var chemID: Int?
        var weekMfd: Int?
        var weightedRa: Int?
        var raTable: [RaPoint] = []
        var serialChanged: Int?
        var upoCount: Int?
        var safetyTotal: Int?
        var avgTempC: Double?
        var maxTempC: Double?
        var minTempC: Double?
        var operatingHours: Int?
        var dailyMaxSoc: Int?
        var dailyMinSoc: Int?
        var raw: [String: String] = [:]

        var isEmpty: Bool { cycleCount == nil && nominalCapacity == nil }
    }

    /// `paths` 是已经能直接读到的 Analytics 文件（权限由调用方负责）。
    static func read(paths: [String], log: (String) -> Void) -> BatteryReading? {
        guard !paths.isEmpty else { return nil }
        let ordered = paths.sorted { ($0 as NSString).lastPathComponent < ($1 as NSString).lastPathComponent }
        let recent = Array(ordered.suffix(maximumFiles))

        let started = CFAbsoluteTimeGetCurrent()
        var parsed = [Metrics?](repeating: nil, count: recent.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: recent.count) { index in
            let metrics = extract(path: recent[index])
            lock.lock()
            parsed[index] = metrics
            lock.unlock()
        }
        let elapsed = Int((CFAbsoluteTimeGetCurrent() - started) * 1000)
        let hits = parsed.compactMap { $0 }.count
        log("电池：\(recent.count) 份日志，命中 \(hits) 份，用时 \(elapsed) ms")
        guard hits > 0 else { return nil }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"

        var samples: [BatterySample] = []
        var latest: Metrics?
        var latestName = ""

        for (index, path) in recent.enumerated() {
            guard let metrics = parsed[index] else { continue }
            let name = (path as NSString).lastPathComponent
            let pieces = name.split(separator: "-")
            let key = pieces.count >= 4 ? "\(pieces[1])-\(pieces[2])-\(pieces[3])" : name
            let date = formatter.date(from: key) ?? Date()
            samples.append(BatterySample(id: Int(date.timeIntervalSince1970),
                                         date: date,
                                         nominalMah: metrics.nominalCapacity.map(Double.init),
                                         rawMaxMah: metrics.rawMaxCapacity.map(Double.init),
                                         healthPercent: metrics.healthPercent,
                                         cycleCount: metrics.cycleCount))
            latest = metrics
            latestName = name
        }

        guard let newest = latest else { return nil }

        var design = newest.designCapacity
        var inferred = false
        if design == nil {
            inferred = true
            if let nominal = newest.nominalCapacity, let percent = newest.healthPercent, percent > 10 {
                design = Int((Double(nominal) / (percent / 100)).rounded())
            } else {
                design = newest.maxFCC
            }
        }

        let reading = BatteryReading(
            sourceName: latestName,
            days: samples.count,
            cycleCount: newest.cycleCount,
            designCapacity: design,
            designInferred: inferred,
            nominalCapacity: newest.nominalCapacity,
            rawMaxCapacity: newest.rawMaxCapacity,
            systemHealthPercent: newest.healthPercent,
            maxFCC: newest.maxFCC,
            chemID: newest.chemID,
            weekMfd: newest.weekMfd,
            weightedRa: newest.weightedRa,
            raTable: newest.raTable,
            batterySerialChanged: newest.serialChanged,
            lifetimeUPOCount: newest.upoCount,
            safetyEventTotal: newest.safetyTotal ?? 0,
            avgTempC: newest.avgTempC,
            maxTempC: newest.maxTempC,
            minTempC: newest.minTempC,
            totalOperatingHours: newest.operatingHours,
            dailyMaxSoc: newest.dailyMaxSoc,
            dailyMinSoc: newest.dailyMinSoc,
            samples: samples,
            raw: newest.raw.keys.sorted().map { RawField(id: $0, value: newest.raw[$0] ?? "") }
        )
        log("电池：\(samples.count) 天 · 循环 \(newest.cycleCount ?? -1) · 满充 \(newest.nominalCapacity ?? -1) mAh")
        return reading
    }

    // MARK: - 单文件

    private static let needleCycle = Data("last_value_CycleCount".utf8)
    private static let needleNominal = Data("last_value_NominalChargeCapacity".utf8)
    private static let newline: UInt8 = 0x0A

    private static func extract(path: String) -> Metrics? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe) else {
            return nil
        }
        var metrics = Metrics()
        var cursor = data.startIndex

        while cursor < data.endIndex {
            let hit = data.range(of: needleCycle, in: cursor..<data.endIndex)
                ?? data.range(of: needleNominal, in: cursor..<data.endIndex)
            guard let range = hit else { break }

            var start = range.lowerBound
            while start > data.startIndex, data[data.index(before: start)] != newline {
                start = data.index(before: start)
            }
            var end = range.upperBound
            while end < data.endIndex, data[end] != newline {
                end = data.index(after: end)
            }
            cursor = end < data.endIndex ? data.index(after: end) : data.endIndex

            guard let object = try? JSONSerialization.jsonObject(with: data.subdata(in: start..<end)) as? [String: Any]
            else { continue }
            let payload = (object["message"] as? [String: Any]) ?? object

            func ints(_ keys: [String]) -> Int? {
                for key in keys { if let n = payload[key] as? NSNumber { return n.intValue } }
                return nil
            }
            func doubles(_ keys: [String]) -> Double? {
                for key in keys { if let n = payload[key] as? NSNumber { return n.doubleValue } }
                return nil
            }

            if let v = ints(["last_value_CycleCount"]) { metrics.cycleCount = v }
            if let v = ints(["last_value_DesignCapacity"]) { metrics.designCapacity = v }
            if let v = ints(["last_value_NominalChargeCapacity"]) { metrics.nominalCapacity = v }
            if let v = ints(["last_value_AppleRawMaxCapacity"]) { metrics.rawMaxCapacity = v }
            if let v = doubles(["last_value_MaximumCapacityPercent"]) { metrics.healthPercent = v }
            if let v = ints(["last_value_MaximumFCC"]) { metrics.maxFCC = v }
            if let v = ints(["last_value_ChemID", "ChemID"]) { metrics.chemID = v }
            if let v = ints(["last_value_WeekMfd"]) { metrics.weekMfd = v }
            if let v = ints(["last_value_WeightedRa"]) { metrics.weightedRa = v }
            if let v = ints(["last_value_BatterySerialChanged"]) { metrics.serialChanged = v }
            if let v = ints(["last_value_LifetimeUPOCount"]) { metrics.upoCount = v }
            if let v = ints(["last_value_TotalOperatingTime"]) { metrics.operatingHours = v }
            if let v = ints(["last_value_DailyMaxSoc"]) { metrics.dailyMaxSoc = v }
            if let v = ints(["last_value_DailyMinSoc"]) { metrics.dailyMinSoc = v }
            if let v = celsius(doubles(["last_value_AverageTemperature"])) { metrics.avgTempC = v }
            if let v = celsius(doubles(["last_value_MaximumTemperature", "last_value_MaximumPackTemperature"])) {
                metrics.maxTempC = v
            }
            if let v = celsius(doubles(["last_value_MinimumTemperature", "last_value_MinimumPackTemperature"])) {
                metrics.minTempC = v
            }

            var table: [RaPoint] = []
            for index in 1...15 {
                if let v = ints(["last_value_RaTable_\(index)"]) {
                    table.append(RaPoint(id: index, milliOhm: v))
                }
            }
            if !table.isEmpty { metrics.raTable = table }

            var safety = 0
            var safetySeen = false
            for index in 0...18 {
                if let v = ints(["last_value_SafetyEvent\(index)"]) {
                    safety += v
                    safetySeen = true
                }
            }
            if safetySeen { metrics.safetyTotal = safety }

            for (key, value) in payload where !(value is NSNull) {
                let clean = key.hasPrefix("last_value_") ? String(key.dropFirst("last_value_".count)) : key
                metrics.raw[clean] = "\(value)"
            }

            if metrics.cycleCount != nil && metrics.nominalCapacity != nil { break }
        }

        return metrics.isEmpty ? nil : metrics
    }

    /// 有的机型给 1/10 度、有的给 1/100 度。
    private static func celsius(_ raw: Double?) -> Double? {
        guard let value = raw else { return nil }
        if value > 2000 { return value / 100 }
        if value > 100 { return value / 10 }
        return value
    }
}
