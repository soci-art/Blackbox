import Foundation

// MARK: - 电池
//
// 数据来自 `Logs/CrashReporter/Analytics-YYYY-MM-DD-*.ips`：每一天一份，
// 里面是 JSON 行，`message` 里带 `last_value_*` 那一批 gas gauge 遥测。
// 取法与 huami1314/BattLab 一致（GPL-3.0）。

struct BatterySample: Identifiable, Sendable {
    let id: Int              // 以日期为键
    let date: Date
    let nominalMah: Double?
    let rawMaxMah: Double?
    let healthPercent: Double?
    let cycleCount: Int?
}

struct RawField: Identifiable, Sendable {
    let id: String
    let value: String
}

struct RaPoint: Identifiable, Sendable {
    let id: Int              // 1...15
    let milliOhm: Int
}

struct BatteryReading: Sendable {
    let sourceName: String
    let days: Int

    // 容量
    let cycleCount: Int?
    let designCapacity: Int?
    let designInferred: Bool
    let nominalCapacity: Int?
    let rawMaxCapacity: Int?
    let systemHealthPercent: Double?
    let maxFCC: Int?

    // 电芯
    let chemID: Int?
    let weekMfd: Int?
    let weightedRa: Int?
    let raTable: [RaPoint]
    let batterySerialChanged: Int?
    let lifetimeUPOCount: Int?
    let safetyEventTotal: Int

    // 温度与运行
    let avgTempC: Double?
    let maxTempC: Double?
    let minTempC: Double?
    let totalOperatingHours: Int?
    let dailyMaxSoc: Int?
    let dailyMinSoc: Int?

    let samples: [BatterySample]
    let raw: [RawField]

    /// 当前满充 ÷ 这块电芯自己的历史峰值，永远 ≤ 100%。
    var retentionPercent: Double? {
        guard let nominal = nominalCapacity else { return nil }
        let baseline = max(designCapacity ?? 0, maxFCC ?? 0)
        guard baseline > 0 else { return nil }
        return min(100, Double(nominal) / Double(baseline) * 100)
    }

    var capacityDelta: Int? {
        guard let nominal = nominalCapacity, let design = designCapacity else { return nil }
        return nominal - design
    }

    /// TI gas gauge 的 `WeekMfd`：632 → 2026 年第 32 周。
    var manufactureWeek: String? {
        guard let code = weekMfd, code > 0 else { return nil }
        let digit = code / 100
        let week = code % 100
        return "\(digit < 10 ? 2020 + digit : 2000 + digit) 年第 \(week) 周"
    }

    var serialIsOriginal: Bool? {
        guard let changed = batterySerialChanged else { return nil }
        return changed == 0
    }

    var hasReading: Bool { cycleCount != nil || nominalCapacity != nil }
}
