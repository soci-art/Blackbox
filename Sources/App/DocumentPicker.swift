import SwiftUI
import UniformTypeIdentifiers

/// `fileImporter` 是「拷贝模式」，选文件夹时系统拷不动，点了没有任何反应。
/// 所以这里直接用 `UIDocumentPickerViewController(asCopy: false)`：只拿引用，
/// 由调用方自己开安全作用域去读。文件夹、单文件、包都能选。
struct DocumentPicker: UIViewControllerRepresentable {
    let types: [UTType]
    var allowsMultiple = false
    let onPick: ([URL]) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
        picker.allowsMultipleSelection = allowsMultiple
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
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
