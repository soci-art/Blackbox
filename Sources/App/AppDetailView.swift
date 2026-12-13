import SwiftUI

struct AppDetailView: View {
    let app: AppSummary
    let events: [LogEvent]

    @Environment(\.dismiss) private var dismiss
    @State private var showGlossary = false

    private struct Day: Identifiable {
        let id: Int
        let date: Date
        var events: [LogEvent]
    }

    private var days: [Day] {
        let calendar = Calendar.current
        var order: [Int] = []
        var byKey: [Int: Day] = [:]
        for event in events {
            let date = event.date ?? Date.distantPast
            let key = Int(calendar.startOfDay(for: date).timeIntervalSince1970)
            if byKey[key] == nil {
                byKey[key] = Day(id: key, date: date, events: [])
                order.append(key)
            }
            byKey[key]?.events.append(event)
        }
        return order.compactMap { byKey[$0] }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Skin.paper.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if days.isEmpty {
                        Text("这个 app 没有可展开的记录")
                            .font(Type.text(13))
                            .foregroundStyle(Skin.inkSoft)
                            .padding(.top, 22)
                    }
                    ForEach(days) { day in
                        section(day)
                    }
                    Spacer(minLength: 34)
                }
                .frame(maxWidth: Metric.maxWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Metric.margin)
                .padding(.top, 24)
            }
            .scrollIndicators(.hidden)

            HStack(spacing: 8) {
                Spacer()
                Button { showGlossary = true } label: {
                    Image(systemName: "info")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Skin.inkSoft)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Skin.wash))
                }
                .buttonStyle(TouchButtonStyle())
                .accessibilityLabel("编号说明")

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
        .sheet(isPresented: $showGlossary) { GlossaryView() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(app.name)
                .font(Type.serif(27))
                .foregroundStyle(Skin.ink)
                .padding(.trailing, 44)
                .fixedSize(horizontal: false, vertical: true)

            Text(app.bundleID ?? "无 bundle id")
                .font(Type.mono(10.5))
                .foregroundStyle(Skin.inkFaint)
                .lineLimit(1)
                .truncationMode(.middle)

            KindStrip(counts: app.counts)
                .frame(height: 4)
                .padding(.top, 6)

            HStack(spacing: 14) {
                ForEach([LogKind.crash, .jetsam, .hang], id: \.self) { kind in
                    let count = app.counts[kind] ?? 0
                    HStack(spacing: 5) {
                        ToneDot(kind: kind, size: 5)
                        Text("\(kind.title) \(count)")
                            .font(Type.num(12))
                            .foregroundStyle(count > 0 ? Skin.inkSoft : Skin.inkFaint.opacity(0.7))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 4)
        }
        .padding(.bottom, 22)
    }

    private func section(_ day: Day) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(Clock.mono.string(from: day.date))
                    .font(Type.mono(11, .medium))
                    .foregroundStyle(Skin.inkSoft)
                Text(Clock.dayLong.string(from: day.date))
                    .font(Type.mono(9.5))
                    .foregroundStyle(Skin.inkFaint)
                Spacer()
                Text("\(day.events.count)")
                    .font(Type.num(10))
                    .foregroundStyle(Skin.inkFaint)
            }
            .padding(.top, 14)
            .padding(.bottom, 4)

            Rectangle().fill(Skin.hairline).frame(height: 1)

            ForEach(day.events) { event in
                row(event)
                Rectangle().fill(Skin.hairline.opacity(0.55)).frame(height: 1)
            }
        }
    }

    private func row(_ event: LogEvent) -> some View {
        let meaning = LogCode.meaning(bugType: event.bugType,
                                      exceptionType: event.exceptionType,
                                      signalName: event.signalName,
                                      terminationNamespace: event.termination)
        return HStack(alignment: .top, spacing: 10) {
            ToneDot(kind: event.kind, size: 7)
                .padding(.top, 6)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(event.kind.title)
                        .font(Type.text(14.5, .semibold))
                        .foregroundStyle(Skin.ink)
                    Text(event.bugType)
                        .font(Type.mono(9.5))
                        .foregroundStyle(Skin.inkFaint)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Skin.wash))
                }
                if let meaning {
                    Text(meaning)
                        .font(Type.text(12))
                        .foregroundStyle(Skin.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !event.detail.isEmpty {
                    Text(event.detail)
                        .font(Type.text(11.5))
                        .foregroundStyle(Skin.inkFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(event.fileName)
                    .font(Type.mono(9.5))
                    .foregroundStyle(Skin.inkFaint)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 6)

            if let date = event.date {
                Text(Self.time.string(from: date))
                    .font(Type.mono(10))
                    .foregroundStyle(Skin.inkFaint)
            }
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f
    }()
}
