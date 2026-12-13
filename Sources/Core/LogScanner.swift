import Foundation

/// Reads every diagnostic file iOS keeps for "分析数据" — and reports on all of
/// them, not only the ones that turned into an event.
///
/// ## Where the files are
///
/// `/private/var/mobile/Library/Logs/CrashReporter` is what Settings → Privacy &
/// Security → Analytics & Improvements lists. `Retired/` holds the rotated ones.
/// Access comes from one `hd_grant_path("/private/var/mobile/Library")` — the
/// same call BattLab makes — after which Foundation reads the tree normally.
///
/// ## The `.ips` shape
///
/// Two JSON documents in one file: a header line (`bug_type`, `timestamp`,
/// `app_name`), a blank line, then the report. `bug_type` decides what it is —
/// 298 is a Jetsam event, 109/210 a crash, 309 a hang — and the report half
/// names the process.
///
/// ## Nothing gets dropped quietly
///
/// A device can hold thousands of these. Every one of them becomes a `LogFile`
/// entry even when the body cannot be parsed, so the file list is a complete
/// inventory rather than a filtered view. Only the files that do parse become
/// events, and the two counts are reported separately.
enum LogScanner {
    static let crashReporterDir = "/private/var/mobile/Library/Logs/CrashReporter"
    static let libraryDir = "/private/var/mobile/Library"

    /// Per-file ceiling for reading. Header and body both live at the top of the
    /// file; a pathological multi-hundred-megabyte report is not worth the I/O.
    static let maximumFileBytes = 2 * 1024 * 1024

    /// How many files to open. High enough that a normal device is complete;
    /// the report says how many were skipped when it is not.
    static let maximumFiles = 3000

    // MARK: - Access

    /// Make sure the logs can be read, granting the whole Library once.
    static func ensureAccess(log: (String) -> Void) -> String? {
        let manager = FileManager.default
        if manager.isReadableFile(atPath: crashReporterDir) {
            log("可直接读取 \(crashReporterDir)")
            return nil
        }
        log("需要授权：先 grant \(libraryDir)")
        let result = hd_grant_path(libraryDir) as? [String: Any]
        if result?["ok"] as? Bool == true {
            log("grant ok \(libraryDir)")
            if manager.isReadableFile(atPath: crashReporterDir) { return nil }
            return "已授权 Library，但 CrashReporter 仍不可读（目录为空或权限不足）"
        }
        let detail = (result?["detail"] as? String) ?? (result?["error"] as? String) ?? "未知原因"
        log("grant 失败：\(detail)")
        return "无法取得分析日志的读取权限：\(detail)"
    }

    // MARK: - Scan

    private struct Entry {
        let path: String
        let name: String
        let folder: String
        let size: Int
        let modified: Date
    }

    static func scan(log: (String) -> Void) -> LogReport {
        var report = LogReport()
        func emit(_ line: String) {
            report.log.append(line)
            log(line)
        }

        if let failure = ensureAccess(log: emit) {
            report.error = failure
            return report
        }

        let manager = FileManager.default
        var entries: [Entry] = []
        var analytics: [Entry] = []

        for (folder, directory) in [("", crashReporterDir),
                                    ("Retired", (crashReporterDir as NSString).appendingPathComponent("Retired"))] {
            guard let names = try? manager.contentsOfDirectory(atPath: directory) else {
                emit("\(directory)：列不出目录")
                continue
            }
            var accepted = 0
            for name in names {
                guard name.hasSuffix(".ips") || name.hasSuffix(".synced") else { continue }
                let path = (directory as NSString).appendingPathComponent(name)
                let attributes = try? manager.attributesOfItem(atPath: path)
                let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0
                let modified = (attributes?[.modificationDate] as? Date) ?? Date.distantPast
                let entry = Entry(path: path, name: name, folder: folder, size: size, modified: modified)
                if name.hasPrefix("Analytics-") {
                    analytics.append(entry)
                } else {
                    entries.append(entry)
                }
                accepted += 1
            }
            emit("\(directory)：\(names.count) 项，可用 \(accepted) 份")
        }

        // 大盘日志只给电池用，不进事件列表。
        report.analyticsFiles = analytics.count
        if !analytics.isEmpty {
            report.battery = BatteryReader.read(paths: analytics.map(\.path), log: emit)
        }

        report.filesSeen = entries.count
        guard !entries.isEmpty else {
            if report.battery == nil {
                report.error = "CrashReporter 里没有诊断文件。请确认「设置 → 隐私与安全性 → 分析与改进 → 共享 iPhone 分析」已开启。"
            }
            return report
        }

        // Newest first, by修改时间：文件名的大小写和前缀会误导排序。
        entries.sort { $0.modified > $1.modified }
        let selected = Array(entries.prefix(maximumFiles))
        if entries.count > selected.count {
            emit("只读了最近 \(selected.count)/\(entries.count) 份")
        }

        let lock = NSLock()
        var events: [LogEvent] = []
        var files: [LogFile] = []
        var failed = 0
        var bytes = 0

        let started = CFAbsoluteTimeGetCurrent()
        DispatchQueue.concurrentPerform(iterations: selected.count) { index in
            let entry = selected[index]
            let parsed = parse(entry: entry)
            lock.lock()
            files.append(parsed.file)
            if let event = parsed.event {
                events.append(event)
                bytes += min(entry.size, maximumFileBytes)
            } else {
                failed += 1
            }
            lock.unlock()
        }
        let elapsed = Int((CFAbsoluteTimeGetCurrent() - started) * 1000)
        emit("读 \(selected.count) 份，成功 \(selected.count - failed) 份，失败 \(failed) 份，用时 \(elapsed) ms")

        report.filesParsed = events.count
        report.filesFailed = failed
        report.bytesRead = bytes
        report.events = events.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        report.files = files.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        report.apps = summarise(events)
        report.oldest = events.compactMap(\.date).min()
        report.newest = events.compactMap(\.date).max()
        emit("按 app 归类 \(report.apps.count) 个，事件 \(events.count) 条，文件 \(files.count) 份")
        return report
    }

