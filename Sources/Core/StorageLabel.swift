import Foundation

/// 硬盘容量标签，只算一次。
final class StorageLabel {
    static let shared = StorageLabel()
    let total: String

    private init() {
        let values = try? URL(fileURLWithPath: NSHomeDirectory())
            .resourceValues(forKeys: [.volumeTotalCapacityKey])
        let bytes = values?.volumeTotalCapacity ?? 0
        if bytes > 0 {
            let formatter = ByteCountFormatter()
            formatter.countStyle = .decimal
            formatter.allowedUnits = [.useGB, .useTB]
            formatter.includesUnit = true
            total = formatter.string(fromByteCount: Int64(bytes))
        } else {
            total = ""
        }
    }
}
