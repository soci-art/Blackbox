import SwiftUI

// MARK: - 硬件页

struct HardwareScreen: View {
    let profile: HardwareProfile?
    @Binding var appearance: Appearance

    @State private var showImport = false

    // 导入的记忆读一次就够：ImportStore 每次调用都会解一遍 JSON。
    @State private var digest: ImportedHardware?
    @State private var panelText: String?
    @State private var panelSerial: String?
    @State private var coverglass: String?
    @State private var lightSensor: String?

    var body: some View {
        ZStack(alignment: .top) {
            Skin.paper.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if let profile {
                        blocks(profile)
                        importEntry
                    } else {
                        Text("正在读取…")
                            .font(Type.text(13))
                            .foregroundStyle(Skin.inkSoft)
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
        .sheet(isPresented: $showImport) {
            ImportView(purpose: .hardware).preferredColorScheme(appearance.scheme)
        }
        .onAppear(perform: loadMemory)
    }

    private func loadMemory() {
        digest = ImportedHardware.read()
        panelText = ImportStore.panelValue()
        panelSerial = ImportStore.panelSerial()
        coverglass = ImportStore.coverglass()
        lightSensor = ImportStore.lightSensor()
    }

    /// 面板、相机模组这些字段不在这批固定文件里，让用户拿一份分析文件进来摊开看。
    private var importEntry: some View {
        Button { showImport = true } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "doc.badge.plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Skin.ink)
                    Text("导入分析文件")
                        .font(Type.text(14, .semibold))
                        .foregroundStyle(Skin.ink)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Skin.inkFaint)
                }
                Text("面板、相机模组写在 sysdiagnose 包里。导入整包，全部字段摊开可搜。")
                    .font(Type.text(12))
                    .foregroundStyle(Skin.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center) {
                Text("硬件")
                    .font(Type.serif(32))
                    .foregroundStyle(Skin.ink)
                Spacer(minLength: 8)
                AppearanceButton(appearance: $appearance)
            }
            Text(profile.map { "\($0.marketingName) · \($0.modelID)" }
                 ?? "这台机器上能读到的那部分事实")
                .font(Type.text(13))
                .foregroundStyle(Skin.inkSoft)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.bottom, 18)
    }

    private func blocks(_ profile: HardwareProfile) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            group("核心配置", rows: coreRows(profile),
                  footnote: coreFootnote)
            group("机型", rows: modelRows(profile))
            group("屏幕", rows: displayRows(profile),
                  footnote: panelText == nil
                    ? "面板厂商要从 sysdiagnose 包里的 ioreg（raw-panel-serial-number）读：下面「导入分析文件」选那个 .tar.gz。这里不按型号去猜。"
                    : "面板来自上次导入的 sysdiagnose：由 raw-panel-serial-number 的前缀对照得出，社区经验表，不是 Apple 官方字段。")
            if let digest, digest.wifiChipset != nil {
                group("无线", rows: [HardwareProfile.Row(id: "Wi-Fi 芯片", value: digest.wifiChipset ?? "—")],
                      footnote: "来自 sysdiagnose 的 wifi-chipset 字段，只给芯片编号，不含厂商名。")
            }
            if let digest, digest.batterySerial != nil || digest.cycleCount != nil {
                group("电池（来自 sysdiagnose）", rows: batteryRows(digest),
                      footnote: "比每天的 Analytics 更硬：这里带的是电芯序列号与厂商码，能判断电池有没有被换过。")
            }
            if !profile.cameras.isEmpty { cameraBlock(profile) }
            group("存储", rows: profile.storageRows)
        }
    }

    /// 面板厂商：sysdiagnose 导进来过就直接写值，没导过才写「读不到」。
    /// 一屏看完的四项：屏幕、电池、硬盘、内存。
    ///
    /// 每条都标出处：**直读** 是 sysdiagnose 字段本身的字符串，**对照** 是按前缀查表得出的。
    /// 只有表里命中才写厂商名，命不中就只给原始串——每台设备的零件都不一样，不猜。
    private func coreRows(_ profile: HardwareProfile) -> [HardwareProfile.Row] {
        var rows: [HardwareProfile.Row] = []

        if let serial = panelSerial {
            let vendor = PanelID.vendor(serial)
            let label = vendor == nil
                ? "\(String(serial.prefix(12)))…（前缀未收录）"
                : "\(vendor!) · \(PanelID.prefix(serial))（前缀对照）"
            rows.append(HardwareProfile.Row(id: "屏幕", value: label))
        } else {
            rows.append(HardwareProfile.Row(id: "屏幕", value: "未收录"))
        }

        if let battery = batteryRow() {
            rows.append(HardwareProfile.Row(id: "电池", value: battery))
        }

        var disk: [String] = []
        if let vendor = digest?.nandVendor { disk.append(vendor) }
        if let chip = digest?.nandChip { disk.append(chip) }
        let size = StorageLabel.shared.total
        if !size.isEmpty { disk.append(size) }
        rows.append(HardwareProfile.Row(id: "硬盘",
                                        value: disk.isEmpty ? "未收录" : disk.joined(separator: " · ") + "（字段直读）"))

        var memory: [String] = []
        if let vendor = digest?.dramVendor { memory.append(vendor) }
        memory.append(profile.memoryText)
        rows.append(HardwareProfile.Row(id: "内存", value: memory.joined(separator: " · ")))

        return rows
    }

    private var coreFootnote: String {
        if panelSerial == nil && digest == nil {
            return "屏幕、电池、硬盘这些标识来自 sysdiagnose：硬件页下方「导入分析文件」选那个 .tar.gz。"
        }
        return "标「字段直读」的是 sysdiagnose 里原样的字符串；标「前缀对照」的是按编号前缀查表得出的，表外的只显示原始编号，不推测厂商。"
    }

    private func batteryRow() -> String? {
        guard let digest else { return nil }
        var parts: [String] = []
        if let maker = ImportedHardware.batteryVendor(digest.batteryMaker) {
            parts.append("\(maker)（MfgData 对照）")
        } else if let code = digest.batteryMaker {
            parts.append("\(code)（厂商码未收录）")
        }
        if let serial = digest.batterySerial { parts.append(serial) }
        if let cycle = digest.cycleCount { parts.append("循环 \(cycle) 次") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func modelRows(_ profile: HardwareProfile) -> [HardwareProfile.Row] {
        var rows = profile.modelRows
        if let vendor = digest?.dramVendor {
            rows.append(HardwareProfile.Row(id: "内存颗粒", value: vendor))
        }
        return rows
    }

    private func batteryRows(_ digest: ImportedHardware) -> [HardwareProfile.Row] {
        var rows: [HardwareProfile.Row] = []
        if let serial = digest.batterySerial {
            rows.append(HardwareProfile.Row(id: "电芯序列号", value: serial))
        }
        if let maker = digest.batteryMaker {
            rows.append(HardwareProfile.Row(id: "电芯厂商码", value: maker))
        }
        if let cycle = digest.cycleCount {
            rows.append(HardwareProfile.Row(id: "循环次数", value: "\(cycle) 次"))
        }
        if let design = digest.designCapacity, let nominal = digest.nominalCapacity {
            rows.append(HardwareProfile.Row(id: "满充 / 设计", value: "\(nominal) / \(design) mAh"))
        }
        return rows
    }

    private func displayRows(_ profile: HardwareProfile) -> [HardwareProfile.Row] {
        var rows = profile.displayRows
        if let panel = panelText {
            rows = rows.map { $0.id == "面板厂商" ? HardwareProfile.Row(id: $0.id, value: panel) : $0 }
            if let serial = panelSerial {
                rows.append(HardwareProfile.Row(id: "面板序列号", value: String(serial.prefix(18))))
            }
            if let glass = coverglass {
                rows.append(HardwareProfile.Row(id: "盖板序列号", value: String(glass.prefix(18))))
            }
            if let light = lightSensor {
                rows.append(HardwareProfile.Row(id: "光感序列号", value: light))
            }
        }
        if let nits = digest?.maxNits {
            rows.append(HardwareProfile.Row(id: "面板峰值亮度", value: "\(nits) nits"))
        }
        return rows
    }

    private func group(_ title: String, rows: [HardwareProfile.Row],
                       footnote: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(Type.text(12, .semibold))
                .foregroundStyle(Skin.inkFaint)
                .padding(.top, 16)
                .padding(.bottom, 4)

            ForEach(rows) { row in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(row.id)
                        .font(Type.text(13))
                        .foregroundStyle(Skin.inkSoft)
                    Spacer(minLength: 8)
                    Text(row.value)
                        .font(Type.num(13, .medium))
                        .foregroundStyle(Skin.ink)
                        .multilineTextAlignment(.trailing)
                }
                .padding(.vertical, 9)
                Rectangle().fill(Skin.hairline.opacity(0.6)).frame(height: 1)
            }

            if let footnote {
                Text(footnote)
                    .font(Type.text(11.5))
                    .foregroundStyle(Skin.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
        }
    }

    private func cameraBlock(_ profile: HardwareProfile) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("摄像头")
                .font(Type.text(12, .semibold))
                .foregroundStyle(Skin.inkFaint)
                .padding(.top, 18)
                .padding(.bottom, 4)

            ForEach(profile.cameras) { camera in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(camera.position)
                        .font(Type.text(13))
                        .foregroundStyle(Skin.inkSoft)
                    Text(camera.kind)
                        .font(Type.text(13, .medium))
                        .foregroundStyle(Skin.ink)
                    Spacer(minLength: 8)
                    Text(camera.maxPhoto)
                        .font(Type.mono(11))
                        .foregroundStyle(Skin.inkFaint)
                }
                .padding(.vertical, 9)
                Rectangle().fill(Skin.hairline.opacity(0.6)).frame(height: 1)
            }

            Text("传感器和模组厂商（索尼 / LG Innotek 之类）同样是系统不公开的：能读到的是镜头类型和最大出图尺寸，不是零件供应商。")
                .font(Type.text(11.5))
                .foregroundStyle(Skin.inkFaint)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
    }
}

extension HardwareProfile {
    var memoryText: String { HardwareProfile.formatBytes(memoryBytes) }
    var diskTotalText: String { HardwareProfile.formatBytes(diskTotalBytes) }

    static func formatBytes(_ value: Int) -> String {
        guard value > 0 else { return "—" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(value))
    }
}
