import SwiftUI

// MARK: - 时间

enum Clock {
    static let mono = formatter("MM-dd")
    static let stamp = formatter("MM-dd HH:mm")
    static let dayLong = formatter("yyyy 年 M 月 d 日")
    static let weekday = formatter("EEEE")

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = format
        return f
    }

    /// 「今天 / 昨天 / 3 天前 / 05-12」——列表右侧那一列，短。
    static func ago(_ date: Date) -> String {
        let days = Calendar.current.dateComponents([.day],
                                                  from: Calendar.current.startOfDay(for: date),
                                                  to: Calendar.current.startOfDay(for: Date())).day ?? 0
        if days <= 0 { return "今天" }
        if days == 1 { return "昨天" }
        if days < 7 { return "\(days) 天前" }
        return mono.string(from: date)
    }

    static func span(_ oldest: Date?, _ newest: Date?) -> String? {
        guard let oldest, let newest else { return nil }
        return "\(mono.string(from: oldest)) — \(mono.string(from: newest))"
    }
}

// MARK: - 时间带
//
// 一天一根竖条，底段是崩溃、中间是内存、顶上是卡死。这张图是整页的标题，
// 不是四个数字方块。

struct DayBucket: Identifiable {
    let id: Int
    let date: Date
    var counts: [LogKind: Int] = [:]

    var total: Int { counts.values.reduce(0, +) }
}

enum Tape {
    static func buckets(_ events: [LogEvent], days: Int = 14) -> [DayBucket] {
        let calendar = Calendar.current
        let anchor = events.compactMap(\.date).max() ?? Date()
        let end = calendar.startOfDay(for: anchor)
        var buckets: [DayBucket] = []
        for offset in stride(from: days - 1, through: 0, by: -1) {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: end) else { continue }
            buckets.append(DayBucket(id: Int(day.timeIntervalSince1970), date: day))
        }
        var index: [Int: Int] = [:]
        for (i, bucket) in buckets.enumerated() { index[bucket.id] = i }
        for event in events {
            guard let date = event.date else { continue }
            let key = Int(calendar.startOfDay(for: date).timeIntervalSince1970)
            guard let i = index[key] else { continue }
            buckets[i].counts[event.kind, default: 0] += 1
        }
        return buckets
    }
}

struct TapeChart: View {
    let buckets: [DayBucket]
    var height: CGFloat = 56
    @State private var revealed = false

    private var peak: Int { max(buckets.map(\.total).max() ?? 0, 1) }

    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(buckets.enumerated()), id: \.element.id) { index, bucket in
                bar(bucket)
                    .frame(maxWidth: .infinity)
                    .animation(.spring(response: 0.55, dampingFraction: 0.84)
                        .delay(Double(index) * 0.018), value: revealed)
            }
        }
        .frame(height: height, alignment: .bottom)
        .onAppear {
            revealed = false
            DispatchQueue.main.async { revealed = true }
        }
    }

    private func bar(_ bucket: DayBucket) -> some View {
        let ratio = revealed ? CGFloat(bucket.total) / CGFloat(peak) : 0
        let full = bucket.total == 0 ? 3 : max(7, height * ratio)
        let order: [LogKind] = [.hang, .jetsam, .crash, .other]

        return VStack(spacing: 1.5) {
            ForEach(order, id: \.self) { kind in
                if let count = bucket.counts[kind], count > 0, bucket.total > 0 {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(Skin.tone(kind))
                        .frame(height: max(2, (full - 4.5) * CGFloat(count) / CGFloat(bucket.total)))
                }
            }
        }
        .frame(height: full, alignment: .bottom)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .background(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(bucket.total == 0 ? Skin.hairline : Color.clear)
                .frame(height: full)
        }
    }
}

// MARK: - 按类型的比例条
//
// 每行 app 下面那根 3pt 的条，宽度就是各类事件的比例。它同时充当分隔线，
// 所以列表里没有一条装饰性的横线。

struct KindStrip: View {
    let counts: [LogKind: Int]

    var body: some View {
        let present = LogKind.allCases.filter { (counts[$0] ?? 0) > 0 }
        let total = max(counts.values.reduce(0, +), 1)
        GeometryReader { geometry in
            let gaps = CGFloat(max(present.count - 1, 0))
            let usable = max(geometry.size.width - gaps, 1)
            HStack(spacing: 1) {
                ForEach(present, id: \.self) { kind in
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(Skin.tone(kind))
                        .frame(width: max(3, usable * CGFloat(counts[kind] ?? 0) / CGFloat(total)))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

// MARK: - 小部件

struct ToneDot: View {
    let kind: LogKind
    var size: CGFloat = 6

    var body: some View {
        Circle()
            .fill(Skin.tone(kind))
            .frame(width: size, height: size)
    }
}

struct TouchButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - 顶部的小圆钮

struct CircleIconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Skin.inkSoft)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Skin.wash))
                .contentShape(Circle())
        }
        .buttonStyle(TouchButtonStyle())
        .accessibilityLabel(label)
    }
}

struct AppearanceButton: View {
    @Binding var appearance: Appearance

    var body: some View {
        Menu {
            Picker("外观", selection: $appearance) {
                ForEach(Appearance.allCases) { option in
                    Label(option.label, systemImage: option.symbol).tag(option)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: appearance.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Skin.inkSoft)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Skin.wash))
                .contentShape(Circle())
        }
        .accessibilityLabel("外观")
    }
}
