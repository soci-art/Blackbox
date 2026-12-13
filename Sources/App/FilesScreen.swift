import SwiftUI

// MARK: - 文件页

struct FileGroup: Identifiable {
    let id: String
    var files: [LogFile]

    var count: Int { files.count }
    var latest: Date? { files.first?.date }
    var label: String { files.first?.label ?? "诊断" }
    var kind: LogKind { files.first?.kind ?? .other }
    var parsedCount: Int { files.filter(\.parsed).count }

    /// 文件名去掉时间戳剩下的部分：`JetsamEvent-2026-12-13-021342` → `JetsamEvent`。
    static func key(_ name: String) -> String {
        var stem = name
        for suffix in [".ips", ".synced"] where stem.hasSuffix(suffix) {
            stem = String(stem.dropLast(suffix.count))
        }
        var keep: [Substring] = []
        for piece in stem.split(separator: "-") {
            if piece.count == 4, let year = Int(piece), year > 1990 { break }
            keep.append(piece)
        }
        let key = keep.isEmpty ? stem : keep.joined(separator: "-")
        return key.isEmpty ? name : key
    }
}

struct FilesScreen: View {
    @ObservedObject var lab: Lab
    @Binding var appearance: Appearance

    @State private var label: String?
    @State private var opened: FileGroup?

    private var groups: [FileGroup] {
        var byKey: [String: [LogFile]] = [:]
        for file in lab.report.files {
            byKey[FileGroup.key(file.name), default: []].append(file)
        }
        var list = byKey.map { FileGroup(id: $0.key, files: $0.value) }
        if let label { list = list.filter { $0.label == label } }
        return list.sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return (lhs.latest ?? .distantPast) > (rhs.latest ?? .distantPast)
        }
    }

    private var labels: [String] {
        var seen: [String] = []
        for file in lab.report.files where !seen.contains(file.label) { seen.append(file.label) }
        return seen
    }

    private func count(_ label: String) -> Int {
        lab.report.files.filter { $0.label == label }.count
    }

    var body: some View {
        ZStack(alignment: .top) {
            Skin.paper.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if lab.report.files.isEmpty {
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
        .sheet(item: $opened) { group in
            FileGroupView(group: group)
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
        guard !lab.report.files.isEmpty else { return "磁盘上每一份分析日志，读没读懂都列在这" }
        var parts = ["\(groups.count) 组", "\(lab.report.files.count) 份文件"]
        let failed = lab.report.files.filter { !$0.parsed }.count
        if failed > 0 { parts.append("\(failed) 份没解析出事件") }
        return parts.joined(separator: " · ")
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("还没有读过")
                .font(Type.serif(19))
                .foregroundStyle(Skin.ink)
            Text("去「App」页点一次「读取分析日志」，这里会按文件名的类型归成几组。")
                .font(Type.text(13))
                .foregroundStyle(Skin.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 40)
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip(nil, "全部", lab.report.files.count)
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
            ForEach(groups) { group in
                Button { opened = group } label: { row(group) }
                    .buttonStyle(TouchButtonStyle())
            }
        }
    }

    private func row(_ group: FileGroup) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(group.id)
                    .font(Type.mono(13.5, .medium))
                    .foregroundStyle(Skin.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Text("\(group.count)")
                    .font(Type.num(15, .semibold))
                    .foregroundStyle(Skin.ink)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Skin.inkFaint)
            }
            HStack(spacing: 6) {
                ToneDot(kind: group.kind, size: 5)
                Text(group.label)
                Text("·")
                if let latest = group.latest {
                    Text(Clock.stamp.string(from: latest))
                }
                if group.parsedCount < group.count {
                    Text("·")
                    Text("\(group.count - group.parsedCount) 份未解析")
                }
                Spacer(minLength: 0)
            }
            .font(Type.mono(9.5))
            .foregroundStyle(Skin.inkFaint)
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle().fill(Skin.hairline.opacity(0.6)).frame(height: 1)
        }
    }
}

// MARK: - 二级页：一组文件

struct FileGroupView: View {
    let group: FileGroup

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Skin.paper.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(group.files) { file in
                                NavigationLink {
                                    FileDetailView(file: file, pushed: true)
                                } label: {
                                    row(file)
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
        VStack(alignment: .leading, spacing: 6) {
            Text(group.id)
                .font(Type.serif(26))
                .foregroundStyle(Skin.ink)
                .padding(.trailing, 40)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text("\(group.count) 份 · \(group.label)")
                .font(Type.text(12))
                .foregroundStyle(Skin.inkFaint)
        }
        .padding(.bottom, 16)
    }

    private func row(_ file: LogFile) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(file.name)
                    .font(Type.mono(11.5))
                    .foregroundStyle(Skin.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Skin.inkFaint)
            }
            HStack(spacing: 6) {
                if let date = file.date { Text(Clock.stamp.string(from: date)) }
                Text("·")
                Text(HardwareProfile.formatBytes(file.size))
                if file.parsed {
                    Text("·")
                    Text(file.process).lineLimit(1)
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
            Rectangle().fill(Skin.hairline.opacity(0.55)).frame(height: 1)
        }
    }
}

// MARK: - 三级页：单份文件

struct FileDetailView: View {
    let file: LogFile
    var pushed: Bool = false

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
                        .font(Type.serif(21))
                        .foregroundStyle(Skin.ink)
                        .padding(.trailing, 44)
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
                .padding(.top, pushed ? 12 : 24)
            }
            .scrollIndicators(.hidden)

            if pushed {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Skin.inkSoft)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Skin.wash))
                    }
                    .buttonStyle(TouchButtonStyle())
                    .padding(.leading, Metric.margin)
                    .padding(.top, 12)
                    .accessibilityLabel("返回")
                    Spacer()
                }
            } else {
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
        .navigationBarTitleDisplayMode(.inline)
    }
}
