import SwiftUI

// MARK: - 状态

@MainActor
final class Lab: ObservableObject {
    @Published private(set) var report = LogReport()
    @Published private(set) var running = false
    @Published private(set) var step = ""

    var hasRun: Bool { !report.log.isEmpty || report.error != nil || report.battery != nil }

    func scan() {
        guard !running else { return }
        running = true
        step = "正在取得读取权限"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = LogScanner.scan { line in
                DispatchQueue.main.async { self.step = line }
            }
            DispatchQueue.main.async {
                self.report = result
                self.running = false
                self.step = ""
            }
        }
    }
}

// MARK: - 主屏

struct ContentView: View {
    @StateObject private var lab = Lab()
    @State private var filter: LogKind?
    @State private var selected: AppSummary?
    @State private var showProcess = false
    @State private var showBattery = false
    @State private var showGlossary = false
    @State private var showHardware = false
    @State private var hardware: HardwareProfile?
    @AppStorage("appearance") private var appearance: Appearance = .system

    private var events: [LogEvent] { lab.report.events }
    private var apps: [AppSummary] {
        guard let filter else { return lab.report.apps }
        return lab.report.apps.filter { ($0.counts[filter] ?? 0) > 0 }
    }
    private var buckets: [DayBucket] { Tape.buckets(events) }

