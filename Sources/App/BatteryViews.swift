import SwiftUI

// MARK: - 电池：主屏那一段

struct BatterySection: View {
    let reading: BatteryReading
    let open: () -> Void

    private var retention: Double { (reading.retentionPercent ?? 0) / 100 }
    private var tone: Color { (reading.retentionPercent ?? 100) < 80 ? Skin.hang : Skin.ink }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("电池")
                        .font(Type.text(13, .semibold))
                        .foregroundStyle(Skin.inkSoft)
                    Spacer()
                    Text("\(reading.days) 天日志")
                        .font(Type.mono(10))
                        .foregroundStyle(Skin.inkFaint)
                }
                .padding(.bottom, 12)

                if reading.hasReading {
                    BatteryCellBar(fraction: retention, tone: tone)
                        .padding(.bottom, 12)

                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(reading.retentionPercent.map { String(format: "%.1f", $0) } ?? "—")
                                .font(Type.serif(30, .semibold))
                                .foregroundStyle(tone)
                            Text("%")
                                .font(Type.serif(15, .medium))
                                .foregroundStyle(Skin.inkSoft)
                        }
                        Text("真实保持")
                            .font(Type.text(12))
                            .foregroundStyle(Skin.inkSoft)
                        Spacer(minLength: 4)
                        Text(capacityLine)
                            .font(Type.mono(10))
                            .foregroundStyle(Skin.inkFaint)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.bottom, 10)

                    Rectangle().fill(Skin.hairline).frame(height: 1)

                    VStack(spacing: 0) {
                        row("循环", reading.cycleCount.map { "\($0) 次" } ?? "—")
                        row("电芯内阻", reading.weightedRa.map { "\($0) mΩ" } ?? "—")
                        row("电芯", cellLine)
                        row("温度", temperatureLine)
                    }
                } else {
                    Text("这份日志里没有电池遥测。")
                        .font(Type.text(13))
                        .foregroundStyle(Skin.inkSoft)
                        .padding(.vertical, 6)
                }
            }
            .padding(.bottom, 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("电池，真实保持 \(reading.retentionPercent.map { String(format: "%.1f", $0) } ?? "未知") 百分比")
    }

    private var capacityLine: String {
        let nominal = reading.nominalCapacity.map { "\($0)" } ?? "—"
        let design = reading.designCapacity.map { "\($0)" } ?? "—"
        return "满充 \(nominal)\n设计 \(design) mAh"
    }

    private var cellLine: String {
        var parts: [String] = []
        if let original = reading.serialIsOriginal {
            parts.append(original ? "原装" : "更换过")
        }
        if let week = reading.manufactureWeek { parts.append(week) }
        if let upo = reading.lifetimeUPOCount { parts.append("意外关机 \(upo) 次") }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }

    private var temperatureLine: String {
        guard let average = reading.avgTempC else { return "—" }
        var text = String(format: "%.1f ℃ 平均", average)
        if let max = reading.maxTempC { text += String(format: " · 最高 %.1f", max) }
        return text
    }

    private func row(_ label: String, _ value: String) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label)
                    .font(Type.text(12.5))
                    .foregroundStyle(Skin.inkSoft)
                Spacer(minLength: 8)
                Text(value)
                    .font(Type.num(13, .medium))
                    .foregroundStyle(Skin.ink)
                    .multilineTextAlignment(.trailing)
            }
            .padding(.vertical, 9)
            Rectangle().fill(Skin.hairline.opacity(0.6)).frame(height: 1)
        }
    }
}

/// 一格电池：外壳一条细线，里面灌到保持率，80% 处有一道刻度。
struct BatteryCellBar: View {
    let fraction: Double
    var tone: Color = Skin.ink

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Skin.hairline, lineWidth: 1)

                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(tone)
                    .frame(width: max(6, (width - 8) * min(max(fraction, 0), 1)))
                    .padding(3.5)

                Rectangle()
                    .fill(Skin.inkFaint.opacity(0.9))
                    .frame(width: 1)
                    .offset(x: 3.5 + (width - 8) * 0.8)
            }
        }
        .frame(height: 30)
    }
}

