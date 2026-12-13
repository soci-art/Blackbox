import SwiftUI

enum Theme {
    static let background = Color(red: 0.043, green: 0.047, blue: 0.055)
    static let card = Color.white.opacity(0.045)
    static let hairline = Color.white.opacity(0.08)
    static let text = Color(red: 0.925, green: 0.937, blue: 0.945)
    static let dim = Color(red: 0.478, green: 0.541, blue: 0.561)
    static let signal = Color(red: 0.400, green: 0.961, blue: 0.780)
    static let caution = Color(red: 0.961, green: 0.757, blue: 0.361)
    static let refused = Color(red: 0.949, green: 0.396, blue: 0.376)
    static let memory = Color(red: 0.541, green: 0.706, blue: 0.980)

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    static func tone(for kind: LogKind) -> Color {
        switch kind {
        case .crash: return refused
        case .jetsam: return memory
        case .hang: return caution
        case .other: return dim
        }
    }
}
