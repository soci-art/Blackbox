import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 直接向 UIKit 要选择器，不经过 SwiftUI 的 sheet / fullScreenCover。
///
/// 在 LiveContainer 这类宿主里，SwiftUI 的二次呈现经常静默失败——按钮点了没反应，
/// 其实就是「没弹出来」。这里从当前最顶层的 view controller 直接 present，
/// 失败也返回 false，界面就能如实说「系统没给出选择器」。
enum DocumentPicker {
    enum Mode {
        case copy      // 文件：系统复制进沙盒，最稳
        case inPlace   // 文件夹：只能拿引用
    }

    private static var retained: Delegate?

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var controller = window?.rootViewController
        while let presented = controller?.presentedViewController {
            controller = presented
        }
        return controller
    }

    @discardableResult
    static func present(types: [UTType], mode: Mode, onPick: @escaping ([URL]) -> Void) -> Bool {
        guard let host = topViewController() else { return false }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types,
                                                    asCopy: mode == .copy)
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        let delegate = Delegate(onPick: onPick)
        retained = delegate
        picker.delegate = delegate
        host.present(picker, animated: true)
        return true
    }

    final class Delegate: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void

        init(onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController,
                            didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onPick([])
        }
    }
}