    /// 只在真的有这类记录时才给一颗胶囊，空类别不占位置。
    private var visibleKinds: [LogKind] {
        LogKind.allCases.filter { $0 == .crash || $0 == .jetsam || $0 == .hang
            || lab.report.count(for: $0) > 0 }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Skin.paper.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if lab.hasRun { tapeSection } else { introTape }
                    if let battery = lab.report.battery, battery.hasReading {
                        BatterySection(reading: battery) { showBattery = true }
                    }
                    if let hardware {
                        HardwareSection(profile: hardware) { showHardware = true }
                    }
                    if let error = lab.report.error {
                        failure(error)
                    }
                    if !apps.isEmpty {
                        filters
                        appList
                    } else if lab.hasRun && lab.report.error == nil {
                        nothingFound
                    }
                    if lab.hasRun { processSection }
                    footer
                }
                .frame(maxWidth: Metric.maxWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Metric.margin)
                .padding(.top, 18)
                .padding(.bottom, 132)
            }
            .scrollIndicators(.hidden)

            actionBar
        }
        .preferredColorScheme(appearance.scheme)
        .sensoryFeedback(.impact(weight: .medium), trigger: lab.running)
        .sensoryFeedback(.success, trigger: lab.report.events.count)
        .onAppear {
            if hardware == nil { hardware = HardwareProfile.read() }
        }
        .sheet(isPresented: $showHardware) {
            if let hardware {
                HardwareDetailView(profile: hardware)
                    .preferredColorScheme(appearance.scheme)
            }
        }
        .sheet(isPresented: $showGlossary) {
            GlossaryView().preferredColorScheme(appearance.scheme)
        }
        .sheet(isPresented: $showBattery) {
            if let battery = lab.report.battery {
                BatteryDetailView(reading: battery)
                    .preferredColorScheme(appearance.scheme)
            }
        }
        .sheet(item: $selected) { app in
            AppDetailView(app: app,
                          events: events.filter { $0.groupKey == app.id })
                .preferredColorScheme(appearance.scheme)
        }
    }

    // MARK: 顶上

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center) {
                Text("Blackbox")
                    .font(Type.serif(32))
                    .foregroundStyle(Skin.ink)
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    Button { showGlossary = true } label: {
                        Image(systemName: "info")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Skin.inkSoft)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(Skin.wash))
                            .contentShape(Circle())
                    }
                    .buttonStyle(TouchButtonStyle())
                    .accessibilityLabel("编号说明")

                    appearanceMenu
                }
            }
            Text(statusLine)
                .font(Type.text(13))
                .foregroundStyle(Skin.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 22)
    }

    private var statusLine: String {
        if lab.running { return "正在读取…" }
        guard lab.hasRun else { return "只读 · 崩溃、内存、卡死与电池，一次读完" }
        if let error = lab.report.error { return error }
        let apps = lab.report.apps.count
        let files = lab.report.filesParsed
        if events.isEmpty {
            if let battery = lab.report.battery, battery.hasReading {
                return "电池 \(battery.days) 天日志 · 没有可归类的崩溃记录"
            }
            return "读到 \(files) 个文件，其中没有事件记录"
        }
        var parts = ["\(apps) 个 app", "\(events.count) 条记录", "\(files) 个文件"]
        if let battery = lab.report.battery, battery.hasReading { parts.append("电池 \(battery.days) 天") }
        return parts.joined(separator: " · ")
    }

    private var appearanceMenu: some View {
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

    // MARK: 时间带

    private var tapeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !events.isEmpty {
                TapeChart(buckets: buckets)
                HStack {
                    Text(Clock.mono.string(from: buckets.first?.date ?? Date()))
                    Spacer()
                    Text(Clock.mono.string(from: buckets.last?.date ?? Date()))
                }
                .font(Type.mono(10))
                .foregroundStyle(Skin.inkFaint)

                HStack(spacing: 14) {
                    ForEach([LogKind.crash, .jetsam, .hang], id: \.self) { kind in
                        HStack(spacing: 5) {
                            ToneDot(kind: kind)
                            Text("\(kind.title) \(lab.report.count(for: kind))")
                                .font(Type.num(12))
                                .foregroundStyle(Skin.inkSoft)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.bottom, 26)
    }

    private var introTape: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<14, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(Skin.hairline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 3)
                }
            }
            .frame(height: 56, alignment: .bottom)

            Text("这台机器还没有被读过")
                .font(Type.serif(19))
                .foregroundStyle(Skin.ink)
            Text("点下面的按钮，一次读完「设置 → 隐私与安全性 → 分析与改进」里的全部分析文件：按 app 归类崩溃、内存与卡死，同时从每天的 Analytics 日志里读出电池。")
                .font(Type.text(13))
                .foregroundStyle(Skin.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 26)
    }

    // MARK: 出错

    private func failure(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Skin.hang)
                Text("读不到分析日志")
                    .font(Type.text(15, .semibold))
                    .foregroundStyle(Skin.ink)
            }
            Text(message)
                .font(Type.text(13))
                .foregroundStyle(Skin.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            Text("在「设置 → 隐私与安全性 → 分析与改进」里打开「共享 iPhone 分析」，等它记下几条之后再读。")
                .font(Type.text(13))
                .foregroundStyle(Skin.inkFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Metric.corner, style: .continuous).fill(Skin.surface))
        .overlay(RoundedRectangle(cornerRadius: Metric.corner, style: .continuous)
            .strokeBorder(Skin.hairline, lineWidth: 1))
        .padding(.bottom, 24)
    }

    private var nothingFound: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("没有可归类的事件")
                .font(Type.text(15, .semibold))
                .foregroundStyle(Skin.ink)
            Text("文件读到了，但里面没有崩溃、内存不足或卡死的记录。这台机器最近很稳。")
                .font(Type.text(13))
                .foregroundStyle(Skin.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 24)
    }

    // MARK: 过滤

    private var filters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip(nil, label: "全部", count: events.count)
                ForEach(visibleKinds, id: \.self) { kind in
                    chip(kind, label: kind.title, count: lab.report.count(for: kind))
                }
            }
            .padding(.horizontal, Metric.margin)
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -Metric.margin)
        .padding(.bottom, 18)
    }

    private func chip(_ kind: LogKind?, label: String, count: Int) -> some View {
        let active = filter == kind
        return Button {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                filter = filter == kind ? nil : kind
            }
        } label: {
            HStack(spacing: 6) {
                if let kind { ToneDot(kind: kind, size: 5) }
                Text(label).font(Type.text(13, .medium))
                Text("\(count)").font(Type.num(12)).opacity(0.6)
            }
            .foregroundStyle(active ? Skin.paper : Skin.inkSoft)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(active ? Skin.ink : Skin.wash))
        }
        .buttonStyle(TouchButtonStyle())
        .disabled(count == 0 && !active)
        .opacity(count == 0 && !active ? 0.45 : 1)
    }

    // MARK: 列表

    private var appList: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("按 app")
                    .font(Type.text(13, .semibold))
                    .foregroundStyle(Skin.inkSoft)
                Spacer()
                Text("\(apps.count)")
                    .font(Type.num(12))
                    .foregroundStyle(Skin.inkFaint)
            }
            .padding(.bottom, 6)

            ForEach(apps) { app in
                Button { selected = app } label: { row(app) }
                    .buttonStyle(TouchButtonStyle())
            }
        }
        .padding(.bottom, 10)
    }

    private func row(_ app: AppSummary) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(app.name)
                    .font(Type.text(16, .medium))
                    .foregroundStyle(Skin.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(app.total)")
                    .font(Type.num(15, .semibold))
                    .foregroundStyle(Skin.ink)
                    .contentTransition(.numericText())
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Skin.inkFaint)
            }
            HStack(spacing: 8) {
                Text(app.bundleID ?? "无 bundle id")
                    .font(Type.mono(10))
                    .foregroundStyle(Skin.inkFaint)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                if let seen = app.lastSeen {
                    Text(Clock.ago(seen))
                        .font(Type.mono(10))
                        .foregroundStyle(Skin.inkFaint)
                }
            }
            KindStrip(counts: app.counts)
                .padding(.top, 2)
        }
        .padding(.vertical, 13)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(app.name)，\(app.total) 条记录，\(app.breakdown)")
    }

    // MARK: 过程

    private var processSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                    showProcess.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Text("过程")
                        .font(Type.text(12, .medium))
                        .foregroundStyle(Skin.inkSoft)
                    Text("\(lab.report.log.count) 行")
                        .font(Type.mono(10))
                        .foregroundStyle(Skin.inkFaint)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Skin.inkFaint)
                        .rotationEffect(.degrees(showProcess ? 180 : 0))
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showProcess {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(lab.report.log.suffix(60).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(Type.mono(9.5))
                            .foregroundStyle(Skin.inkFaint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.bottom, 14)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let span = Clock.span(lab.report.oldest, lab.report.newest) {
                Text("记录跨度 \(span)")
            }
            Text("只读 · 不改动、不删除任何系统文件")
        }
        .font(Type.mono(9.5))
        .foregroundStyle(Skin.inkFaint)
        .padding(.top, 6)
    }

    // MARK: 底部动作

    private var actionBar: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Skin.hairline).frame(height: 1)
            Button {
                lab.scan()
            } label: {
                HStack(spacing: 8) {
                    if lab.running {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Skin.paper)
                    } else {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    Text(lab.running ? shortStep : (lab.hasRun ? "重新读一遍" : "读取分析日志"))
                        .font(Type.text(16, .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .contentTransition(.opacity)
                }
                .foregroundStyle(Skin.paper)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Skin.ink))
            }
            .buttonStyle(TouchButtonStyle())
            .disabled(lab.running)
            .padding(.horizontal, Metric.margin)
            .padding(.top, 12)
            .padding(.bottom, 6)
            .frame(maxWidth: Metric.maxWidth + Metric.margin * 2)
        }
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private var shortStep: String {
        let text = lab.step
        if text.contains("grant") || text.contains("授权") { return "正在取得读取权限" }
        if text.contains("解析") || text.contains("归类") { return "正在归类" }
        if text.contains("完成") { return "完成" }
        return text.isEmpty ? "正在读取" : String(text.prefix(28))
    }
}

// MARK: - 报告小工具

extension LogReport {
    func count(for kind: LogKind) -> Int {
        events.reduce(0) { $0 + ($1.kind == kind ? 1 : 0) }
    }
}