    private static func summarise(_ events: [LogEvent]) -> [AppSummary] {
        var byKey: [String: AppSummary] = [:]
        for event in events {
            let key = event.groupKey
            var summary = byKey[key] ?? AppSummary(id: key,
                                                   name: event.process.isEmpty ? key : event.process,
                                                   bundleID: event.bundleID)
            summary.counts[event.kind, default: 0] += 1
            summary.totalBytes += event.fileSize
            if let date = event.date, (summary.lastSeen ?? .distantPast) < date {
                summary.lastSeen = date
            }
            byKey[key] = summary
        }
        return byKey.values.sorted {
            if $0.total != $1.total { return $0.total > $1.total }
            return ($0.lastSeen ?? .distantPast) > ($1.lastSeen ?? .distantPast)
        }
    }

    // MARK: - One file

    struct Parsed {
        let event: LogEvent?
        let file: LogFile
    }

    private static func parse(entry: Entry) -> Parsed {
        let data = readHead(path: entry.path, size: entry.size)

        // Header line, then everything after the first newline.
        guard let data, let newline = data.firstIndex(of: 0x0A),
              let header = (try? JSONSerialization.jsonObject(with: data[data.startIndex..<newline])) as? [String: Any]
        else {
            let kind = kindForName(entry.name) ?? .other
            return Parsed(event: nil,
                          file: LogFile(id: entry.path, name: entry.name, folder: entry.folder,
                                        kind: kind, label: label(for: kind, name: entry.name),
                                        date: entry.modified, size: entry.size, process: "-",
                                        bugType: "?", parsed: false))
        }

        let bodyData = data[data.index(after: newline)...]
        let body = (try? JSONSerialization.jsonObject(with: bodyData)) as? [String: Any] ?? [:]

        let bugType = (header["bug_type"] as? String)
            ?? (header["bug_type"] as? NSNumber).map { $0.stringValue } ?? "?"
        // 文件名比 bug_type 更直白（JetsamEvent- 就是内存不足），两边对不上时以文件名为准。
        let kind = kindForName(entry.name) ?? kindFor(bugType: bugType, body: body)

        let bundleID = (body["bundleInfo"] as? [String: Any])?["CFBundleIdentifier"] as? String
            ?? (header["bundleInfo"] as? [String: Any])?["CFBundleIdentifier"] as? String

        func clean(_ value: String?) -> String? {
            guard let value, !value.isEmpty, value != "-", value != "?" else { return nil }
            return value
        }
        let process = clean(body["procName"] as? String)
            ?? clean((body["process"] as? [String: Any])?["name"] as? String)
            ?? clean((body["incident"] as? [String: Any])?["procName"] as? String)
            ?? clean(header["app_name"] as? String)
            ?? clean(header["name"] as? String)
            ?? clean(jetsamVictim(body))
            ?? clean(entry.name.split(separator: "-").first.map(String.init))
            ?? "未知进程"

        let date = parseDate(header["timestamp"] as? String)
            ?? parseDate(body["captureTime"] as? String)
            ?? parseDate(body["date"] as? String)
            ?? entry.modified

        let exception = (body["exception"] as? [String: Any])?["type"] as? String ?? ""
        let signalName = (body["exception"] as? [String: Any])?["signal"] as? String ?? ""
        let termination = ((body["termination"] as? [String: Any])?["namespace"] as? String)
            ?? ((body["termination"] as? [String: Any])?["indicator"] as? String) ?? ""

        let (headline, detail) = describe(kind: kind, bugType: bugType, body: body)

        let event = LogEvent(id: (header["incident_id"] as? String) ?? entry.name,
                             kind: kind,
                             date: date,
                             process: process,
                             bundleID: bundleID,
                             headline: headline,
                             detail: detail,
                             fileName: entry.name,
                             fileSize: entry.size,
                             bugType: bugType,
                             exceptionType: exception,
                             signalName: signalName,
                             termination: termination)

        return Parsed(event: event,
                      file: LogFile(id: entry.path, name: entry.name, folder: entry.folder,
                                    kind: kind, label: label(for: kind, name: entry.name),
                                    date: date, size: entry.size, process: process,
                                    bugType: bugType, parsed: true))
    }

