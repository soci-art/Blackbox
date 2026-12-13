import Foundation

/// Reads every diagnostic file iOS keeps for "分析数据" and groups it by app.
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
/// names the process. Only the head of each file is needed, so a size cap keeps
/// a corrupt multi-hundred-megabyte log from becoming a problem.
enum LogScanner {
    static let crashReporterDir = "/private/var/mobile/Library/Logs/CrashReporter"
    static let libraryDir = "/private/var/mobile/Library"

    /// Per-file ceiling. Jetsam reports with full process lists run to a few
    /// megabytes; nothing useful lives past this.
    static let maximumFileBytes = 4 * 1024 * 1024

    /// How many files to parse. The point is a health summary, not an archive.
    static let maximumFiles = 400

    private static let headerKeys = ["bug_type", "timestamp", "app_name", "name",
                                     "incident_id", "os_version"]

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
        var paths: [String] = []
        var analytics: [String] = []
        for directory in [crashReporterDir,
                          (crashReporterDir as NSString).appendingPathComponent("Retired")] {
            guard let names = try? manager.contentsOfDirectory(atPath: directory) else {
                emit("\(directory)：列不出目录")
                continue
            }
            // `Analytics-*` 是每天一份的汇总，装的是电池遥测，不是单个 app 的事故，
            // 所以单独走电池那条线，不进事件列表。
            let daily = names.filter {
                $0.hasPrefix("Analytics-") && ($0.hasSuffix(".ips") || $0.hasSuffix(".synced"))
            }
            let diagnostics = names.filter { name in
                guard name.hasSuffix(".ips") || name.hasSuffix(".synced") else { return false }
                return !name.hasPrefix("Analytics-")
            }
            emit("\(directory)：\(names.count) 项，诊断 \(diagnostics.count)，日更 \(daily.count)")
            for name in diagnostics { paths.append((directory as NSString).appendingPathComponent(name)) }
            for name in daily { analytics.append((directory as NSString).appendingPathComponent(name)) }
        }
        report.analyticsFiles = analytics.count

        if !analytics.isEmpty {
            report.battery = BatteryReader.read(paths: analytics, log: emit)
        }

        report.filesSeen = paths.count
        guard !paths.isEmpty else {
            if report.battery == nil {
                report.error = "CrashReporter 里没有诊断文件。请确认「设置 → 隐私与安全性 → 分析与改进 → 共享 iPhone 分析」已开启。"
            }
            return report
        }

        // Newest first: a device with a thousand retired logs should summarise
        // recent history, not a year-old one.
        paths.sort { $0 > $1 }
        let selected = Array(paths.prefix(maximumFiles))
        if paths.count > selected.count {
            emit("只解析最近 \(selected.count)/\(paths.count) 个文件")
        }

        let lock = NSLock()
        var events: [LogEvent] = []
        var failures = 0
        var bytes = 0

        let started = CFAbsoluteTimeGetCurrent()
        DispatchQueue.concurrentPerform(iterations: selected.count) { index in
            let path = selected[index]
            let size = (try? manager.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
            guard let event = parse(path: path, size: size) else {
                lock.lock(); failures += 1; lock.unlock()
                return
            }
            lock.lock()
            events.append(event)
            bytes += min(size, maximumFileBytes)
            lock.unlock()
        }
        let elapsed = Int((CFAbsoluteTimeGetCurrent() - started) * 1000)
        emit("解析 \(selected.count) 个文件，用时 \(elapsed) ms，失败 \(failures)")

        report.filesParsed = events.count
        report.filesFailed = failures
        report.bytesRead = bytes
        report.events = events.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        report.apps = summarise(events)
        report.oldest = events.compactMap(\.date).min()
        report.newest = events.compactMap(\.date).max()
        emit("按 app 归类 \(report.apps.count) 个，事件 \(events.count) 条")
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

    /// Parse the head of one `.ips`. Returns nil when the file does not look like
    /// a JSON diagnostic at all.
    static func parse(path: String, size: Int) -> LogEvent? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        let data = handle.readData(ofLength: min(size == 0 ? maximumFileBytes : size,
                                                maximumFileBytes))
        guard !data.isEmpty else { return nil }

        // Header line, then everything after the first newline.
        guard let newline = data.firstIndex(of: 0x0A) else { return nil }
        let headerData = data[data.startIndex..<newline]
        let bodyData = data[data.index(after: newline)...]

        guard let header = (try? JSONSerialization.jsonObject(with: headerData)) as? [String: Any],
              header["bug_type"] != nil || header["timestamp"] != nil
                || header["app_name"] != nil else {
            // 不是两段式 JSON 的东西（旧式 .log、被截断的文件）不算事件。
            return nil
        }
        let body = (try? JSONSerialization.jsonObject(with: bodyData)) as? [String: Any] ?? [:]

        let bugType = (header["bug_type"] as? String)
            ?? (header["bug_type"] as? NSNumber).map { $0.stringValue } ?? "?"
        let kind = kindFor(bugType: bugType, body: body)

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
            ?? clean((path as NSString).lastPathComponent.split(separator: "-").first.map(String.init))
            ?? "未知进程"

        let date = parseDate(header["timestamp"] as? String)
            ?? parseDate(body["captureTime"] as? String)
            ?? parseDate(body["date"] as? String)

        let (headline, detail) = describe(kind: kind, bugType: bugType, body: body)
        let exception = (body["exception"] as? [String: Any])?["type"] as? String ?? ""
        let signalName = (body["exception"] as? [String: Any])?["signal"] as? String ?? ""
        let termination = ((body["termination"] as? [String: Any])?["namespace"] as? String)
            ?? ((body["termination"] as? [String: Any])?["indicator"] as? String) ?? ""

        return LogEvent(id: (header["incident_id"] as? String) ?? (path as NSString).lastPathComponent,
                        kind: kind,
                        date: date,
                        process: process,
                        bundleID: bundleID,
                        headline: headline,
                        detail: detail,
                        fileName: (path as NSString).lastPathComponent,
                        fileSize: size,
                        bugType: bugType,
                        exceptionType: exception,
                        signalName: signalName,
                        termination: termination)
    }

    private static func kindFor(bugType: String, body: [String: Any]) -> LogKind {
        switch bugType {
        case "298": return .jetsam
        case "309", "288", "308": return .hang
        case "109", "210", "211": return .crash
        default:
            // Some systems write the reason only in the body.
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
            let headline = "卡死 (bug \(bugType))"
            return (headline, threads > 0 ? "\(threads) 个线程" : "")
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
