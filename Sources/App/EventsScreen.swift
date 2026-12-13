import SwiftUI

// MARK: - 事件页
//
// 文件是证据，事件是读出来的结论。这一页把每份文件里的事件摊平成一条时间线，
// 不先选 app，也不先选文件。

struct EventsScreen: View {
    @ObservedObject var lab: Lab
    @Binding var appearance: Appearance

    @State private var kind: LogKind?
    @State private var picked: LogFile?

    private var events: [LogEvent] {
        guard let kind else { return lab.report.events }
        return lab.report.events.filter { $0.kind == kind }
    }

    private var kinds: [LogKind] {
        LogKind.allCases.filter { $0 == .crash || $0 == .jetsam || $0 == .hang
            || lab.report.count(for: $0) > 0 }
    }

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
                    if lab.report.events.isEmpty {
                        empty
                    } else {
                        chips
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(days) { day in
                                section(day)
                            }
                        }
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
        .sheet(item: $picked) { file in
            FileDetailView(file: file)
                .preferredColorScheme(appearance.scheme)
        }
    }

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
        .padding(.bottom, 16)
    }

    private var subtitle: String {
        guard !lab.report.events.isEmpty else {
            return "从文件里读出来的每一条：崩溃、内存不足、卡死"
        }
        var parts = ["\(lab.report.events.count) 条事件"]
        if let span = Clock.span(lab.report.oldest, lab.report.newest) { parts.append(span) }
        let failed = lab.report.filesFailed
        if failed > 0 { parts.append("\(failed) 份文件没解析出事件") }
        return parts.joined(separator: " · ")
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("还没有事件")
                .font(Type.serif(19))
                .foregroundStyle(Skin.ink)
            Text("去「App」页点一次「读取分析日志」。读出来的每一条事故会按天排在这里，点开能看到它来自哪一份文件。")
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
        .padding(.bottom, 14)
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
                Button { picked = file(for: event) } label: { row(event) }
                    .buttonStyle(TouchButtonStyle())
            }
        }
    }

    /// 事件没有保存完整路径，用文件名回到文件清单里找那条记录。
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
                    Text(event.kind.title)
                        .font(Type.text(11.5, .medium))
                        .foregroundStyle(Skin.inkSoft)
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
