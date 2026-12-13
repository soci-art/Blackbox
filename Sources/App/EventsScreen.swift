import SwiftUI

// MARK: - 事件页
//
// 一层是汇总：总共多少、都是哪几类、集中在哪几天。
// 点某一天进二级页，才是那一天的逐条事件；再点一条，看到它来自哪份原始文件。

struct EventsScreen: View {
    @ObservedObject var lab: Lab
    @Binding var appearance: Appearance

    @State private var kind: LogKind?
    @State private var openedDay: EventDay?

    private var events: [LogEvent] {
        guard let kind else { return lab.report.events }
        return lab.report.events.filter { $0.kind == kind }
    }

    private var days: [EventDay] {
        let calendar = Calendar.current
        var order: [Int] = []
        var byKey: [Int: EventDay] = [:]
        for event in events {
            let date = event.date ?? Date.distantPast
            let key = Int(calendar.startOfDay(for: date).timeIntervalSince1970)
            if byKey[key] == nil {
                byKey[key] = EventDay(id: key, date: date, events: [])
                order.append(key)
            }
            byKey[key]?.events.append(event)
        }
        return order.compactMap { byKey[$0] }
    }

    private var kinds: [LogKind] {
        LogKind.allCases.filter { $0 == .crash || $0 == .jetsam || $0 == .hang
            || lab.report.count(for: $0) > 0 }
    }

    private var totalCounts: [LogKind: Int] {
        var counts: [LogKind: Int] = [:]
        for event in events { counts[event.kind, default: 0] += 1 }
        return counts
    }

    var body: some View {
        ZStack(alignment: .top) {
            Skin.paper.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if lab.report.events.isEmpty {
                        empty
                    } else {
                        summary
                        chips
                        dayList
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
        .sheet(item: $openedDay) { day in
            EventDayView(day: day, lab: lab)
                .preferredColorScheme(appearance.scheme)
        }
    }

    // MARK: 标题

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center) {
                Text("事件")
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
        .padding(.bottom, 18)
    }

    private var subtitle: String {
        guard !lab.report.events.isEmpty else {
            return "从文件里读出来的每一条：崩溃、内存不足、卡死"
        }
        var parts: [String] = []
        if let span = Clock.span(lab.report.oldest, lab.report.newest) { parts.append(span) }
        parts.append("\(lab.report.apps.count) 个 app")
        if lab.report.filesFailed > 0 { parts.append("\(lab.report.filesFailed) 份文件没解析出事件") }
        return parts.joined(separator: " · ")
    }

    // MARK: 汇总

    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(events.count)")
                    .font(Type.serif(34, .semibold))
                    .foregroundStyle(Skin.ink)
                    .contentTransition(.numericText())
                Text(kind == nil ? "条事件" : "条\(kind?.title ?? "")")
                    .font(Type.text(13))
                    .foregroundStyle(Skin.inkSoft)
                Spacer(minLength: 4)
                Text("\(days.count) 天")
                    .font(Type.mono(10))
                    .foregroundStyle(Skin.inkFaint)
            }

            KindStrip(counts: totalCounts)
                .frame(height: 4)

