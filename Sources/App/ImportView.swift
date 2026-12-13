import SwiftUI
import UniformTypeIdentifiers

/// 导入一份 sysdiagnose 包（或任意一份分析文件），把里面的字段全摊开。
///
/// 屏幕面板、相机模组这些标识不在 CrashReporter 那批固定文件里，而在
/// sysdiagnose 包的 ioreg / plist 里。所以这里整包遍历，能读多少读多少，
/// 读不到就照实说，不按机型猜厂家。
struct ImportView: View {
    enum Purpose {
        case battery      // 只认 Analytics-*.ips
        case hardware     // sysdiagnose 包
    }

    var purpose: Purpose = .hardware
    var initialURL: URL? = nil
    var onBattery: ((BatteryReading) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    @State private var result: AnalyticsImporter.Result?
    @State private var error: String?
    @State private var query = ""
    @State private var category: String?
    @State private var showHelp = true
    @State private var helpMethod = 0
    @State private var pickedLog: [String] = []
    @State private var busy = false
    @State private var local: [SysdiagnoseItem] = []
    @State private var scanning = false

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
                    localSection
                    picker
                    if let result, !panelHits(result).isEmpty {
                        panelCard(result)
                    }
                    if busy {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("正在解析…")
                                .font(Type.text(12.5))
                                .foregroundStyle(Skin.inkSoft)
                        }
                        .padding(.bottom, 12)
                    }
                    if let result { summary(result) }
                    if let battery = result?.battery, battery.hasReading {
                        batteryCard(battery)
                    }
                    if let error {
                        Text(error)
                            .font(Type.text(12.5))
                            .foregroundStyle(Skin.crash)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 12)
                    }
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
        .onAppear {
            if local.isEmpty { loadLocal() }
            if result == nil, let memory = ImportStore.load() {
                var restored = AnalyticsImporter.Result()
                restored.fileName = memory.source
                restored.fields = memory.fields
                restored.parsedFiles = 1
                result = restored
                pickedLog = ["来自上次导入：\(memory.source)",
                             "记忆时间 \(Clock.stamp.string(from: memory.date)) · 字段 \(memory.fields.count) 条",
                             "重新导入会覆盖这份记忆"]
            }
            if let initialURL, result == nil { ingest(initialURL) }
        }
    }

    private func open(_ types: [UTType], _ mode: DocumentPicker.Mode) {
        let shown = DocumentPicker.present(types: types, mode: mode) { urls in
            guard let url = urls.first else {
                pickedLog.append("选择器关掉了，但没收到文件")
                return
            }
            ingest(url)
        }
        if !shown {
            error = "系统没给出选择器（当前宿主可能不支持）。可以改用分享菜单，或把文件放进「文件」App 后重试。"
        }
    }

    private func ingest(_ url: URL) {
        guard !busy else { return }
        busy = true
        error = nil
        result = nil
        pickedLog = ["收到：\(url.lastPathComponent)", "正在解析（大包要几十秒，期间别退出）…"]

        // sysdiagnose 动辄几百 MB：解析绝不能放在主线程，否则界面直接卡死。
        DispatchQueue.global(qos: .userInitiated).async {
            let parsed = AnalyticsImporter.parse(url: url)
            DispatchQueue.main.async {
                pickedLog.append("文件 \(parsed.fileCount) 份 · 解析成功 \(parsed.parsedFiles) 份 · 字段 \(parsed.fields.count)")
                pickedLog.append(contentsOf: parsed.log)
                result = parsed
                if parsed.fields.isEmpty {
                    error = "这里没有可读的字段。若它既不是 .tar.gz / .tar，也不是 sysdiagnose 的内容，就换个文件试试。"
                } else {
                    query = ""
                    category = nil
                }
                if let battery = parsed.battery { onBattery?(battery) }
                if !parsed.fields.isEmpty {
                    ImportStore.save(source: parsed.fileName, fields: parsed.fields)
                }
                busy = false
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(purpose == .battery ? "导入 Analytics 文件" : "导入 sysdiagnose")
                .font(Type.serif(27))
                .foregroundStyle(Skin.ink)
                .padding(.trailing, 44)
            Text(purpose == .battery
                 ? "电池的保持率、循环、内阻都写在每天那份 Analytics-*.ips 里。选一份就行。"
                 : "屏幕面板、相机模组这类标识写在 sysdiagnose 包里。选那个 .tar.gz，整包摊开。")
                .font(Type.text(13))
                .foregroundStyle(Skin.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 18)
    }

    // MARK: - 教程

    private var help: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Text(purpose == .battery ? "怎么拿到 Analytics 文件" : "怎么拿到 sysdiagnose")
                    .font(Type.text(12, .semibold))
                    .foregroundStyle(Skin.inkFaint)
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.85)) { showHelp = false }
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Skin.inkFaint)
                }
                .buttonStyle(.plain)
            }

            if purpose == .battery {
                card {
                    step("1", "设置 → 隐私与安全性 → 分析与改进 → 分析数据。")
                    step("2", "列表最上面那几份 `Analytics-2026-…ips.ca.synced` 就是，越新越全。")
                    step("3", "点进去 → 右上角分享 → 存储到「文件」。")
                    step("4", "回到这里，点下面的「选一个 Analytics 文件」。")
                    Divider().overlay(Skin.hairline)
                    note("电池字段（CycleCount、NominalChargeCapacity、WeightedRa 这些）就写在里面。选一份就能读出保持率。")
                }
            } else {
                HStack(spacing: 0) {
                    tab(0, "实体按键")
                    tab(1, "辅助触控")
                }
                .padding(3)
                .background(Capsule().fill(Skin.wash))

                card {
                    if helpMethod == 0 {
                        step("1", "按住右侧的电源键不放。")
                        step("2", "不要松手，同时按一下音量加和音量减，保持约 1 秒。")
                        step("3", "全部松开，等它生成，通常 5–10 分钟，期间可以正常用手机。")
                    } else {
                        step("1", "设置 → 辅助功能 → 触控 → 辅助触控，打开。")
                        step("2", "自定顶层菜单里随便点一项，换成「分析」。")
                        step("3", "点屏幕上那个圆点 → 分析 → 等 5–10 分钟生成。")
                    }
                    Divider().overlay(Skin.hairline)
                    Text("取文件")
                        .font(Type.text(12, .semibold))
                        .foregroundStyle(Skin.inkFaint)
                    step("1", "设置 → 隐私与安全性 → 分析与改进 → 分析数据。")
                    step("2", "搜索框里输入 sysdiagnose。")
                    step("3", "点进去 → 右上角分享 → 存储到「文件」（那份通常是 .tar.gz）。")
                    step("4", "回到这里，点下面的「选一个 sysdiagnose 包」。.tar.gz 直接选，不用先解压。")
                    Divider().overlay(Skin.hairline)
                    note("sysdiagnose 会在一段时间后被系统自动清理；另存到「文件」的副本要自己管。它只能说明文件里写的硬件配置是什么，不能证明配件有没有被换过。")
                }
            }
        }
        .padding(.bottom, 16)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Metric.corner, style: .continuous).fill(Skin.surface))
        .overlay(RoundedRectangle(cornerRadius: Metric.corner, style: .continuous)
            .strokeBorder(Skin.hairline, lineWidth: 1))
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Type.text(11.5))
            .foregroundStyle(Skin.inkFaint)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func tab(_ index: Int, _ title: String) -> some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { helpMethod = index }
        } label: {
            Text(title)
                .font(Type.text(12.5, .medium))
                .foregroundStyle(helpMethod == index ? Skin.paper : Skin.inkSoft)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(Capsule().fill(helpMethod == index ? Skin.ink : Color.clear))
        }
        .buttonStyle(.plain)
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

    // MARK: - 选文件

    /// LiveContainer 里系统选择器与分享扩展都用不了，所以先给「本机已经有的」。
    private var localSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(purpose == .battery ? "本机最近的 Analytics 文件" : "本机上的 sysdiagnose")
                    .font(Type.text(12, .semibold))
                    .foregroundStyle(Skin.inkFaint)
                Spacer()
                if scanning {
                    ProgressView().controlSize(.mini)
                } else {
                    Button { loadLocal() } label: {
                        Text("重新扫描")
                            .font(Type.text(11.5, .medium))
                            .foregroundStyle(Skin.inkSoft)
                    }
                    .buttonStyle(.plain)
                }
            }

            if local.isEmpty {
                Text(scanning ? "正在找…"
                     : (purpose == .battery ? "没找到。确认「共享 iPhone 分析」开着，并且已经跑过一天。"
                                            : "没找到。先在设置里触发一次分析，等 5–10 分钟再来。"))
                    .font(Type.text(12))
                    .foregroundStyle(Skin.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(local) { item in
                    Button { ingest(URL(fileURLWithPath: item.id)) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(Type.mono(10.5))
                                    .foregroundStyle(Skin.ink)
                                    .lineLimit(2)
                                Text("\(item.isDirectory ? "文件夹" : HardwareProfile.formatBytes(item.size)) · \(item.date.map { Clock.stamp.string(from: $0) } ?? "—")")
                                    .font(Type.mono(9))
                                    .foregroundStyle(Skin.inkFaint)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Skin.inkFaint)
                        }
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Metric.corner, style: .continuous).fill(Skin.surface))
        .overlay(RoundedRectangle(cornerRadius: Metric.corner, style: .continuous)
            .strokeBorder(Skin.hairline, lineWidth: 1))
        .padding(.bottom, 16)
    }

    private func loadLocal() {
        guard !scanning else { return }
        scanning = true
        DispatchQueue.global(qos: .userInitiated).async {
            let found = purpose == .battery ? SysdiagnoseFinder.recentAnalytics()
                                            : SysdiagnoseFinder.find()
            DispatchQueue.main.async {
                local = found
                scanning = false
            }
        }
    }

    private var picker: some View {
        VStack(spacing: 10) {
            Button {
                open(purpose == .battery ? [.data, .item, .text] : [.data, .item, .text, .gzip], .copy)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "doc.badge.plus")
                        .font(.system(size: 14, weight: .semibold))
                    Text(result == nil
                         ? (purpose == .battery ? "选一个 Analytics 文件（.ips）" : "选一个 sysdiagnose 包（.tar.gz）")
                         : "换一个")
                        .font(Type.text(15.5, .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .foregroundStyle(Skin.paper)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Skin.ink))
            }
            .buttonStyle(TouchButtonStyle())

            if purpose == .hardware {
                Button {
                    open([.folder, .item], .inPlace)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "folder")
                        .font(.system(size: 13, weight: .semibold))
                    Text("选一个文件夹（已解压的 sysdiagnose）")
                            .font(Type.text(13.5, .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .foregroundStyle(Skin.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Skin.wash))
                }
                .buttonStyle(TouchButtonStyle())
            }

            if result != nil {
                Button {
                    ImportStore.clear()
                    result = nil
                    pickedLog = []
                    error = nil
                } label: {
                    Text("清除这份记忆")
                        .font(Type.text(11.5))
                        .foregroundStyle(Skin.inkFaint)
                }
                .buttonStyle(.plain)
            }

            if let inbox = Inbox.newest() {
                Button {
                    ingest(inbox)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "tray.and.arrow.down")
                            .font(.system(size: 12, weight: .semibold))
                        Text("从收件箱再读一次：\(inbox.lastPathComponent)")
                            .font(Type.mono(10))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Skin.inkFaint)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 18)
    }

    private func summary(_ result: AnalyticsImporter.Result) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(result.fileName)
                .font(Type.mono(11.5, .medium))
                .foregroundStyle(Skin.ink)
                .lineLimit(2)
            Text(line(result))
                .font(Type.mono(9.5))
                .foregroundStyle(Skin.inkFaint)
            if let hint = panelHint(result) {
                Text(hint)
                    .font(Type.text(12))
                    .foregroundStyle(Skin.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !pickedLog.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(pickedLog.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(Type.mono(9))
                            .foregroundStyle(Skin.inkFaint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
    }

    /// 包里带 Analytics 时，电池那套解析直接跑在上面，结果就地给出来。
    private func batteryCard(_ reading: BatteryReading) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("电池")
                    .font(Type.text(12, .semibold))
                    .foregroundStyle(Skin.inkFaint)
                Spacer()
                Text("\(reading.days) 天")
                    .font(Type.mono(9.5))
                    .foregroundStyle(Skin.inkFaint)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(reading.retentionPercent.map { String(format: "%.1f", $0) } ?? "—")
                    .font(Type.serif(26, .semibold))
                    .foregroundStyle(Skin.ink)
                Text("真实保持")
                    .font(Type.text(12))
                    .foregroundStyle(Skin.inkSoft)
                Spacer(minLength: 4)
                Text(reading.cycleCount.map { "循环 \($0) 次" } ?? "")
                    .font(Type.mono(10))
                    .foregroundStyle(Skin.inkFaint)
            }
            BatteryCellBar(fraction: (reading.retentionPercent ?? 0) / 100)
                .frame(height: 22)
            Text("满充 \(reading.nominalCapacity.map { "\($0) mAh" } ?? "—") · 设计 \(reading.designCapacity.map { "\($0) mAh" } ?? "—") · 内阻 \(reading.weightedRa.map { "\($0) mΩ" } ?? "—")")
                .font(Type.mono(9.5))
                .foregroundStyle(Skin.inkFaint)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Metric.corner, style: .continuous).fill(Skin.surface))
        .overlay(RoundedRectangle(cornerRadius: Metric.corner, style: .continuous)
            .strokeBorder(Skin.hairline, lineWidth: 1))
        .padding(.bottom, 14)
    }

    private func panelHits(_ result: AnalyticsImporter.Result) -> [AnalyticsImporter.Field] {
        result.fields.filter {
            let key = $0.key.lowercased()
            return key.contains("panel") || key.contains("vendor")
                || key.contains("manufacturer")
        }
    }

    private func panelCard(_ result: AnalyticsImporter.Result) -> some View {
        let hits = panelHits(result)
        return VStack(alignment: .leading, spacing: 8) {
            Text("面板 / 厂商")
                .font(Type.text(12, .semibold))
                .foregroundStyle(Skin.inkFaint)
            ForEach(hits.prefix(12)) { field in
                VStack(alignment: .leading, spacing: 2) {
                    Text(field.key)
                        .font(Type.mono(9))
                        .foregroundStyle(Skin.inkFaint)
                        .lineLimit(2)
                    Text(field.value)
                        .font(Type.mono(10.5))
                        .foregroundStyle(Skin.ink)
                        .lineLimit(2)
                }
            }
            if hits.count > 12 {
                Text("还有 \(hits.count - 12) 条，用下面的搜索看")
                    .font(Type.mono(9))
                    .foregroundStyle(Skin.inkFaint)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Metric.corner, style: .continuous).fill(Skin.surface))
        .overlay(RoundedRectangle(cornerRadius: Metric.corner, style: .continuous)
            .strokeBorder(Skin.hairline, lineWidth: 1))
        .padding(.bottom, 14)
    }

    private func line(_ result: AnalyticsImporter.Result) -> String {
        var parts: [String] = []
        if result.isBundle { parts.append("\(result.fileCount) 份文件") }
        parts.append("\(result.parsedFiles) 份解析成功")
        parts.append("\(result.fields.count) 个字段\(result.truncated ? "（已截断）" : "")")
        if result.byteCount > 0 { parts.append(HardwareProfile.formatBytes(result.byteCount)) }
        return parts.joined(separator: " · ")
    }

    /// 面板相关的键有没有出现，直接给结论，免得在几千条里翻。
    private func panelHint(_ result: AnalyticsImporter.Result) -> String? {
        let hits = result.fields.filter {
            let key = $0.key.lowercased()
            return key.contains("panel") || key.contains("vendor") || key.contains("manufacturer")
        }
        if hits.isEmpty { return "这份包里没有 panel / vendor 这类字段。可以搜 display、camera 试试别的写法。" }
        return "找到 \(hits.count) 条与面板/厂商相关的字段，见下面「显示」或「标识」那组。"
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
