import SwiftUI

@MainActor
final class Lab: ObservableObject {
    @Published private(set) var report = LogReport()
    @Published private(set) var running = false
    @Published private(set) var progress = ""

    func scan() {
        guard !running else { return }
        running = true
        progress = "取得读取权限…"
        let started = Date()
        DispatchQueue.global(qos: .userInitiated).async {
            let result = LogScanner.scan { line in
                DispatchQueue.main.async { self.progress = line }
            }
            DispatchQueue.main.async {
                self.report = result
                self.running = false
                let seconds = String(format: "%.1f", Date().timeIntervalSince(started))
                self.progress = result.error ?? "完成 · \(result.events.count) 条事件 · \(seconds)s"
            }
        }
    }
}

struct ContentView: View {
    @StateObject private var lab = Lab()
    @State private var selected: AppSummary?

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        header
                        actionCard
                        if !lab.report.events.isEmpty {
                            metrics
                            appList
                            footer
                        }
                        logCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.hidden)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $selected) { app in
                AppDetailView(app: app,
                              events: lab.report.events.filter { $0.groupKey == app.id })
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("LOGLAB")
                    .font(Theme.mono(10, .medium)).tracking(4)
                    .foregroundStyle(Theme.signal)
                Text("分析日志体检")
                    .font(.system(size: 27, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text("崩溃 · 内存不足 · 卡死，按 app 归类")
                    .font(Theme.mono(10))
                    .foregroundStyle(Theme.dim)
            }
            Spacer(minLength: 4)
            Text(lab.running ? "读取中" : (lab.report.events.isEmpty ? "待机" : "已读取"))
                .font(Theme.mono(10))
                .foregroundStyle(lab.running ? Theme.caution : Theme.dim)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.06)))
        }
    }

    private var actionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(lab.progress.isEmpty ? "点一次，读出「设置 → 隐私与安全性 → 分析与改进」里的全部文件" : lab.progress)
                .font(Theme.mono(11))
                .foregroundStyle(lab.report.error == nil ? Theme.dim : Theme.refused)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                lab.scan()
            } label: {
                HStack {
                    Image(systemName: lab.running ? "hourglass" : "waveform.path.ecg")
                    Text(lab.running ? "读取中…" : "开始扫描")
                        .font(Theme.mono(12, .medium))
                }
                .foregroundStyle(Theme.signal)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.signal.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .disabled(lab.running)
        }
        .padding(14)
        .background(card)
    }

    private var metrics: some View {
        HStack(spacing: 10) {
            metric("文件", "\(lab.report.filesParsed)", Theme.text)
            metric("崩溃", "\(lab.report.crashCount)", Theme.refused)
            metric("内存", "\(lab.report.jetsamCount)", Theme.memory)
            metric("卡死", "\(lab.report.hangCount)", Theme.caution)
        }
    }

    private func metric(_ title: String, _ value: String, _ tone: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(Theme.mono(9)).foregroundStyle(Theme.dim)
            Text(value).font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(tone)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 11).padding(.horizontal, 12)
        .background(card)
    }

    private var appList: some View {
        VStack(spacing: 0) {
            ForEach(Array(lab.report.apps.enumerated()), id: \.element.id) { index, app in
                Button { selected = app } label: { appRow(app) }
                    .buttonStyle(.plain)
                if index < lab.report.apps.count - 1 {
                    Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 46)
                }
            }
        }
        .background(card)
    }

    private func appRow(_ app: AppSummary) -> some View {
        HStack(spacing: 11) {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(dominant(app).opacity(0.16))
                .frame(width: 32, height: 32)
                .overlay(Image(systemName: dominant(app).symbol)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.tone(for: dominant(app))))
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.text).lineLimit(1)
                Text(app.breakdown).font(Theme.mono(10))
                    .foregroundStyle(Theme.dim)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 3) {
                Text("\(app.total)").font(Theme.mono(13, .medium))
                    .foregroundStyle(Theme.text)
                if let date = app.lastSeen {
                    Text(Self.day.string(from: date)).font(Theme.mono(9))
                        .foregroundStyle(Theme.dim)
                }
            }
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.dim.opacity(0.5))
        }
        .padding(.vertical, 10).padding(.horizontal, 12)
        .contentShape(Rectangle())
    }

    private func dominant(_ app: AppSummary) -> LogKind {
        if app.crashes >= app.jetsams && app.crashes >= app.hangs && app.crashes > 0 { return .crash }
        if app.jetsams >= app.hangs && app.jetsams > 0 { return .jetsam }
        if app.hangs > 0 { return .hang }
        return .other
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let oldest = lab.report.oldest, let newest = lab.report.newest {
                Text("时间跨度 \(Self.day.string(from: oldest)) → \(Self.day.string(from: newest))")
            }
            Text("只读：不修改、不删除任何系统文件 · hotd0g 提供读取权限")
        }
        .font(Theme.mono(9))
        .foregroundStyle(Theme.dim.opacity(0.75))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("过程").font(Theme.mono(9, .medium)).tracking(1.2).foregroundStyle(Theme.dim)
            ForEach(Array(lab.report.log.suffix(12).enumerated()), id: \.offset) { _, line in
                Text(line).font(Theme.mono(9.5))
                    .foregroundStyle(Theme.dim.opacity(0.9))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card)
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card)
    }

    private static let day: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd"
        return formatter
    }()
}

struct AppDetailView: View {
    let app: AppSummary
    let events: [LogEvent]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(events) { event in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Image(systemName: event.kind.symbol)
                                    .foregroundStyle(Theme.tone(for: event.kind))
                                Text(event.headline)
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                                if let date = event.date {
                                    Text(Self.stamp.string(from: date))
                                        .font(Theme.mono(9)).foregroundStyle(Theme.dim)
                                }
                            }
                            if !event.detail.isEmpty {
                                Text(event.detail).font(Theme.mono(10))
                                    .foregroundStyle(Theme.dim)
                            }
                            Text(event.fileName).font(Theme.mono(9))
                                .foregroundStyle(Theme.dim.opacity(0.6))
                        }
                        .padding(.vertical, 3)
                    }
                } header: {
                    Text("\(events.count) 条事件")
                }
            }
            .navigationTitle(app.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter
    }()
}
