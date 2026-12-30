#if os(macOS)
import RemioCore
import SwiftUI

/// What a Mac window shows (D-082: several windows). Each window gets its own id, so File › New Window always opens
/// a new one; a list opened in a new window carries the list.
struct WindowPlace: Codable, Hashable {
    var id = UUID()
    var place: String?

    init(destination: Destination? = nil) { place = destination?.key }

    var destination: Destination? { place.flatMap(Destination.init(key:)) }
}

/// Brings the main window forward or opens one. A minimized window is not visible: it comes back rather than another opens
/// (canBecomeMain is false for a window that is not on screen, so the title bar decides).
@MainActor func showMainWindow(_ openWindow: OpenWindowAction) {
    let windows = NSApp.windows.filter { w in
        let id = w.identifier?.rawValue ?? ""
        return w.styleMask.contains(.titled) && !(w is NSPanel) && w.contentViewController != nil && !id.contains("Settings") && !id.hasPrefix("note-")
    }
    if let w = windows.first(where: \.isVisible) ?? windows.first(where: \.isMiniaturized) {
        if w.isMiniaturized { w.deminiaturize(nil) }
        w.makeKeyAndOrderFront(nil)
    } else {
        openWindow(value: WindowPlace())
    }
}

/// The note in the key window for the Note menu.
struct NoteMenuContext {
    let node: NoteNode
    let store: NotesStore
    let actions: NoteActions
}

/// The notes' Information panel for the View menu (the tasks' inspector item, ⌥⌘I).
struct NotesInspector {
    var shown: Bool
    var toggle: () -> Void
}

extension FocusedValues {
    /// The editor of the note in the key window, for the Format menu.
    @Entry var noteEditor: NoteEditorController?
    @Entry var notesInspector: NotesInspector?
    /// The history of the note in the key window (⌥⌘Y).
    @Entry var noteHistory: (() -> Void)?
    /// The note shown in the key window, for the Note menu.
    @Entry var noteMenu: NoteMenuContext?
    /// The note selected in the notes list of the key window, for Open in New Window.
    @Entry var selectedNote: String?
}

/// The Mac menus beyond those shared with the iPad (MacMenu): new and list windows, the inspector, the main window,
/// quick entry, Tasks and Notes, and Format for notes.
struct MacCommands: Commands {
    let model: AppModel
    @FocusedValue(\.searchPlace) private var searchPlace
    @FocusedValue(\.selectedNote) private var selectedNote
    @FocusedValue(\.noteMenu) private var noteMenu
    @FocusedValue(\.noteHistory) private var noteHistory
    @FocusedValue(\.noteFiles) private var noteFiles
    @FocusedValue(\.remioActions) private var actions
    @FocusedValue(\.noteEditor) private var editor
    @FocusedValue(\.notesInspector) private var notesInspector
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            let updater = AppUpdater.shared
            if updater.isAvailable {
                Button("Check for Updates…") { updater.check() }
                    .disabled(!updater.canCheck)
            }
        }
        CommandGroup(after: .newItem) {
            Divider()
            Button("New Window") { openWindow(value: WindowPlace()) }
                .keyboardShortcut("n", modifiers: [.command, .control])
            Button("Open in New Window") {
                if let selectedNote { openWindow(id: "note", value: selectedNote) } else { openWindow(value: WindowPlace(destination: actions?.place)) }
            }
            .keyboardShortcut("o", modifiers: [.command, .option])
            .disabled(actions?.place == nil && selectedNote == nil)
            Divider()
            Button("Quick Entry…") { QuickEntry.shared.show() }
            Divider()
            Button("Import Markdown…") { noteFiles?.importMarkdown?() }
                .disabled(noteFiles?.importMarkdown == nil)
            Button("Export…") { noteFiles?.export?() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(noteFiles?.export == nil)
        }
        CommandGroup(before: .sidebar) {
            Button("Search Everywhere") { SearchEverywhere.shared.show(openWindow: openWindow, place: searchPlace) }
                .keyboardShortcut("k")
                .disabled(!model.phase.isSignedIn)
            Divider()
            Button("Tasks") { model.module = .tasks }
                .keyboardShortcut("1", modifiers: [.command, .option])
            Button("Notes") { model.module = .notes }
                .keyboardShortcut("2", modifiers: [.command, .option])
            Button("Calendar") { model.module = .calendar }
                .keyboardShortcut("3", modifiers: [.command, .option])
            Divider()
        }
        CommandGroup(after: .sidebar) {
            if let notesInspector {
                Button(notesInspector.shown ? "Hide Information" : "Show Information") { notesInspector.toggle() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
            } else {
                Button(actions?.inspectorShown == true ? "Hide Inspector" : "Show Inspector") { actions?.toggleInspector?() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .disabled(actions?.toggleInspector == nil)
            }
        }
        // Format (MacPoznamkyStyly): marks and styles of the note being edited, the same as the "Aa" popover
        // the note in the key window (MacPoznamkyMenu); Delete has no ⌘⌫ here, a text view uses it while typing
        CommandMenu("Note") {
            if let noteMenu {
                NodeMenu(node: noteMenu.node, store: noteMenu.store, actions: noteMenu.actions, shortcuts: true)
                Divider()
                Button("Show History") { noteHistory?() }
                    .keyboardShortcut("y", modifiers: [.command, .option])
                    .disabled(noteHistory == nil)
            } else {
                Button("Duplicate") {}.disabled(true)
            }
        }
        CommandMenu("Format") {
            Button("Bold") { editor?.toggle(.bold) }.keyboardShortcut("b").disabled(editor == nil)
            Button("Italic") { editor?.toggle(.italic) }.keyboardShortcut("i").disabled(editor == nil)
            Button("Underline") { editor?.toggle(.underline) }.keyboardShortcut("u").disabled(editor == nil)
            Button("Strikethrough") { editor?.toggle(.strike) }.keyboardShortcut("x", modifiers: [.command, .shift]).disabled(editor == nil)
            Divider()
            ForEach(NoteStyle.menuStyles, id: \.self) { s in
                Button { editor?.setStyle(s) } label: { s.menuTitle }
                    .keyboardShortcut(s.shortcutKey, modifiers: s.shortcutModifiers)
                    .disabled(editor == nil)
                if s == .code || s == .checklist { Divider() }
            }
        }
        CommandGroup(before: .windowList) {
            Button("Main Window") {
                showMainWindow(openWindow)
            }
            .keyboardShortcut("0")
            Divider()
        }
    }
}
#endif