// MARK: - 电池：详情

struct BatteryDetailView: View {
    let reading: BatteryReading

    @Environment(\.dismiss) private var dismiss

    private struct Block: Identifiable {
        let id: String
        let rows: [(String, String)]
    }

    private var sections: [Block] {
        var list: [Block] = []
        list.append(Block(id: "容量", rows: [
            ("真实保持", percent(reading.retentionPercent)),
            ("系统健康度", percent(reading.systemHealthPercent)),
            ("满充容量", mah(reading.nominalCapacity)),
            ("原始最大容量", mah(reading.rawMaxCapacity)),
            ("设计容量", mah(reading.designCapacity) + (reading.designInferred ? "（推算）" : "")),
            ("容量差", reading.capacityDelta.map { "\($0) mAh" } ?? "—"),
            ("历史峰值 FCC", mah(reading.maxFCC)),
            ("循环次数", reading.cycleCount.map { "\($0) 次" } ?? "—"),
        ]))
        list.append(Block(id: "电芯", rows: [
            ("电芯来源", reading.serialIsOriginal.map { $0 ? "原装" : "更换过" } ?? "—"),
            ("生产周", reading.manufactureWeek ?? "—"),
            ("化学体系 ID", reading.chemID.map(String.init) ?? "—"),
            ("加权内阻 Ra", reading.weightedRa.map { "\($0) mΩ" } ?? "—"),
            ("意外关机", reading.lifetimeUPOCount.map { "\($0) 次" } ?? "—"),
            ("安全事件", "\(reading.safetyEventTotal) 次"),
        ]))
        list.append(Block(id: "温度与运行", rows: [
            ("平均温度", reading.avgTempC.map { String(format: "%.1f ℃", $0) } ?? "—"),
            ("最高温度", reading.maxTempC.map { String(format: "%.1f ℃", $0) } ?? "—"),
            ("最低温度", reading.minTempC.map { String(format: "%.1f ℃", $0) } ?? "—"),
            ("累计运行", reading.totalOperatingHours.map { "\($0) 小时" } ?? "—"),
            ("每日 SOC 区间", socLine),
        ]))
        return list
    }