    /// 只读文件头部：够取到 header 行和报告开头那一段。
    private static func readHead(path: String, size: Int) -> Data? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        let length = min(size == 0 ? maximumFileBytes : size, maximumFileBytes)
        let data = handle.readData(ofLength: length)
        return data.isEmpty ? nil : data
    }

    // MARK: - 归类

    /// 文件名前缀往往比 bug_type 更准：`JetsamEvent-*` 一定是内存不足。
    private static func kindForName(_ name: String) -> LogKind? {
        let lower = name.lowercased()
        if lower.hasPrefix("jetsamevent") { return .jetsam }
        if lower.hasPrefix("panic") || lower.hasPrefix("stack") { return .other }
        return nil
    }

    static func label(for kind: LogKind, name: String) -> String {
        if name.hasPrefix("Analytics-") { return "电池日志" }
        switch kind {
        case .crash: return "崩溃"
        case .jetsam: return "内存不足"
        case .hang: return "卡死"
        case .other: return "诊断"
        }
    }

    private static func kindFor(bugType: String, body: [String: Any]) -> LogKind {
        switch bugType {
        case "298": return .jetsam
        case "309", "288", "308": return .hang
        case "109", "210", "211": return .crash
        default:
            if body["largestProcess"] != nil || body["memoryStatus"] != nil { return .jetsam }
            if body["exception"] != nil { return .crash }
            return .other
        }
    }

    /// Which process the kernel killed. `states` carries `jettisoned` for exactly
    /// one entry; `largestProcess` is the fallback when the list is trimmed.
    private static func jetsamVictim(_ body: [String: Any]) -> String? {
        if let processes = body["processes"] as? [[String: Any]] {
            for process in processes {
                let states = (process["states"] as? [String]) ?? []
                if states.contains(where: { $0.lowercased().contains("jettison") }) {
                    return process["name"] as? String
                }
            }
        }
        if let reason = body["reason"] as? String, reason.contains(":") {
            return reason.split(separator: ":").last.map { String($0).trimmingCharacters(in: .whitespaces) }
        }
        return body["largestProcess"] as? String
    }

    private static func describe(kind: LogKind, bugType: String,
                                 body: [String: Any]) -> (String, String) {
        switch kind {
        case .crash:
            let exception = body["exception"] as? [String: Any]
            let type = (exception?["type"] as? String) ?? "崩溃"
            let signal = (exception?["signal"] as? String) ?? ""
            let subtype = (exception?["subtype"] as? String) ?? ""
            let termination = body["termination"] as? [String: Any]
            let indicator = (termination?["indicator"] as? String) ?? ""
            let headline = signal.isEmpty ? type : "\(type) (\(signal))"
            return (headline, [subtype, indicator].filter { !$0.isEmpty }.joined(separator: " · "))
        case .jetsam:
            let reason = (body["reason"] as? String) ?? ""
            let memory = body["memoryStatus"] as? [String: Any]
            let largest = (memory?["largestProcess"] as? String) ?? (body["largestProcess"] as? String) ?? ""
            var parts: [String] = []
            if !reason.isEmpty { parts.append(reason) }
            if let pages = memory?["memoryPages"] as? [String: Any] {
                let free = (pages["free"] as? NSNumber)?.intValue
                let wired = (pages["wired"] as? NSNumber)?.intValue
                if let free, let wired {
                    parts.append("空闲 \(free * 16 / 1024) MB · 常驻 \(wired * 16 / 1024) MB")
                }
            }
            if !largest.isEmpty { parts.append("占用最高 \(largest)") }
            return ("内存不足 (\(reason.isEmpty ? bugType : reason))", parts.joined(separator: " · "))
        case .hang:
            let threads = (body["threads"] as? [[String: Any]])?.count ?? 0
            return ("卡死 (bug \(bugType))", threads > 0 ? "\(threads) 个线程" : "")
        case .other:
            return ("诊断 \(bugType)", "")
        }
    }

    private static func parseDate(_ text: String?) -> Date? {
        guard let text, !text.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for shape in ["yyyy-MM-dd HH:mm:ss.SS Z", "yyyy-MM-dd HH:mm:ss Z",
                      "yyyy-MM-dd HH:mm:ss.SS", "yyyy-MM-dd HH:mm:ss"] {
            formatter.dateFormat = shape
            if let date = formatter.date(from: text) { return date }
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: text) { return date }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: text)
    }
}
