import UIKit

/// 试一次打开「设置 → 隐私与安全性 → 分析与改进」。
///
/// 第三方 app 从 iOS 10 起就被系统挡住了 `App-Prefs:` 这类深链，所以这里先
/// `canOpenURL` 问一次：能开就给按钮，不能开就什么都不显示，界面下面照常写
/// 手动路径。装作能跳反而更糟。
enum SettingsLink {
    static var analytics: URL? {
        let candidates = [
            "App-Prefs:root=Privacy&path=ANALYTICS",
            "App-Prefs:root=PRIVACY&path=ANALYTICS",
            "prefs:root=Privacy&path=ANALYTICS",
        ]
        return candidates.compactMap(URL.init(string:)).first { UIApplication.shared.canOpenURL($0) }
    }
}
