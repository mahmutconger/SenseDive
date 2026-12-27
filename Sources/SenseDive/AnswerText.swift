import AppKit
import SwiftUI

/// The last answer in the settings window. Marks the sentence being read and keeps it in view.
struct AnswerText: NSViewRepresentable {
    let text: String
    let sentence: Range<Int>?
    let size: Double
    /// Gets the place in the text where reading should begin.
    let read: (Int) -> Void

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var shown: Range<Int>?
        var size = 0.0
        var read: (Int) -> Void = { _ in }

        func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
            let item = NSMenuItem(title: String(localized: "Buradan oku"), action: #selector(readFromHere), keyEquivalent: "")
            item.target = self
            item.tag = charIndex
            menu.insertItem(item, at: 0)
            menu.insertItem(.separator(), at: 1)
            return menu
        }
        @objc private func readFromHere(_ item: NSMenuItem) { read(item.tag) }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        if let view = scroll.documentView as? NSTextView {
            view.delegate = context.coordinator
            view.isEditable = false
            view.isSelectable = true
            view.isRichText = false
            view.drawsBackground = false
            view.textContainerInset = .zero
            view.textContainer?.lineFragmentPadding = 0
            // Must differ from the "Yanıt" field that Skydive looks for.
            view.setAccessibilityLabel(String(localized: "Son yanıt"))
        }
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.read = read
        guard let view = scroll.documentView as? NSTextView, let storage = view.textStorage else { return }
        let changed = view.string != text || context.coordinator.size != size
        guard changed || context.coordinator.shown != sentence else { return }
        context.coordinator.shown = sentence
        context.coordinator.size = size
        if changed {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 3
            storage.setAttributedString(NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor.labelColor, .paragraphStyle: style]))
        }
        storage.removeAttribute(.backgroundColor, range: NSRange(location: 0, length: storage.length))
        guard let sentence, sentence.upperBound <= storage.length else { return }
        storage.addAttribute(.backgroundColor, value: NSColor(Palette.green).withAlphaComponent(0.22), range: NSRange(sentence))
        view.scrollRangeToVisible(NSRange(sentence))
    }
}
