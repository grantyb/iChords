import SwiftUI
import UniformTypeIdentifiers

/// Wraps UIDocumentPickerViewController for saving a new copy of a file or choosing an existing one.
struct DocumentPicker: UIViewControllerRepresentable {
    enum Mode: Identifiable {
        case export(URL)
        case open
        case openFolder

        var id: String {
            switch self {
            case .export: "export"
            case .open: "open"
            case .openFolder: "openFolder"
            }
        }
    }

    let mode: Mode
    let onPick: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker: UIDocumentPickerViewController
        switch mode {
        case .export(let url): picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        case .open: picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: false)
        case .openFolder: picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        }
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        init(onPick: @escaping (URL) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPick(url) }
        }
    }
}
