import AVFoundation
import Foundation
import UIKit

/// 这台机器上「不越狱、不联网」能拿到的那部分硬件事实。
///
/// 边界要说清楚：
/// - 屏幕的分辨率、刷新率、色域能读；**面板是哪家厂（BOE / 三星 / LG）读不到**。
///   那个值只在 IORegistry 的内核对象里，用户态没有文件、没有 API，靠序列号查服务也拿不到机型级结论。
/// - 摄像头的数量、位置、镜头类型、最大出图能读；**传感器和模组厂商读不到**（苹果不公开，iPhone 传感器多为索尼定制件）。
/// 所以这里只写能确证的东西，读不到的字段在界面上直接写明「读不到」，不拿型号去猜。
struct HardwareProfile {
    struct Row: Identifiable {
        let id: String
        let value: String
    }

    struct Camera: Identifiable {
        let id: String
        let position: String
        let kind: String
        let maxPhoto: String
    }

    var marketingName: String
    var modelID: String
    var system: String
    var kernel: String

    var memoryBytes: Int
    var diskTotalBytes: Int
    var diskFreeBytes: Int

    var screenPoints: String
    var screenPixels: String
    var screenScale: String
    var screenRefresh: String
    var screenGamut: String

    var cameras: [Camera]
    var thermal: String

    var modelRows: [Row]
    var displayRows: [Row]
    var storageRows: [Row]

    static func read() -> HardwareProfile {
        let model = sysctlText("hw.machine") ?? "未知"
        let memory = sysctlInt("hw.memsize") ?? Int(ProcessInfo.processInfo.physicalMemory)
        let system = "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)（\(sysctlText("kern.osversion") ?? "—")）"
        let kernel = sysctlText("kern.version")?.components(separatedBy: ":").first ?? "—"

        let screen = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen
            ?? UIScreen.main
        let bounds = screen.bounds
        let native = screen.nativeBounds
        let refresh = screen.maximumFramesPerSecond
        let gamut: String
        switch screen.traitCollection.displayGamut {
        case .P3: gamut = "P3 广色域"
        case .SRGB: gamut = "sRGB"
        default: gamut = "未知"
        }

        let volume = (try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()))
            ?? [:]
        let total = (volume[.systemSize] as? NSNumber)?.intValue ?? 0
        let free = (volume[.systemFreeSize] as? NSNumber)?.intValue ?? 0

        let cameras = discoverCameras()

        let thermal: String
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = "正常"
        case .fair: thermal = "偏热"
        case .serious: thermal = "较热，系统可能降频"
        case .critical: thermal = "过热，已限速"
        @unknown default: thermal = "未知"
        }

        let profile = HardwareProfile(
            marketingName: DeviceNames.marketing(model),
            modelID: model,
            system: system,
            kernel: kernel,
            memoryBytes: memory,
            diskTotalBytes: total,
            diskFreeBytes: free,
            screenPoints: "\(Int(bounds.width)) × \(Int(bounds.height)) pt",
            screenPixels: "\(Int(native.width)) × \(Int(native.height)) px",
            screenScale: String(format: "@%.0fx", screen.scale),
            screenRefresh: refresh > 60 ? "\(refresh) Hz" : "60 Hz",
            screenGamut: gamut,
            cameras: cameras,
            thermal: thermal,
            modelRows: [],
            displayRows: [],
            storageRows: []
        )

        return profile.filled()
    }

    private func filled() -> HardwareProfile {
        var copy = self
        copy.modelRows = [
            Row(id: "机型", value: marketingName),
            Row(id: "型号标识", value: modelID),
            Row(id: "系统", value: system),
            Row(id: "内核", value: kernel),
            Row(id: "内存", value: bytes(memoryBytes)),
            Row(id: "热状态", value: thermal),
        ]
        copy.displayRows = [
            Row(id: "逻辑尺寸", value: screenPoints),
            Row(id: "物理像素", value: screenPixels),
            Row(id: "缩放", value: screenScale),
            Row(id: "刷新率", value: screenRefresh),
            Row(id: "色域", value: screenGamut),
            Row(id: "面板厂商", value: "读不到"),
        ]
        copy.storageRows = [
            Row(id: "总容量", value: bytes(diskTotalBytes)),
            Row(id: "可用", value: bytes(diskFreeBytes)),
            Row(id: "已用", value: bytes(max(diskTotalBytes - diskFreeBytes, 0))),
        ]
        return copy
    }

    // MARK: - 摄像头

    private static func discoverCameras() -> [Camera] {
        let types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera,
                                                   .builtInUltraWideCamera,
                                                   .builtInTelephotoCamera,
                                                   .builtInTrueDepthCamera,
                                                   .builtInLiDARDepthCamera]

        let session = AVCaptureDevice.DiscoverySession(deviceTypes: types,
                                                       mediaType: .video,
                                                       position: .unspecified)
        return session.devices.map { device in
            let kind: String
            if device.deviceType == .builtInUltraWideCamera {
                kind = "超广角"
            } else if device.deviceType == .builtInTelephotoCamera {
                kind = "长焦"
            } else if device.deviceType == .builtInTrueDepthCamera {
                kind = "原深感"
            } else if device.deviceType == .builtInLiDARDepthCamera {
                kind = "LiDAR"
            } else {
                kind = device.position == .front ? "前置" : "广角"
            }
            let widest = device.formats.map { format in
                CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            }.max { $0.width * $0.height < $1.width * $1.height }
            let size = widest.map { "\($0.width) × \($0.height)" } ?? "—"
            let position = device.position == .front ? "前置" : (device.position == .back ? "后置" : "其他")
            return Camera(id: device.uniqueID,
                          position: position,
                          kind: kind,
                          maxPhoto: size)
        }
    }

    // MARK: - sysctl

    private static func sysctlText(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let text = String(cString: buffer)
        return text.isEmpty ? nil : text
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }

    private func bytes(_ value: Int) -> String {
        guard value > 0 else { return "—" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(value))
    }
}

/// 型号标识 → 商品名。只收有把握的，查不到的照实显示标识本身。
enum DeviceNames {
    static func marketing(_ model: String) -> String {
        table[model] ?? model
    }

    private static let table: [String: String] = [
        "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12",
        "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
        "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
        "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13",
        "iPhone14,6": "iPhone SE (3rd)", "iPhone14,7": "iPhone 14",
        "iPhone14,8": "iPhone 14 Plus",
        "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
        "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
        "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max",
        "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus",
        "iPhone17,5": "iPhone 16e",
        "iPad13,4": "iPad Pro 11 (M1)", "iPad13,5": "iPad Pro 11 (M1)",
        "iPad13,8": "iPad Pro 12.9 (M1)", "iPad13,9": "iPad Pro 12.9 (M1)",
        "iPad14,3": "iPad Pro 11 (M2)", "iPad14,4": "iPad Pro 11 (M2)",
        "iPad14,5": "iPad Pro 12.9 (M2)", "iPad14,6": "iPad Pro 12.9 (M2)",
        "iPad13,18": "iPad (10th)", "iPad13,19": "iPad (10th)",
        "iPad14,8": "iPad Air 11 (M2)", "iPad14,9": "iPad Air 11 (M2)",
        "iPad14,10": "iPad Air 13 (M2)", "iPad14,11": "iPad Air 13 (M2)",
        "iPad16,3": "iPad Pro 11 (M4)", "iPad16,4": "iPad Pro 11 (M4)",
        "iPad16,5": "iPad Pro 13 (M4)", "iPad16,6": "iPad Pro 13 (M4)",
    ]
}
