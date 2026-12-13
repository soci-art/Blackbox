import Foundation

/// What one `.ips` file in `Logs/CrashReporter` turned out to be.
enum LogKind: String, CaseIterable, Sendable {
    case crash
    case jetsam
    case hang
    case other

    var title: String {
        switch self {
        case .crash: return "崩溃"
        case .jetsam: return "内存不足"
        case .hang: return "卡死"
        case .other: return "诊断"
        }
    }

    var symbol: String {
        switch self {
        case .crash: return "exclamationmark.triangle.fill"
        case .jetsam: return "memorychip.fill"
        case .hang: return "hourglass"
        case .other: return "doc.text"
        }
    }
}

/// One parsed log file, reduced to what a list needs to show.
struct LogEvent: Identifiable, Sendable {
    let id: String
    let kind: LogKind
    let date: Date?
    let process: String
    let bundleID: String?
    let headline: String
    let detail: String
    let fileName: String
    let fileSize: Int
    let bugType: String
    /// 原始代号，界面上用来和说明书对照。
    let exceptionType: String
    let signalName: String
    let termination: String

    /// Grouping key: the bundle id when the log names one, the process name
    /// otherwise. Jetsam events frequently arrive with neither, so the file name
    /// is the last resort and keeps them out of one anonymous bucket.
    var groupKey: String { bundleID ?? process }
}

/// One file on disk, whether or not it turned into an event.
/// Nothing is dropped quietly: an unparseable report still appears here.
struct LogFile: Identifiable, Sendable {
    let id: String          // 完整路径
    let name: String
    let folder: String      // "" 或 "Retired"
    let kind: LogKind
    let label: String       // 崩溃 / 内存不足 / 卡死 / 诊断 / 电池日志
    let date: Date?
    let size: Int
    let process: String
    let bugType: String
    let parsed: Bool
}

/// Everything known about one app.
struct AppSummary: Identifiable, Sendable {
    let id: String
    let name: String
    let bundleID: String?
    var counts: [LogKind: Int] = [:]
    var lastSeen: Date?
    var totalBytes: Int = 0

    var total: Int { counts.values.reduce(0, +) }
    var crashes: Int { counts[.crash] ?? 0 }
    var jetsams: Int { counts[.jetsam] ?? 0 }
    var hangs: Int { counts[.hang] ?? 0 }

    /// One line for the row: only the kinds that actually happened.
    var breakdown: String {
        var parts: [String] = []
        if crashes > 0 { parts.append("崩溃 \(crashes)") }
        if jetsams > 0 { parts.append("内存 \(jetsams)") }
        if hangs > 0 { parts.append("卡死 \(hangs)") }
        let others = counts[.other] ?? 0
        if others > 0 { parts.append("其他 \(others)") }
        return parts.isEmpty ? "无" : parts.joined(separator: " · ")
    }
}

/// The whole scan, as one value the view can render.
struct LogReport: Sendable {
    var events: [LogEvent] = []
    var apps: [AppSummary] = []
    var filesSeen = 0
    var filesParsed = 0
    var filesFailed = 0
    var bytesRead = 0
    var oldest: Date?
    var newest: Date?
    var log: [String] = []
    var error: String?
    /// `Analytics-*` 那一批日更日志，电池遥测从它们里读。
    var analyticsFiles = 0
    var files: [LogFile] = []
    var battery: BatteryReading?

    var crashCount: Int { events.filter { $0.kind == .crash }.count }
    var jetsamCount: Int { events.filter { $0.kind == .jetsam }.count }
    var hangCount: Int { events.filter { $0.kind == .hang }.count }
}