            HStack(spacing: 14) {
                ForEach(kinds, id: \.self) { item in
                    let count = totalCounts[item] ?? 0
                    HStack(spacing: 5) {
                        ToneDot(kind: item, size: 5)
                        Text("\(item.title) \(count)")
                            .font(Type.num(12))
                            .foregroundStyle(count > 0 ? Skin.inkSoft : Skin.inkFaint.opacity(0.7))
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.bottom, 18)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("还没有事件")
                .font(Type.serif(19))
                .foregroundStyle(Skin.ink)
            Text("去「App」页点一次「读取分析日志」。读出来的每一条事故会按天汇总在这里，点进去看当天的明细。")
                .font(Type.text(13))
                .foregroundStyle(Skin.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 40)
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip(nil, "全部", lab.report.events.count)
                ForEach(kinds, id: \.self) { item in
                    chip(item, item.title, lab.report.count(for: item))
                }
            }
            .padding(.horizontal, Metric.margin)
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -Metric.margin)
        .padding(.bottom, 16)
    }

    private func chip(_ value: LogKind?, _ text: String, _ total: Int) -> some View {
        let active = kind == value
        return Button {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                kind = (kind == value) ? nil : value
            }
        } label: {
            HStack(spacing: 6) {
                if let value { ToneDot(kind: value, size: 5) }
                Text(text).font(Type.text(13, .medium))
                Text("\(total)").font(Type.num(12)).opacity(0.6)
            }
            .foregroundStyle(active ? Skin.paper : Skin.inkSoft)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(active ? Skin.ink : Skin.wash))
        }
        .buttonStyle(TouchButtonStyle())
    }

    // MARK: 日期列表

    private var dayList: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(days) { day in
                Button { openedDay = day } label: { dayRow(day) }
                    .buttonStyle(TouchButtonStyle())
            }
        }
    }

    private func dayRow(_ day: EventDay) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Clock.mono.string(from: day.date))
                    .font(Type.mono(13, .medium))
                    .foregroundStyle(Skin.ink)
                Text(Clock.weekday.string(from: day.date))
                    .font(Type.text(12))
                    .foregroundStyle(Skin.inkFaint)
                Spacer(minLength: 4)
                Text("\(day.events.count)")
                    .font(Type.num(15, .semibold))
                    .foregroundStyle(Skin.ink)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Skin.inkFaint)
            }
            KindStrip(counts: day.counts)
                .padding(.top, 2)
        }
        .padding(.vertical, 13)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle().fill(Skin.hairline.opacity(0.6)).frame(height: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(Clock.mono.string(from: day.date))，\(day.events.count) 条事件")
    }
}

// MARK: - 一天的汇总

struct EventDay: Identifiable {
    let id: Int
    let date: Date
    var events: [LogEvent]

    var counts: [LogKind: Int] {
        var result: [LogKind: Int] = [:]
        for event in events { result[event.kind, default: 0] += 1 }
        return result
    }
}

// MARK: - 二级页：当天的事件

struct EventDayView: View {
    let day: EventDay
    @ObservedObject var lab: Lab

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Skin.paper.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(day.events) { event in
                                NavigationLink {
                                    FileDetailView(file: file(for: event), pushed: true)
                                } label: {
                                    row(event)
                                }
                                .buttonStyle(TouchButtonStyle())
                            }
                        }
                        Spacer(minLength: 34)
                    }
                    .frame(maxWidth: Metric.maxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, Metric.margin)
                    .padding(.top, 24)
                    .padding(.bottom, 34)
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
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Clock.mono.string(from: day.date))
                .font(Type.serif(26))
                .foregroundStyle(Skin.ink)
            Text("\(Clock.weekday.string(from: day.date)) · \(day.events.count) 条事件")
                .font(Type.text(12))
                .foregroundStyle(Skin.inkFaint)
            KindStrip(counts: day.counts)
                .frame(height: 4)
                .padding(.top, 4)
            HStack(spacing: 14) {
                ForEach([LogKind.crash, .jetsam, .hang], id: \.self) { item in
                    let count = day.counts[item] ?? 0
                    if count > 0 {
                        HStack(spacing: 5) {
                            ToneDot(kind: item, size: 5)
                            Text("\(item.title) \(count)")
                                .font(Type.num(12))
                                .foregroundStyle(Skin.inkSoft)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.bottom, 16)
    }

    private func file(for event: LogEvent) -> LogFile {
        lab.report.files.first { $0.name == event.fileName }
            ?? LogFile(id: event.fileName, name: event.fileName, folder: "", kind: event.kind,
                       label: event.kind.title, date: event.date, size: event.fileSize,
                       process: event.process, bugType: event.bugType, parsed: true)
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
                    Text(event.process)
                        .font(Type.text(14.5, .semibold))
                        .foregroundStyle(Skin.ink)
                        .lineLimit(1)
                    Text(event.bugType)
                        .font(Type.mono(9))
                        .foregroundStyle(Skin.inkFaint)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Skin.wash))
                    Spacer(minLength: 0)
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
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle().fill(Skin.hairline.opacity(0.55)).frame(height: 1)
        }
        .accessibilityElement(children: .combine)
    }

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f
    }()
}
