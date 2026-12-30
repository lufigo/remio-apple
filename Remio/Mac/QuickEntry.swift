#if os(macOS)
import AppKit
import RemioCore
import SwiftUI

/// Quick entry from anywhere (MacRychle): a floating panel over the current app with one line understood like the
/// smart entry ("Zavolat zubaři zítra 9:00 !"), the list to put it in, Return adds, Esc closes.
@MainActor
final class QuickEntry {
    static let shared = QuickEntry()
    var model: AppModel?
    private var panel: NSPanel?

    /// Opens a main window when "Add and open" finds none; kept from whichever scene appeared last.
    var openWindow: OpenWindowAction?

    func show() {
        guard let model else { return }
        let panel = panel ?? make(model)
        self.panel = panel
        panel.center()
        panel.setFrameOrigin(NSPoint(x: panel.frame.minX, y: panel.frame.minY + (panel.screen?.frame.height ?? 800) / 6))
        panel.makeKeyAndOrderFront(nil)
    }

    func close() { panel?.orderOut(nil) }

    /// Brings remio forward with the task selected in its list.
    func open(_ taskId: String) {
        guard let model else { return }
        model.module = .tasks
        model.taskToOpen = taskId
        NSApp.activate()
        if let w = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain && !($0 is NSPanel) && $0.className != "NSStatusBarWindow" }) {
            w.makeKeyAndOrderFront(nil)
        } else {
            openWindow?(value: WindowPlace())
        }
    }

    private func make(_ model: AppModel) -> NSPanel {
        // no title bar: the panel draws its own rounded glass; being non-activating it leaves the app under it in front
        let p = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 680, height: 132),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: QuickEntryView { [weak self] in self?.close() }.environment(model))
        p.contentView = host
        p.setContentSize(host.fittingSize)
        return p
    }
}

/// Lets quick entry open a main window later, when none is left.
struct KeepsOpenWindow: ViewModifier {
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onAppear { QuickEntry.shared.openWindow = openWindow }
    }
}

/// A panel that takes the keyboard although it does not activate its app's windows.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

/// The list a new task goes to, as a small pop-up with the list's colour.
struct ListPopUp: View {
    @Environment(AppModel.self) private var model
    @Binding var listId: String

    var body: some View {
        let list = model.library.list(listId) ?? model.library.lists.first
        Menu {
            Picker("List", selection: Binding { list?.id ?? "" } set: { listId = $0 }) {
                ForEach(model.library.lists) { l in Text(verbatim: l.name).tag(l.id) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 5) {
                Circle().fill(list.map { Color(hex: $0.color) } ?? .secondary).frame(width: 9, height: 9)
                Text(verbatim: list?.name ?? "").lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(.secondary)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 8).frame(height: 22)
            .background(EK.cell, in: .rect(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(EK.line, lineWidth: 0.5) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(Text("List"))
        .accessibilityValue(Text(verbatim: list?.name ?? ""))
    }
}

/// The typed line and where it goes; shared by quick entry and the menu bar.
@MainActor
struct SmartLine {
    let model: AppModel

    func parsed(_ line: String) -> SmartParsed { SmartEntry.parse(line, today: Day(model.library.today) ?? Day.today()) }

    func target(_ listId: String) -> String? { model.library.list(listId)?.id ?? model.library.lists.first?.id }

    func nextList(after listId: String) -> String {
        let ids = model.library.lists.map(\.id)
        guard !ids.isEmpty else { return listId }
        let i = target(listId).flatMap(ids.firstIndex(of:)) ?? -1
        return ids[(i + 1) % ids.count]
    }
}

struct QuickEntryView: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void
    @State private var line = ""
    @State private var example = nextExample()
    @AppStorage(MacPrefs.quickEntryList) private var listId = ""

    private var smart: SmartLine { SmartLine(model: model) }

    var body: some View {
        let parsed = smart.parsed(line)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 32, height: 32).accessibilityHidden(true)
                SmartField(text: $line, tokens: parsed.tokens, fontSize: 21, label: String(localized: "New Task"),
                           submit: { add(andOpen: $0) }, tab: { listId = smart.nextList(after: listId) }, cancel: close)
                    .overlay(alignment: .leading) {
                        if line.isEmpty {
                            Text("New task, try “\(example)”")
                                .font(.system(size: 21)).foregroundStyle(.tertiary).lineLimit(1)
                                .padding(.leading, 6).allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
            }
            .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 12)

            HStack(spacing: 6) {
                chips(parsed)
                Spacer(minLength: 8)
                ListPopUp(listId: $listId)
            }
            .frame(height: 24)
            .padding(.leading, 62).padding(.trailing, 18).padding(.bottom, 14)

            Divider()
            HStack(spacing: 18) {
                hint("↩", "Add")
                hint("⌘↩", "Add and open in remio")
                hint("⇥", "List")
                Spacer()
                hint("esc", "Close")
            }
            .padding(.horizontal, 18).padding(.vertical, 9)
            .background(Color.primary.opacity(0.025))
        }
        .frame(width: 680)
        .background(.regularMaterial)
        .clipShape(.rect(cornerRadius: 22))
        // the panel is kept between uses, so the example changes when it closes
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
            if note.object is KeyPanel { example = nextExample(after: example) }
        }
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(EK.line, lineWidth: 0.5) }
    }

    @ViewBuilder
    private func chips(_ p: SmartParsed) -> some View {
        if let day = p.remindDate {
            let date = day.date().formatted(.dateTime.weekday(.abbreviated).day().month(.defaultDigits))
            chip(p.remindTime.map { String(localized: "\(date) at \(DateText.time($0))") } ?? date,
                 symbol: "calendar", kind: .when)
        }
        if let rule = p.repeatRule { chip(DateText.rule(rule), symbol: "repeat", kind: .repetition) }
        ForEach(p.tags, id: \.self) { chip("#" + $0, kind: .tag) }
        if let priority = p.priority {
            chip(priority == 3 ? String(localized: "High priority") : priority == 2 ? String(localized: "Medium priority") : String(localized: "Low priority"))
        }
    }

    private func chip(_ text: String, symbol: String? = nil, kind: SmartToken.Kind? = nil) -> some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
            Text(verbatim: text)
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(kind?.ink ?? .primary)
        .lineLimit(1)
        .padding(.horizontal, 10).padding(.vertical, 3)
        .background(kind?.fill ?? EK.fill, in: .capsule)
    }

    private func hint(_ key: String, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 5) {
            Text(verbatim: key)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(EK.fill, in: .rect(cornerRadius: 4))
            Text(text)
        }
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
    }

    private func add(andOpen: Bool) {
        let text = line.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let target = smart.target(listId),
              let id = model.addSmartTask(text, to: target) else { return }
        line = ""
        close()
        if andOpen { QuickEntry.shared.open(id) }
    }
}
#endif
