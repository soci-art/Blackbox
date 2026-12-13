import SwiftUI
import UniformTypeIdentifiers

/// 导入一份「分析数据」文件，把里面的字段全摊开。
///
/// 有些硬件字段（面板、相机模组）不在 CrashReporter 那批文件的固定位置上，
/// 而是散在某一天的 Analytics 文件里。与其猜键名，不如让它把整份文件摊开、
/// 可搜、可选中复制——看到了就是看到了，没看到就是这份文件里没有。
struct ImportView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var picking = false
    @State private var result: AnalyticsImporter.Result?
    @State private var error: String?
    @State private var query = ""
    @State private var category: String?
    @State private var showHelp = true

    private var fields: [AnalyticsImporter.Field] {
        guard let result else { return [] }
        var list = result.fields
        if let category { list = list.filter { $0.category == category } }
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !needle.isEmpty {
            list = list.filter { $0.key.lowercased().contains(needle) || $0.value.lowercased().contains(needle) }
        }
        return list
    }

    private func count(_ category: String) -> Int {
        result?.fields.filter { $0.category == category }.count ?? 0
    }

    var body: some View {
        ZStack(alignment: .top) {
            Skin.paper.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if showHelp { help }
                    picker
                    if let result { summary(result) }
                    if let error { Text(error).font(Type.text(12.5)).foregroundStyle(Skin.crash) }
                    if result != nil { filters }
                    list
                    Spacer(minLength: 40)
                }
                .frame(maxWidth: Metric.maxWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Metric.margin)
                .padding(.top, 24)
                .padding(.bottom, 34)
            }
            .scrollIndicators(.hidden)
            .textSelection(.enabled)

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
        .fileImporter(isPresented: $picking,
                      allowedContentTypes: [.item, .data, .text],
                      allowsMultipleSelection: false) { outcome in
            switch outcome {
            case .success(let urls):
                guard let url = urls.first else { return }
                error = nil
                let parsed = AnalyticsImporter.parse(url: url)
                if parsed.fields.isEmpty {
                    result = parsed
                    error = "这份文件里没有可读的 JSON 字段。它可能是纯文本日志，或者被截断了。"
                } else {
                    result = parsed
                    query = ""
                    category = nil
                }
            case .failure(let failure):
                error = "没选成文件：\(failure.localizedDescription)"
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("导入分析文件")
                .font(Type.serif(27))
                .foregroundStyle(Skin.ink)
                .padding(.trailing, 44)
            Text("把系统里那份文件摊开，按字段看。面板、相机这类字段有就搜得到，没有就说明这个系统版本没写进来。")
                .font(Type.text(13))
                .foregroundStyle(Skin.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 18)
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.85)) { showHelp = false }
            } label: {
                HStack(spacing: 6) {
                    Text("怎么拿到这个文件")
                        .font(Type.text(12, .semibold))
                        .foregroundStyle(Skin.inkFaint)
                    Spacer()
                    Image(systemName: "chevron.up")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Skin.inkFaint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 6) {
                step("1", "设置 → 隐私与安全性 → 分析与改进 → 分析数据")
                step("2", "在列表里找 `Analytics-2026-…`、`JetsamEvent-…` 或 `panic-…`")
                step("3", "点进去，右上角「分享」→「存储到文件」")
                step("4", "回到这里，点下面的「选一份文件」")
                Text("文件也可以从电脑 AirDrop 到「文件」App 再导入。整个过程只读，不改动原件。")
                    .font(Type.text(11.5))
                    .foregroundStyle(Skin.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Metric.corner, style: .continuous).fill(Skin.surface))
            .overlay(RoundedRectangle(cornerRadius: Metric.corner, style: .continuous)
                .strokeBorder(Skin.hairline, lineWidth: 1))
        }
        .padding(.bottom, 14)
    }

    private func step(_ index: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(index)
                .font(Type.mono(9.5, .medium))
                .foregroundStyle(Skin.inkFaint)
                .frame(width: 12, alignment: .leading)
            Text(text)
                .font(Type.text(12.5))
                .foregroundStyle(Skin.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var picker: some View {
        Button { picking = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "doc.badge.plus")
                    .font(.system(size: 14, weight: .semibold))
                Text(result == nil ? "选一份文件" : "换一份文件")
                    .font(Type.text(16, .semibold))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .foregroundStyle(Skin.paper)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Skin.ink))
        }
        .buttonStyle(TouchButtonStyle())
        .padding(.bottom, 18)
    }

    private func summary(_ result: AnalyticsImporter.Result) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(result.fileName)
                .font(Type.mono(11.5, .medium))
                .foregroundStyle(Skin.ink)
                .lineLimit(2)
            Text("\(HardwareProfile.formatBytes(result.byteCount)) · \(result.fields.count) 个字段\(result.truncated ? "（已截断）" : "")")
                .font(Type.mono(9.5))
                .foregroundStyle(Skin.inkFaint)
            if let hint = panelHint(result) {
                Text(hint)
                    .font(Type.text(12))
                    .foregroundStyle(Skin.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
    }

    /// 面板相关的键有没有出现，直接给结论，免得在几千条里翻。
    private func panelHint(_ result: AnalyticsImporter.Result) -> String? {
        let hits = result.fields.filter {
            let key = $0.key.lowercased()
            return key.contains("panel") || key.contains("displayvendor")
                || key.contains("vendorname") || key.contains("manufacturer")
        }
        if hits.isEmpty { return "这份文件里没有 panel / vendor 这类字段。" }
        return "找到 \(hits.count) 条与面板/厂商相关的字段，见下面「显示」那组。"
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Skin.inkFaint)
                TextField("搜字段名或值，比如 panel、vendor", text: $query)
                    .font(Type.text(13))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(Skin.ink)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Skin.surface))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Skin.hairline, lineWidth: 1))

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    chip(nil, "全部", result?.fields.count ?? 0)
                    ForEach(AnalyticsImporter.categories, id: \.self) { name in
                        let total = count(name)
                        if total > 0 { chip(name, name, total) }
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)

            Text("\(fields.count) 条")
                .font(Type.mono(9.5))
                .foregroundStyle(Skin.inkFaint)
        }
        .padding(.bottom, 10)
    }

    private func chip(_ value: String?, _ text: String, _ total: Int) -> some View {
        let active = category == value
        return Button {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                category = (category == value) ? nil : value
            }
        } label: {
            HStack(spacing: 6) {
                Text(text).font(Type.text(12.5, .medium))
                Text("\(total)").font(Type.num(11)).opacity(0.6)
            }
            .foregroundStyle(active ? Skin.paper : Skin.inkSoft)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Capsule().fill(active ? Skin.ink : Skin.wash))
        }
        .buttonStyle(TouchButtonStyle())
    }

    @ViewBuilder
    private var list: some View {
        if result != nil {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(fields.prefix(1200)) { field in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(field.key)
                            .font(Type.mono(10))
                            .foregroundStyle(Skin.inkSoft)
                            .lineLimit(2)
                        Text(field.value)
                            .font(Type.mono(10))
                            .foregroundStyle(Skin.ink)
                            .lineLimit(3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Skin.hairline.opacity(0.5)).frame(height: 1)
                    }
                }
            }
        }
    }
}
