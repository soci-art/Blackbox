import SwiftUI

/// 读取权限 / 令牌面板。
///
/// 令牌是「一次授权、长期复用」的凭证：拿到只读扩展后重签成字符串存盘，
/// 之后直接 consume，不必每次去敲 siriactionsd。这里能看、能续、能导入、能清。
struct AccessView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var entries: [LogAccess.Entry] = []
    @State private var importing = false
    @State private var draft = ""
    @State private var message: String?
    @State private var busy = false

    private var libraryReadable: Bool {
        FileManager.default.isReadableFile(atPath: LogScanner.libraryDir)
    }

    private var crashReadable: Bool {
        FileManager.default.isReadableFile(atPath: LogScanner.crashReporterDir)
    }

    var body: some View {
        ZStack(alignment: .top) {
            Skin.paper.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    statusCard
                    tokenSection
                    actions
                    if let message {
                        Text(message)
                            .font(Type.text(12))
                            .foregroundStyle(Skin.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 10)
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
        .onAppear(perform: reload)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("读取权限")
                .font(Type.serif(27))
                .foregroundStyle(Skin.ink)
                .padding(.trailing, 44)
            Text("hotd0g 换来的只读扩展可以重签成令牌存下来：下次直接生效，不再依赖 siriactionsd 是否醒着。")
                .font(Type.text(13))
                .foregroundStyle(Skin.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 18)
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            row("分析数据目录", crashReadable ? "可读" : "不可读",
                tone: crashReadable ? Skin.ink : Skin.hang)
            row("Library 权限", libraryReadable ? "已持有" : "未持有",
                tone: libraryReadable ? Skin.ink : Skin.hang)
            row("已存令牌", "\(entries.count) 条", tone: Skin.ink)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Metric.corner, style: .continuous).fill(Skin.surface))
        .overlay(RoundedRectangle(cornerRadius: Metric.corner, style: .continuous)
            .strokeBorder(Skin.hairline, lineWidth: 1))
    }

    private func row(_ label: String, _ value: String, tone: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(Type.text(13))
                .foregroundStyle(Skin.inkSoft)
            Spacer(minLength: 8)
            Text(value)
                .font(Type.num(13, .medium))
                .foregroundStyle(tone)
        }
    }

    @ViewBuilder
    private var tokenSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("令牌")
                .font(Type.text(12, .semibold))
                .foregroundStyle(Skin.inkFaint)
                .padding(.top, 18)
                .padding(.bottom, 6)

            if entries.isEmpty {
                Text("还没有令牌。点下面的「立即授权」会在拿到权限后自动签发一条。")
                    .font(Type.text(12))
                    .foregroundStyle(Skin.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(entry.id)
                                .font(Type.mono(10.5))
                                .foregroundStyle(Skin.ink)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 4)
                            Text(entry.valid ? "有效" : "失效")
                                .font(Type.text(11, .medium))
                                .foregroundStyle(entry.valid ? Skin.inkSoft : Skin.hang)
                        }
                        Text(String(entry.token.prefix(28)) + "…")
                            .font(Type.mono(9))
                            .foregroundStyle(Skin.inkFaint)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 9)
                    Rectangle().fill(Skin.hairline.opacity(0.6)).frame(height: 1)
                }
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 10) {
            Button {
                busy = true
                message = nil
                DispatchQueue.global(qos: .userInitiated).async {
                    let ok = LogAccess.ensure(LogScanner.libraryDir, log: { _ in })
                    DispatchQueue.main.async {
                        busy = false
                        message = ok ? "已授权并签发令牌" : "授权失败：siriactionsd 没有响应"
                        reload()
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    if busy { ProgressView().controlSize(.small).tint(Skin.paper) }
                    else { Image(systemName: "key.fill").font(.system(size: 13, weight: .semibold)) }
                    Text(busy ? "正在授权…" : "立即授权并签发令牌")
                        .font(Type.text(15.5, .semibold))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .foregroundStyle(Skin.paper)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Skin.ink))
            }
            .buttonStyle(TouchButtonStyle())
            .disabled(busy)
            .padding(.top, 18)

            Button { importing.toggle() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 12, weight: .semibold))
                    Text("导入令牌")
                        .font(Type.text(13.5, .medium))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .foregroundStyle(Skin.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Skin.wash))
            }
            .buttonStyle(TouchButtonStyle())

            if importing {
                VStack(alignment: .leading, spacing: 8) {
                    TextEditor(text: $draft)
                        .font(Type.mono(10))
                        .frame(height: 96)
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Skin.surface))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Skin.hairline, lineWidth: 1))
                    HStack(spacing: 10) {
                        Button("导入") {
                            let result = LogAccess.importTokens(draft)
                            message = result.consumed > 0
                                ? "导入 \(result.consumed) 条：\(result.paths.joined(separator: "、"))"
                                : "没有能用的令牌"
                            draft = ""
                            importing = false
                            reload()
                        }
                        .font(Type.text(13, .medium))
                        .foregroundStyle(Skin.ink)
                        Button("取消") { importing = false; draft = "" }
                            .font(Type.text(13))
                            .foregroundStyle(Skin.inkFaint)
                        Spacer()
                    }
                }
            }

            Button {
                LogAccess.clearAll()
                message = "令牌已清除"
                reload()
            } label: {
                Text("清除全部令牌")
                    .font(Type.text(12.5))
                    .foregroundStyle(Skin.inkFaint)
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
    }

    private func reload() {
        entries = LogAccess.entries()
    }
}
