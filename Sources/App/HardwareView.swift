import SwiftUI

// MARK: - 硬件页

struct HardwareScreen: View {
    let profile: HardwareProfile?
    @Binding var appearance: Appearance

    @State private var showImport = false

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
            group("机型", rows: profile.modelRows)
            group("屏幕", rows: displayRows(profile),
                  footnote: ImportStore.panelValue() == nil
                    ? "面板厂商要从 sysdiagnose 包里的 ioreg（raw-panel-serial-number）读：下面「导入分析文件」选那个 .tar.gz。这里不按型号去猜。"
                    : "面板来自上次导入的 sysdiagnose：由 raw-panel-serial-number 的前缀对照得出，社区经验表，不是 Apple 官方字段。")
            if !profile.cameras.isEmpty { cameraBlock(profile) }
            group("存储", rows: profile.storageRows)
        }
    }

    /// 面板厂商：sysdiagnose 导进来过就直接写值，没导过才写「读不到」。
    private func displayRows(_ profile: HardwareProfile) -> [HardwareProfile.Row] {
        var rows = profile.displayRows
        if let panel = ImportStore.panelValue() {
            rows = rows.map { $0.id == "面板厂商" ? HardwareProfile.Row(id: $0.id, value: panel) : $0 }
            if let serial = ImportStore.panelSerial() {
                rows.append(HardwareProfile.Row(id: "面板序列号", value: String(serial.prefix(18))))
            }
            if let glass = ImportStore.coverglass() {
                rows.append(HardwareProfile.Row(id: "盖板序列号", value: String(glass.prefix(18))))
            }
            if let light = ImportStore.lightSensor() {
                rows.append(HardwareProfile.Row(id: "光感序列号", value: light))
            }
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
