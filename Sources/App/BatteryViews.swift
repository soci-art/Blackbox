import SwiftUI

// MARK: - 电池页

struct BatteryScreen: View {
    let reading: BatteryReading?
    @Binding var appearance: Appearance

    @State private var imported: BatteryReading?
    @State private var showImport = false

    private var active: BatteryReading? { imported ?? reading }

    var body: some View {
        ZStack(alignment: .top) {
            Skin.paper.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    importEntry
                    if let active, active.hasReading {
                        BatteryContent(reading: active)
                    } else {
                        empty
                    }
                    Spacer(minLength: 34)
                }
                .frame(maxWidth: Metric.maxWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Metric.margin)
                .padding(.top, 18)
                .padding(.bottom, 34)
            }
            .scrollIndicators(.hidden)
        }
        .sheet(isPresented: $showImport) {
            ImportView(purpose: .battery, onBattery: { reading in imported = reading })
                .preferredColorScheme(appearance.scheme)
        }
    }

    /// 电池也能从文件里读：sysdiagnose 包里带 Analytics，那套解析直接跑在上面。
    private var importEntry: some View {
        Button { showImport = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "doc.badge.plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Skin.ink)
                Text("导入 Analytics 文件读电池")
                    .font(Type.text(14, .medium))
                    .foregroundStyle(Skin.ink)
                Spacer(minLength: 4)
                Text(imported == nil ? "Analytics .ips" : "已导入")
                    .font(Type.mono(9.5))
                    .foregroundStyle(Skin.inkFaint)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Skin.inkFaint)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 14)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Skin.surface))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Skin.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.bottom, 18)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center) {
                Text("电池")
                    .font(Type.serif(32))
                    .foregroundStyle(Skin.ink)
                Spacer(minLength: 8)
                AppearanceButton(appearance: $appearance)
            }
            Text(subtitle)
                .font(Type.text(13))
                .foregroundStyle(Skin.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 20)
    }

    private var subtitle: String {
        guard let reading = active, reading.hasReading else {
            return "满充容量、循环、内阻——来自每天的 Analytics 日志"
        }
        var parts: [String] = ["\(reading.days) 天日志"]
        if let cycle = reading.cycleCount { parts.append("循环 \(cycle) 次") }
        if let ra = reading.weightedRa { parts.append("内阻 \(ra) mΩ") }
        return parts.joined(separator: " · ")
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("还没有电池数据")
                .font(Type.serif(19))
                .foregroundStyle(Skin.ink)
            Text("电池遥测在每天一份的 Analytics 日志里。去「App」页点一次「读取分析日志」，这里就会填上。")
                .font(Type.text(13))
                .foregroundStyle(Skin.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            Text("需要「设置 → 隐私与安全性 → 分析与改进 → 共享 iPhone 分析」至少开过一天。")
                .font(Type.text(12))
                .foregroundStyle(Skin.inkFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 40)
    }
}

// MARK: - 内容

private struct BatteryContent: View {
    let reading: BatteryReading

    private var retention: Double { (reading.retentionPercent ?? 0) / 100 }
    private var tone: Color { (reading.retentionPercent ?? 100) < 80 ? Skin.hang : Skin.ink }

    private struct Block: Identifiable {
        let id: String
        let rows: [(String, String)]
    }

    private var blocks: [Block] {
        [
            Block(id: "容量", rows: [
                ("真实保持", percent(reading.retentionPercent)),
                ("系统健康度", percent(reading.systemHealthPercent)),
                ("满充容量", mah(reading.nominalCapacity)),
                ("原始最大容量", mah(reading.rawMaxCapacity)),
                ("设计容量", mah(reading.designCapacity) + (reading.designInferred ? "（推算）" : "")),
                ("容量差", reading.capacityDelta.map { "\($0) mAh" } ?? "—"),
                ("历史峰值 FCC", mah(reading.maxFCC)),
            ]),
            Block(id: "电芯", rows: [
                ("循环次数", reading.cycleCount.map { "\($0) 次" } ?? "—"),
                ("电芯来源", reading.serialIsOriginal.map { $0 ? "原装" : "更换过" } ?? "—"),
                ("生产周", reading.manufactureWeek ?? "—"),
                ("化学体系 ID", reading.chemID.map(String.init) ?? "—"),
                ("加权内阻 Ra", reading.weightedRa.map { "\($0) mΩ" } ?? "—"),
                ("意外关机", reading.lifetimeUPOCount.map { "\($0) 次" } ?? "—"),
                ("安全事件", "\(reading.safetyEventTotal) 次"),
            ]),
            Block(id: "温度与运行", rows: [
                ("平均温度", reading.avgTempC.map { String(format: "%.1f ℃", $0) } ?? "—"),
                ("最高温度", reading.maxTempC.map { String(format: "%.1f ℃", $0) } ?? "—"),
                ("最低温度", reading.minTempC.map { String(format: "%.1f ℃", $0) } ?? "—"),
                ("累计运行", reading.totalOperatingHours.map { "\($0) 小时" } ?? "—"),
                ("每日 SOC 区间", socLine),
            ]),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BatteryCellBar(fraction: retention, tone: tone)
                .padding(.bottom, 12)

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(reading.retentionPercent.map { String(format: "%.1f", $0) } ?? "—")
                        .font(Type.serif(34, .semibold))
                        .foregroundStyle(tone)
                    Text("%")
                        .font(Type.serif(16, .medium))
                        .foregroundStyle(Skin.inkSoft)
                }
                Text("真实保持")
                    .font(Type.text(12))
                    .foregroundStyle(Skin.inkSoft)
                Spacer(minLength: 4)
                Text("满充 \(mah(reading.nominalCapacity))\n峰值 \(mah(max(reading.designCapacity ?? 0, reading.maxFCC ?? 0)))")
                    .font(Type.mono(10))
                    .foregroundStyle(Skin.inkFaint)
                    .multilineTextAlignment(.trailing)
            }
            .padding(.bottom, 18)

            ForEach(blocks) { block in
                section(block)
            }

            if !reading.raTable.isEmpty { raBlock }
            if reading.samples.count > 1 { trendBlock }
            if !reading.raw.isEmpty { rawBlock }
        }
    }

    private func section(_ block: Block) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(block.id)
                .font(Type.text(12, .semibold))
                .foregroundStyle(Skin.inkFaint)
                .padding(.top, 14)
                .padding(.bottom, 4)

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
                .padding(.top, 16)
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

    private var socLine: String {
        switch (reading.dailyMinSoc, reading.dailyMaxSoc) {
        case let (low?, high?): return "\(low)% — \(high)%"
        case let (nil, high?): return "最高 \(high)%"
        case let (low?, nil): return "最低 \(low)%"
        default: return "—"
        }
    }

    private func percent(_ value: Double?) -> String {
        value.map { String(format: "%.1f%%", $0) } ?? "—"
    }

    private func mah(_ value: Int?) -> String {
        value.map { "\($0) mAh" } ?? "—"
    }
}

// MARK: - 一格电池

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
