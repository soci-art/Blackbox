import SwiftUI

// MARK: - 硬件页

struct HardwareScreen: View {
    let profile: HardwareProfile?
    @Binding var appearance: Appearance

    var body: some View {
        ZStack(alignment: .top) {
            Skin.paper.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if let profile {
                        blocks(profile)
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
            group("屏幕", rows: profile.displayRows,
                  footnote: "面板是哪家厂（BOE / 三星 / LG）不在用户态可读的范围里：它只存在于内核的 IORegistry 对象，没有对应文件，也没有公开 API。这里不按型号去猜。")
            if !profile.cameras.isEmpty { cameraBlock(profile) }
            group("存储", rows: profile.storageRows)
        }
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