    private var socLine: String {
        switch (reading.dailyMinSoc, reading.dailyMaxSoc) {
        case let (low?, high?): return "\(low)% — \(high)%"
        case let (nil, high?): return "最高 \(high)%"
        case let (low?, nil): return "最低 \(low)%"
        default: return "—"
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Skin.paper.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    ForEach(sections) { section in
                        block(section)
                    }
                    if !reading.raTable.isEmpty { raBlock }
                    if reading.samples.count > 1 { trendBlock }
                    if !reading.raw.isEmpty { rawBlock }
                    Spacer(minLength: 40)
                }
                .frame(maxWidth: Metric.maxWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Metric.margin)
                .padding(.top, 24)
            }
            .scrollIndicators(.hidden)

            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Skin.inkSoft)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Skin.wash))
                }
                .buttonStyle(TouchButtonStyle())
                .padding(.trailing, Metric.margin)
                .padding(.top, 14)
                .accessibilityLabel("关闭")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("电池")
                .font(Type.serif(27))
                .foregroundStyle(Skin.ink)
            Text(reading.sourceName)
                .font(Type.mono(9.5))
                .foregroundStyle(Skin.inkFaint)
                .lineLimit(1)
                .truncationMode(.middle)

            BatteryCellBar(fraction: (reading.retentionPercent ?? 0) / 100,
                           tone: (reading.retentionPercent ?? 100) < 80 ? Skin.hang : Skin.ink)
                .padding(.top, 10)
                .padding(.bottom, 4)

            Text("满充 \(mah(reading.nominalCapacity)) ÷ 峰值 \(mah(max(reading.designCapacity ?? 0, reading.maxFCC ?? 0)))")
                .font(Type.mono(10))
                .foregroundStyle(Skin.inkFaint)
        }
        .padding(.bottom, 20)
    }

    private func block(_ block: Block) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(block.id)
                .font(Type.text(12, .semibold))
                .foregroundStyle(Skin.inkFaint)
                .padding(.top, 14)
                .padding(.bottom, 6)

            ForEach(Array(block.rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(row.0)
                        .font(Type.text(13))
                        .foregroundStyle(Skin.inkSoft)
                    Spacer(minLength: 8)
                    Text(row.1)
                        .font(Type.num(13, .medium))
                        .foregroundStyle(Skin.ink)
                }
                .padding(.vertical, 9)
                Rectangle().fill(Skin.hairline.opacity(0.6)).frame(height: 1)
            }
        }
    }

    private var raBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("内阻表 Ra")
                .font(Type.text(12, .semibold))
                .foregroundStyle(Skin.inkFaint)
                .padding(.top, 14)
                .padding(.bottom, 8)

            let peak = max(reading.raTable.map(\.milliOhm).max() ?? 1, 1)
            ForEach(reading.raTable) { point in
                HStack(spacing: 10) {
                    Text("\(point.id)")
                        .font(Type.mono(9.5))
                        .foregroundStyle(Skin.inkFaint)
                        .frame(width: 16, alignment: .trailing)
                    GeometryReader { geometry in
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(Skin.jetsam.opacity(0.85))
                            .frame(width: max(2, geometry.size.width * CGFloat(point.milliOhm) / CGFloat(peak)))
                    }
                    .frame(height: 6)
                    Text("\(point.milliOhm)")
                        .font(Type.num(10))
                        .foregroundStyle(Skin.inkSoft)
                        .frame(width: 34, alignment: .trailing)
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var trendBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("每日满充容量")
                .font(Type.text(12, .semibold))
                .foregroundStyle(Skin.inkFaint)
                .padding(.top, 18)

            let values = reading.samples.compactMap(\.nominalMah)
            let low = values.min() ?? 0
            let high = values.max() ?? 1
            let span = max(high - low, 1)

            HStack(alignment: .bottom, spacing: 2) {
                ForEach(reading.samples) { sample in
                    let value = sample.nominalMah ?? low
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(Skin.ink.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .frame(height: max(2, 44 * CGFloat(value - low) / CGFloat(span)))
                }
            }
            .frame(height: 44, alignment: .bottom)

            HStack {
                Text(Clock.mono.string(from: reading.samples.first?.date ?? Date()))
                Spacer()
                Text(Clock.mono.string(from: reading.samples.last?.date ?? Date()))
            }
            .font(Type.mono(9.5))
            .foregroundStyle(Skin.inkFaint)

            Text("区间 \(Int(low))—\(Int(high)) mAh")
                .font(Type.mono(9.5))
                .foregroundStyle(Skin.inkFaint)
        }
    }

    private var rawBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("原始字段 · \(reading.raw.count)")
                .font(Type.text(12, .semibold))
                .foregroundStyle(Skin.inkFaint)
                .padding(.top, 20)
                .padding(.bottom, 4)

            ForEach(reading.raw) { item in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(item.id)
                        .font(Type.mono(9.5))
                        .foregroundStyle(Skin.inkSoft)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 6)
                    Text(item.value)
                        .font(Type.mono(9.5))
                        .foregroundStyle(Skin.inkFaint)
                        .lineLimit(1)
                }
            }
        }
    }

    private func percent(_ value: Double?) -> String {
        value.map { String(format: "%.1f%%", $0) } ?? "—"
    }

    private func mah(_ value: Int?) -> String {
        value.map { "\($0) mAh" } ?? "—"
    }
}
