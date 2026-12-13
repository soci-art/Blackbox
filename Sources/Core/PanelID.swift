import Foundation

/// 面板 / 配件标识的解码。
///
/// sysdiagnose 的 `ioreg/IODeviceTree.txt` 里有这几个键（本机实测）：
/// - `raw-panel-serial-number` = "G9N2422L2LH14YDA6+A1000…"
/// - `coverglass-serial-number` = "FXV2343410K1V3C9Z…"
/// - `ambient-light-sensor-serial-num` = "03109D430F7F"
///
/// 前三位是面板厂的前缀码。这是社区长期对照出来的经验表，不是 Apple 官方字段，
/// 所以界面上会把「前缀」和「对照结果」分开写，表里没有的只显示原始编号。
enum PanelID {
    static func prefix(_ serial: String) -> String {
        String(serial.prefix(3)).uppercased()
    }

    static func vendor(_ serial: String) -> String? {
        switch prefix(serial) {
        case "G9N", "G9P", "G9Q", "G9T": return "三星显示（Samsung Display）"
        case "GVC", "GVH", "GH3", "GH2", "GHP": return "LG Display"
        case "F7C", "F7F", "F17", "F18", "F19": return "京东方（BOE）"
        default: return nil
        }
    }
}
