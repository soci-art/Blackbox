import Foundation

/// 日志里那些编号和人话之间的对照表。
///
/// `.ips` 里能见到三类代号：`bug_type`（事故类型）、`exception.type` 与
/// `signal`（进程怎么死的）、`termination.namespace`（谁下的手）。
/// 这些字符串本身在界面上毫无意义，所以统一在这里翻译一次，界面和说明书共用。
enum LogCode {
    struct Note: Identifiable {
        let id: String
        let meaning: String
    }

    // MARK: 事故编号

    static let incidents: [Note] = [
        Note(id: "109", meaning: "应用崩溃。进程异常退出，带完整线程栈"),
        Note(id: "210", meaning: "应用崩溃，附更多现场（旧式编号）"),
        Note(id: "211", meaning: "应用崩溃，崩溃报告的另一个版本"),
        Note(id: "288", meaning: "自旋：进程长时间占满 CPU 不放手，被系统采样后终止"),
        Note(id: "298", meaning: "内存不足（Jetsam）：内存吃紧时系统按优先级杀掉进程"),
        Note(id: "308", meaning: "卡死：进程无响应，系统抓了一份现场栈"),
        Note(id: "309", meaning: "卡死：主线程长时间不响应，被判定挂起"),
        Note(id: "202", meaning: "诊断：系统定期抓的运行现场（stackshot）。它记录当时谁在占资源，不是某次崩溃的结论"),
        Note(id: "211", meaning: "崩溃：crash 报告的另一种落盘"),
    ]

    static func incident(_ code: String) -> String? {
        incidents.first { $0.id == code }?.meaning
    }

    // MARK: 异常类型

    static let exceptions: [Note] = [
        Note(id: "EXC_BAD_ACCESS", meaning: "野指针：访问了已经释放或非法的内存"),
        Note(id: "EXC_CRASH", meaning: "主动终止：未捕获的异常或断言失败"),
        Note(id: "EXC_BAD_INSTRUCTION", meaning: "非法指令：nil 强解包、数组越界这类 Swift 陷阱"),
        Note(id: "EXC_BREAKPOINT", meaning: "断点或运行时 trap：代码走到不该走到的地方"),
        Note(id: "EXC_GUARD", meaning: "越权：动了受系统保护的对象，例如关掉别人的文件描述符"),
        Note(id: "EXC_RESOURCE", meaning: "超限：超出 CPU、内存或唤醒次数配额"),
        Note(id: "EXC_WATCHDOG", meaning: "看门狗：启动或响应超时，被系统直接杀掉"),
    ]

    static func exception(_ type: String) -> String? {
        guard !type.isEmpty else { return nil }
        return exceptions.first { $0.id == type.uppercased() }?.meaning
    }

    // MARK: 信号

    static let signals: [Note] = [
        Note(id: "SIGSEGV 11", meaning: "段错误：踩到了不属于自己的内存"),
        Note(id: "SIGBUS 10", meaning: "总线错误：内存对齐或映射出了问题"),
        Note(id: "SIGABRT 6", meaning: "主动 abort：程序自己结束了进程"),
        Note(id: "SIGKILL 9", meaning: "被系统强杀：常见于看门狗和内存压力"),
        Note(id: "SIGTERM 15", meaning: "收到终止请求后退出"),
        Note(id: "SIGILL 4", meaning: "执行了非法指令"),
        Note(id: "SIGTRAP 5", meaning: "陷入陷阱指令，通常是调试断点"),
    ]

    static func signal(_ name: String, number: String = "") -> String? {
        let key = name.uppercased()
        guard !key.isEmpty else { return nil }
        return signals.first { $0.id.hasPrefix(key) }?.meaning
    }

    // MARK: 谁下的手

    static let terminations: [Note] = [
        Note(id: "FRONTBOARD", meaning: "前台看门狗：界面长时间没响应，被 SpringBoard 判定卡死"),
        Note(id: "WATCHDOG", meaning: "系统看门狗：超时未响应"),
        Note(id: "JETSAM", meaning: "内存压力：系统为了腾内存把它杀了"),
        Note(id: "SIGNAL", meaning: "收到信号退出"),
        Note(id: "CODESIGNING", meaning: "签名校验失败，进程被拒绝加载"),
    ]

    static func termination(_ namespace: String) -> String? {
        guard !namespace.isEmpty else { return nil }
        return terminations.first { $0.id == namespace.uppercased() }?.meaning
    }

    // MARK: 给一条记录的一句话

    static func meaning(bugType: String,
                        exceptionType: String,
                        signalName: String,
                        terminationNamespace: String) -> String? {
        if let text = exception(exceptionType) { return text }
        if let text = termination(terminationNamespace) { return text }
        if let text = incident(bugType) { return text }
        if let text = signal(signalName) { return text }
        if !bugType.isEmpty, bugType != "?" {
            return "系统诊断报告（bug_type \(bugType)）：这份文件里没有崩溃类型字段，只能按现场内容读"
        }
        return nil
    }
}
