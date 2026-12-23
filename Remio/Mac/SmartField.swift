#if os(macOS)
import AppKit
import RemioCore
import SwiftUI

/// The line of quick entry and of the menu bar (MacRychle, MacLista): one line of text with what smart entry
/// recognised highlighted in place. Return adds, ⌘Return adds and opens, Tab moves to the next list, Esc closes.
struct SmartField: NSViewRepresentable {
    @Binding var text: String
    var tokens: [SmartToken]
    var fontSize: CGFloat
    var label: String
    var submit: (_ andOpen: Bool) -> Void
    var tab: () -> Void
    var cancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let storage = NSTextStorage()
        let layout = RoundedBackgroundLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = false
        container.lineFragmentPadding = 2
        layout.addTextContainer(container)

        let view = SmartTextView(frame: .zero, textContainer: container)
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.isHorizontallyResizable = true
        view.isVerticallyResizable = false
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.autoresizingMask = [.height]
        view.font = .systemFont(ofSize: fontSize)
        view.textColor = .labelColor
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.setAccessibilityLabel(label)
        view.commandReturn = { [weak coordinator = context.coordinator] in coordinator?.field.submit(true) }

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = false
        scroll.verticalScrollElasticity = .none
        scroll.documentView = view
        return scroll
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        let line = NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: fontSize))
        return CGSize(width: proposal.width ?? 200, height: ceil(line) + 2)
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.field = self
        guard let view = scroll.documentView as? SmartTextView else { return }
        if view.string != text {
            view.string = text
            view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        }
        highlight(view)
    }

    private func highlight(_ view: NSTextView) {
        guard let layout = view.layoutManager else { return }
        let all = NSRange(location: 0, length: (view.string as NSString).length)
        layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: all)
        layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: all)
        for t in tokens where NSMaxRange(t.range) <= all.length {
            layout.addTemporaryAttributes([.foregroundColor: NSColor(t.kind.ink)], forCharacterRange: t.range)
            if let fill = t.kind.fill { layout.addTemporaryAttributes([.backgroundColor: NSColor(fill)], forCharacterRange: t.range) }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var field: SmartField
        init(_ field: SmartField) { self.field = field }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            if view.string.contains(where: \.isNewline) { // pasted text of more lines
                view.string = view.string.split(whereSeparator: \.isNewline).joined(separator: " ")
            }
            field.text = view.string
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)): field.submit(false)
            case #selector(NSResponder.insertTab(_:)): field.tab()
            case #selector(NSResponder.cancelOperation(_:)): field.cancel()
            default: return false
            }
            return true
        }
    }
}

extension SmartToken.Kind {
    var ink: Color {
        switch self {
        case .when, .priority: .adaptive(light: "#0066cc", dark: "#6cb8ff")
        case .repetition: .adaptive(light: "#0f5a27", dark: "#7ed99a")
        case .tag: .adaptive(light: "#6a1b9a", dark: "#d9a8f2")
        }
    }

    var fill: Color? {
        switch self {
        case .when: .adaptive(light: "#dcebff", dark: "#17324f")
        case .repetition: .adaptive(light: "#dff5e4", dark: "#173a22")
        case .tag: .adaptive(light: "#f1e1fb", dark: "#37204a")
        case .priority: nil
        }
    }
}

/// Takes the keyboard when its window does.
private final class SmartTextView: NSTextView {
    var commandReturn: () -> Void = {}
    private var observer: (any NSObjectProtocol)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        guard let window else { return }
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.takeFocus() }
        }
        DispatchQueue.main.async { [weak self] in self?.takeFocus() }
    }

    private func takeFocus() { window?.makeFirstResponder(self) }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if flags == .command, event.keyCode == 36, window?.firstResponder === self {
            commandReturn()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

private nonisolated final class RoundedBackgroundLayoutManager: NSLayoutManager {
    override func fillBackgroundRectArray(_ rects: UnsafePointer<NSRect>, count: Int, forCharacterRange range: NSRange, color: NSColor) {
        color.setFill()
        for i in 0..<count {
            NSBezierPath(roundedRect: rects[i].insetBy(dx: -2, dy: 0), xRadius: 5, yRadius: 5).fill()
        }
    }
}
#endif
