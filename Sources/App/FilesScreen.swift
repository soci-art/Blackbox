import SwiftUI

// MARK: - 文件页
//
// 按 app 归类是结论，文件清单是证据。这里列的是磁盘上真实存在的每一份。

struct FilesScreen: View {
    @ObservedObject var lab: Lab
    @Binding var appearance: Appearance

    @State private var label: String?
    @State private var picked: LogFile?

    private var files: [LogFile] { lab.report.files }
    private var labels: [String] { ["崩溃", "内存不足", "卡死", "诊断", "电池日志"] }
    private var shown: [LogFile] {
        guard let label else { return files }
        return files.filter { $0.label == label }
    }

    private func count(_ label: String) -> Int {
        files.filter { $0.label == label }.count
    }

    var body: some View {
        ZStack(alignment: .top) {
            Skin.paper.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if files.isEmpty {
                        empty
                    } else {
                        chips
                        rows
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
                Text("文件")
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
        guard !files.isEmpty else { return "磁盘上每一份分析日志，读没读懂都列在这" }
        let failed = files.filter { !$0.parsed }.count
        var parts = ["\(files.count) 份文件", "\(lab.report.events.count) 条事件"]
        if failed > 0 { parts.append("\(failed) 份没解析出事件") }
        if lab.report.analyticsFiles > 0 { parts.append("另有 \(lab.report.analyticsFiles) 份电池日志") }
        return parts.joined(separator: " · ")
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("还没有读过")
                .font(Type.serif(19))
                .foregroundStyle(Skin.ink)
            Text("去「App」页点一次「读取分析日志」，这里会出现 CrashReporter 里的每一份文件。")
                .font(Type.text(13))
                .foregroundStyle(Skin.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 40)
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip(nil, "全部", files.count)
                ForEach(labels, id: \.self) { name in
                    let total = count(name)
                    if total > 0 { chip(name, name, total) }
                }
            }
            .padding(.horizontal, Metric.margin)
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -Metric.margin)
        .padding(.bottom, 16)
    }

    private func chip(_ value: String?, _ text: String, _ total: Int) -> some View {
        let active = label == value
        return Button {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                label = (label == value) ? nil : value
            }
        } label: {
            HStack(spacing: 6) {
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

    private var rows: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(shown) { file in
                Button { picked = file } label: { row(file) }
                    .buttonStyle(TouchButtonStyle())
            }
        }
    }

    private func row(_ file: LogFile) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(file.name)
                    .font(Type.mono(11.5))
                    .foregroundStyle(Skin.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                HStack(spacing: 5) {
                    ToneDot(kind: file.kind, size: 5)
                    Text(file.label)
                        .font(Type.text(11.5, .medium))
                        .foregroundStyle(file.parsed ? Skin.inkSoft : Skin.inkFaint)
                }
            }
            HStack(spacing: 6) {
                if let date = file.date {
                    Text(Clock.stamp.string(from: date))
                }
                Text("·")
                Text(HardwareProfile.formatBytes(file.size))
                if file.parsed {
                    Text("·")
                    Text(file.process)
                        .lineLimit(1)
                } else {
                    Text("·")
                    Text("未解析")
                }
                Spacer(minLength: 0)
            }
            .font(Type.mono(9.5))
            .foregroundStyle(Skin.inkFaint)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle().fill(Skin.hairline.opacity(0.6)).frame(height: 1)
        }
    }
}

// MARK: - 单个文件

struct FileDetailView: View {
    let file: LogFile

    @Environment(\.dismiss) private var dismiss

    private var rows: [(String, String)] {
        var list: [(String, String)] = [
            ("类型", file.label),
            ("bug_type", file.bugType),
            ("进程", file.process),
            ("时间", file.date.map { Clock.stamp.string(from: $0) } ?? "—"),
            ("大小", HardwareProfile.formatBytes(file.size)),
            ("位置", file.folder.isEmpty ? "CrashReporter" : "CrashReporter/\(file.folder)"),
        ]
        if !file.parsed { list.append(("状态", "没能解析出事件")) }
        return list
    }

    var body: some View {
        ZStack(alignment: .top) {
            Skin.paper.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(file.name)
                        .font(Type.serif(22))
                        .foregroundStyle(Skin.ink)
                        .padding(.trailing, 40)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 6)
                    Text("磁盘上的原始文件，只读。")
                        .font(Type.text(12))
                        .foregroundStyle(Skin.inkFaint)
                        .padding(.bottom, 18)

                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(row.0)
                                .font(Type.text(13))
                                .foregroundStyle(Skin.inkSoft)
                            Spacer(minLength: 8)
                            Text(row.1)
                                .font(Type.num(13, .medium))
                                .foregroundStyle(Skin.ink)
                                .multilineTextAlignment(.trailing)
                        }
                        .padding(.vertical, 9)
                        Rectangle().fill(Skin.hairline.opacity(0.6)).frame(height: 1)
                    }

                    if let meaning = LogCode.meaning(bugType: file.bugType,
                                                     exceptionType: "",
                                                     signalName: "",
                                                     terminationNamespace: "") {
                        Text(meaning)
                            .font(Type.text(12))
                            .foregroundStyle(Skin.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 12)
                    }

                    Spacer(minLength: 30)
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
}
