import SwiftUI

// MARK: - 设备：主屏那一段

struct HardwareSection: View {
    let profile: HardwareProfile
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("设备")
                        .font(Type.text(13, .semibold))
                        .foregroundStyle(Skin.inkSoft)
                    Spacer()
                    Text(profile.marketingName)
                        .font(Type.mono(10))
                        .foregroundStyle(Skin.inkFaint)
                }
                .padding(.bottom, 10)

                Rectangle().fill(Skin.hairline).frame(height: 1)

                row("型号", profile.modelID)
                row("系统", profile.system)
                row("屏幕", "\(profile.screenPixels) · \(profile.screenRefresh)")
                row("内存 / 存储", "\(profile.memoryText) / \(profile.diskTotalText)")
            }
            .padding(.bottom, 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("设备 \(profile.marketingName)")
    }

    private func row(_ label: String, _ value: String) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label)
                    .font(Type.text(12.5))
                    .foregroundStyle(Skin.inkSoft)
                Spacer(minLength: 8)
                Text(value)
                    .font(Type.num(12.5, .medium))
                    .foregroundStyle(Skin.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.vertical, 9)
            Rectangle().fill(Skin.hairline.opacity(0.6)).frame(height: 1)
        }
    }
}

// MARK: - 设备：详情

struct HardwareDetailView: View {
    let profile: HardwareProfile

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .top) {
            Skin.paper.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    block("机型", rows: profile.modelRows)
                    block("屏幕", rows: profile.displayRows, footnote: "面板是哪家厂（BOE / 三星 / LG）不在用户态可读的范围里：它只存在于内核的 IORegistry 对象，没有对应文件，也没有公开 API。")
                    if !profile.cameras.isEmpty {
                        cameraBlock
                    }
                    block("存储", rows: profile.storageRows)
                    Spacer(minLength: 40)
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

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(profile.marketingName)
                .font(Type.serif(27))
                .foregroundStyle(Skin.ink)
                .padding(.trailing, 44)
            Text(profile.modelID)
                .font(Type.mono(10.5))
                .foregroundStyle(Skin.inkFaint)
            Text("只读：这些数字来自系统本身的接口，不联网、不改动任何东西。")
                .font(Type.text(12))
                .foregroundStyle(Skin.inkFaint)
                .padding(.top, 4)
        }
        .padding(.bottom, 18)
    }

    private func block(_ title: String, rows: [HardwareProfile.Row],
                       footnote: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(Type.text(12, .semibold))
                .foregroundStyle(Skin.inkFaint)
                .padding(.top, 14)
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

    private var cameraBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("摄像头")
                .font(Type.text(12, .semibold))
                .foregroundStyle(Skin.inkFaint)
                .padding(.top, 16)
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
