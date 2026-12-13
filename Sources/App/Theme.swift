import SwiftUI
import UIKit

// MARK: - 颜色
//
// 两套皮肤，同一份语义命名。亮色是「纸 + 墨」，暗色是「石墨 + 暖白」，
// 强调色两边都是飞行记录仪的那种橙——因为这个 app 记的就是出事前的最后一段。

private extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

enum Skin {
    /// 跟随系统的一次性动态色。
    static func c(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    static let paper = c(0xF4F1EA, 0x0F1012)      // 页面底
    static let surface = c(0xFCFAF5, 0x17191C)    // 浮起的一层
    static let ink = c(0x17181A, 0xF2EFE8)        // 主文字
    static let inkSoft = c(0x4E5055, 0xA0A2A7)    // 次要文字
    static let inkFaint = c(0x6A6C72, 0x868A8F)   // 注释、路径、文件名

    static let hairline = c(0x000000, 0xFFFFFF).opacity(0.10)
    static let wash = c(0x000000, 0xFFFFFF).opacity(0.05)

    static let accent = c(0xC2451B, 0xFF6A33)
    static let crash = c(0xAE2A18, 0xFF6F5C)
    static let jetsam = c(0x1E5AA6, 0x74A9FF)
    static let hang = c(0x8A6100, 0xF0B33C)
    static let other = c(0x76787D, 0x8E9196)

    static func tone(_ kind: LogKind) -> Color {
        switch kind {
        case .crash: return crash
        case .jetsam: return jetsam
        case .hang: return hang
        case .other: return other
        }
    }
}

// MARK: - 字体
//
// 三种声音：衬线（这是本子，不是仪表盘）、系统无衬线（读内容）、
// 等宽（路径、文件名、时间戳——真正的数据，不是装饰）。

enum Type {
    static func serif(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    static func num(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight).monospacedDigit()
    }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

// MARK: - 外观

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var symbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - 常量

enum Metric {
    static let margin: CGFloat = 20
    static let maxWidth: CGFloat = 620
    static let corner: CGFloat = 14
}
