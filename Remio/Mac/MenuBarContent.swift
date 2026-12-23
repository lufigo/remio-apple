#if os(macOS)
import RemioCore
import SwiftUI

/// The menu bar icon (MacLista, D-082): how many tasks are due today next to it; a click shows overdue and today's
/// tasks to tick off, quick entry, the main window and Quit.
struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model
    @AppStorage(MacPrefs.menuBarCount) private var showCount = true

    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let n = model.library.count(.today)
        HStack(spacing: 3) {
            Image(systemName: "checkmark.circle")
            if showCount && n > 0 { Text(n, format: .number).monospacedDigit() }
        }
        .accessibilityLabel(Text("remio, \(n) tasks today"))
        .onAppear { QuickEntry.shared.openWindow = openWindow }
    }
}

/// The panel under the menu bar icon (MacLista): a line for a new task, today's tasks to tick off and the way into
/// the app.
struct MenuBarContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @State private var line = ""
    @AppStorage(MacPrefs.quickEntryList) private var listId = ""
    /// Ticked off since the panel opened: they stay, struck through, so a mistake can be taken back.
    @State private var ticked: [String] = []

    private var today: String { model.library.today }
    private var smart: SmartLine { SmartLine(model: model) }

    var body: some View {
        let open = model.library.tasks(in: .today)
        let done = ticked.compactMap { model.library.task($0) }.filter { t in t.isDone && !open.contains { $0.id == t.id } }
        VStack(alignment: .leading, spacing: 0) {
            field
            HStack(spacing: 6) {
                Text("Saves to").font(.system(size: 11.5)).foregroundStyle(.secondary)
                ListPopUp(listId: $listId)
            }
            .padding(.top, 8).padding(.horizontal, 2)

            HStack(alignment: .firstTextBaseline) {
                Text("Today").font(.system(size: 13, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(open.filter { !$0.isDone }.count) left").font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            .padding(.top, 14).padding(.bottom, 4).padding(.horizontal, 6)

            if open.isEmpty && done.isEmpty {
                Text("Nothing for today").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 14)
            } else {
                let rows = VStack(spacing: 0) { ForEach(open + done) { row($0) } }
                if open.count + done.count > 7 { ScrollView { rows }.frame(height: 320) } else { rows }
            }

            Divider().padding(.vertical, 8).padding(.horizontal, 4)
            item("Open remio Window", symbol: "macwindow", keys: "⌘0", action: openMain)
                .keyboardShortcut("0")
            item("Quick Entry from Anywhere", symbol: "keyboard", keys: HotKey.saved?.label ?? "") {
                dismiss()
                QuickEntry.shared.show()
            }
            SettingsLink { itemLabel("Settings…", symbol: "gearshape", keys: "⌘,") }
                .buttonStyle(MenuRowStyle())
                .keyboardShortcut(",")
            Divider().padding(.vertical, 6).padding(.horizontal, 4)
            item("Quit remio", symbol: "power", keys: "⌘Q") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
            status.padding(.top, 6).padding(.horizontal, 8)
        }
        .padding(12)
        .frame(width: 360)
        .onAppear {
            QuickEntry.shared.openWindow = openWindow
            ticked = []
        }
    }

    private var field: some View {
        let parsed = smart.parsed(line)
        return HStack(spacing: 8) {
            Image(systemName: "plus").foregroundStyle(Color.accentColor).accessibilityHidden(true)
            SmartField(text: $line, tokens: parsed.tokens, fontSize: 13, label: String(localized: "New Task"),
                       submit: { add(andOpen: $0) }, tab: { listId = smart.nextList(after: listId) }, cancel: { dismiss() })
                .overlay(alignment: .leading) {
                    if line.isEmpty {
                        Text("New Task…").foregroundStyle(.tertiary).padding(.leading, 6)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
            Text(verbatim: "↩").font(.system(size: 11)).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .padding(.horizontal, 10).frame(height: 36)
        .background(EK.cell, in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor.opacity(0.35), lineWidth: 3) }
    }

    private func add(andOpen: Bool) {
        let text = line.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let target = smart.target(listId), let id = model.addSmartTask(text, to: target) else { return }
        line = ""
        if andOpen {
            dismiss()
            QuickEntry.shared.open(id)
        }
    }

    private func row(_ t: TaskItem) -> some View {
        let list = model.library.list(t.listId)
        let late = !t.isDone && t.isOverdue(today: today)
        var meta: [String] = []
        if let date = t.remindDate, date != today { meta.append(DateText.day(date, today: today) + (t.remindTime.map { " " + DateText.time($0) } ?? "")) }
        else if let time = t.remindTime { meta.append(DateText.time(time)) }
        if t.urgent { meta.append(String(localized: "Urgent")) }
        if let list { meta.append(list.name) }
        let marks = t.priority > 0 ? String(repeating: "!", count: t.priority) + " " : ""
        return Button {
            if !t.isDone && !ticked.contains(t.id) { ticked.append(t.id) }
            model.toggleDone(t)
        } label: {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: t.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(list.map { Color(hex: $0.color) } ?? .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: marks + t.title).strikethrough(t.isDone)
                        .foregroundStyle(t.isDone ? .secondary : .primary).lineLimit(1)
                    if !meta.isEmpty {
                        Text(verbatim: meta.joined(separator: " · ")).font(.system(size: 11.5))
                            .foregroundStyle(late ? Color.red : .secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(6)
            .contentShape(.rect)
        }
        .buttonStyle(MenuRowStyle())
        .accessibilityValue(Text(t.isDone ? "Completed" : "Not completed"))
    }

    private func openMain() {
        dismiss()
        NSApp.activate()
        if let w = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain && !($0 is NSPanel) && $0.className != "NSStatusBarWindow" }) {
            w.makeKeyAndOrderFront(nil)
        } else {
            openWindow(value: WindowPlace())
        }
    }

    private func item(_ title: LocalizedStringKey, symbol: String, keys: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { itemLabel(title, symbol: symbol, keys: keys) }.buttonStyle(MenuRowStyle())
    }

    private func itemLabel(_ title: LocalizedStringKey, symbol: String, keys: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 16).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(title)
            Spacer()
            Text(verbatim: keys).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .contentShape(.rect)
    }

    private var status: some View {
        HStack(spacing: 6) {
            if model.syncState == .idle && model.summary.pending == 0 {
                Circle().fill(.green).frame(width: 7, height: 7).accessibilityHidden(true)
                if let at = model.lastSync, Date().timeIntervalSince(at) > 60 {
                    Text("Synced \(at.formatted(.relative(presentation: .named)))")
                } else {
                    Text("Synced just now")
                }
            } else {
                SyncStatusLabel(state: model.syncState, pending: model.summary.pending)
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }
}

/// A row of the panel that lights up under the pointer.
private struct MenuRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { MenuRow(configuration: configuration) }

    private struct MenuRow: View {
        let configuration: ButtonStyleConfiguration
        @State private var hover = false

        var body: some View {
            configuration.label
                .background(Color.primary.opacity(configuration.isPressed ? 0.12 : hover ? 0.07 : 0), in: .rect(cornerRadius: 8))
                .onHover { hover = $0 }
        }
    }
}
#endif
