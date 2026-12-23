#if !EXTENSION
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct NoteImagePasteButton: View {
    let receive: ([NSItemProvider]) -> Void

    var body: some View {
        PasteButton(supportedContentTypes: [.image], payloadAction: receive)
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .tint(Color.primary)
            .frame(width: 44, height: 44)
            .accessibilityLabel(Text("note.pasteImage"))
            .accessibilityIdentifier("note.pasteImage")
    }
}

/// Check the type only while validating the edit menu. Read providers on
/// explicit user paste and let UIKit handle all ordinary text editing.
@MainActor
private enum NotePaste {
    static func offersImages(_ action: Selector) -> Bool {
        action == #selector(UIResponderStandardEditActions.paste(_:)) && UIPasteboard.general.hasImages
    }

    /// The generic UIImage representation may change encoding or strip metadata.
    /// For an explicit single-image paste offer its original data first.
    static func pasteboardImages(into handler: (([NSItemProvider]) -> Void)?) -> Bool {
        guard let handler else { return false }
        let board = UIPasteboard.general
        guard board.hasImages else { return false }
        if board.numberOfItems == 1 {
            let concrete = board.types.filter { id in
                guard let type = UTType(id) else { return false }
                return type.conforms(to: .image) && type.preferredFilenameExtension != nil
            }
            for identifier in concrete.sorted(by: { $0 == UTType.png.identifier && $1 != UTType.png.identifier }) {
                guard let bytes = board.data(forPasteboardType: identifier), !bytes.isEmpty else { continue }
                let provider = NSItemProvider()
                provider.registerDataRepresentation(forTypeIdentifier: identifier, visibility: .all) { completion in
                    completion(bytes, nil)
                    return nil
                }
                handler([provider])
                return true
            }
        }
        return receive(board.itemProviders, into: handler)
    }

    static func receive(_ providers: [NSItemProvider], into handler: (([NSItemProvider]) -> Void)?) -> Bool {
        guard let handler else { return false }
        let images = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) || $0.canLoadObject(ofClass: UIImage.self)
        }
        guard !images.isEmpty else { return false }
        handler(images)
        return true
    }
}

final class NoteTextField: UITextField {
    var onImages: (([NSItemProvider]) -> Void)?

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        NotePaste.offersImages(action) || super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        if !NotePaste.pasteboardImages(into: onImages) {
            super.paste(sender)
        }
    }

    override func paste(itemProviders: [NSItemProvider]) {
        if !NotePaste.receive(itemProviders, into: onImages) {
            super.paste(itemProviders: itemProviders)
        }
    }
}

final class NoteTextView: UITextView {
    var onImages: (([NSItemProvider]) -> Void)?

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        NotePaste.offersImages(action) || super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        if !NotePaste.pasteboardImages(into: onImages) {
            super.paste(sender)
        }
    }

    override func paste(itemProviders: [NSItemProvider]) {
        if !NotePaste.receive(itemProviders, into: onImages) {
            super.paste(itemProviders: itemProviders)
        }
    }
}

/// Callers must also attach `.focused` with the same binding. SwiftUI resets a focus state that
/// no view claims, and the next refresh would then close the keyboard in the middle of a word.
struct NoteTextInput: UIViewRepresentable {
    @Binding var text: String
    @FocusState.Binding var focused: Bool
    let multiline: Bool
    let onImages: ([NSItemProvider]) -> Void
    var submit: (() -> Void)?

    final class Coordinator: NSObject, UITextViewDelegate, UITextFieldDelegate {
        var input: NoteTextInput
        init(_ input: NoteTextInput) { self.input = input }

        @objc func changed(_ field: UITextField) { input.text = field.text ?? "" }
        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            input.submit?()
            return false
        }
        func textFieldDidBeginEditing(_ textField: UITextField) { input.focused = true }
        func textFieldDidEndEditing(_ textField: UITextField) { input.focused = false }
        func textViewDidBeginEditing(_ textView: UITextView) { input.focused = true }
        func textViewDidEndEditing(_ textView: UITextView) { input.focused = false }
        func textViewDidChange(_ textView: UITextView) { input.text = textView.text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        if multiline {
            let view = NoteTextView()
            view.delegate = context.coordinator
            view.font = .preferredFont(forTextStyle: .body)
            view.adjustsFontForContentSizeCategory = true
            view.backgroundColor = .clear
            view.tintColor = .label
            view.keyboardDismissMode = .interactive
            view.accessibilityIdentifier = "editor.input"
            return view
        }
        let field = NoteTextField()
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.tintColor = .label
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.placeholder = NSLocalizedString("quick_note_placeholder", comment: "")
        field.returnKeyType = .done
        field.accessibilityIdentifier = "quickNote.input"
        return field
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.input = self
        if let field = view as? NoteTextField {
            field.isEnabled = context.environment.isEnabled
            field.onImages = onImages
            if field.markedTextRange == nil, field.text != text { field.text = text }
        }
        if let editor = view as? NoteTextView {
            editor.isEditable = context.environment.isEnabled
            editor.onImages = onImages
            if editor.markedTextRange == nil, editor.text != text { editor.text = text }
        }
        if focused != view.isFirstResponder {
            DispatchQueue.main.async { [weak view, weak coordinator = context.coordinator] in
                guard let view, view.window != nil, let coordinator else { return }
                if coordinator.input.focused { view.becomeFirstResponder() }
                else { view.resignFirstResponder() }
            }
        }
    }
}
#endif
