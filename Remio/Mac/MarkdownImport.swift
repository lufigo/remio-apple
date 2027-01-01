#if os(macOS)
import AppKit
import RemioCore
import SwiftUI
import UniformTypeIdentifiers

// Import of Markdown on the Mac (D-122, design "Mac · import Markdownu"): files, Finder folders and ZIPs dropped on a
// folder, on the list of its notes or into a note, or chosen in a panel. Files without metadata dropped on a place go in
// at once; a YAML header or a ZIP opens the sheet with the destination and the metadata switch.

/// The strong ease-out of the app's motion (docs/APPLE.md, Pohyb).
extension Animation {
    static func settle(_ duration: Double) -> Animation { .timingCurve(0.23, 1, 0.32, 1, duration: duration) }
}

/// One window's import: what waits in the sheet, what is on its way and what just came in.
@MainActor @Observable
final class MarkdownImporter {
    enum Origin { case sidebar, list, sheet, settings }
    struct Form: Identifiable {
        let id = UUID()
        var sources: [MarkdownSource]
        var target: ImportTarget
        var origin: Origin
    }
    struct Upload {
        var notes: Int
        /// Bytes to send, nil while the files are still being packed.
        var total: Int64?
        var sent: Int64 = 0
    }
    struct Busy: Equatable { let place: String; let origin: Origin; let notes: Int }

    static let metadataKey = "notes.import.metadata"

    var form: Form?
    /// Set once an import has taken 300 ms: a shorter one shows only its result.
    private(set) var busy: Busy?
    private(set) var upload: Upload?
    /// An import runs: neither another drop nor the sheet's button starts a second one.
    private(set) var running = false
    /// The folder whose icon pulses, and how many times it has.
    private(set) var pulse: (place: String, count: Int) = ("", 0)
    /// The notes there were before the import whose notes are coming in; nil otherwise, so nothing else animates.
    private(set) var before: Set<String>?
    @ObservationIgnored weak var window: NSWindow?
    @ObservationIgnored private var sending: Task<NoteImportResult, any Error>?

    // MARK: ways in

    /// Files dropped on a place.
    func drop(_ urls: [URL], into target: ImportTarget, from origin: Origin, store: NotesStore, model: AppModel) {
        guard !running, form == nil else { NSSound.beep(); return }
        running = true
        Task {
            let sources = await read(urls)
            running = false
            guard !sources.isEmpty else { return }
            if sources.contains(where: { $0.kind == .zip || !$0.properties.isEmpty }) {
                NSApp.activate()
                form = Form(sources: sources, target: target, origin: origin)
            } else {
                await run(sources, into: target, metadata: true, from: origin, store: store, model: model)
            }
        }
    }

    /// Import Markdown… in a menu: the panel, then the sheet.
    func choose(into target: ImportTarget, from origin: Origin = .sheet) {
        guard !running, form == nil else { return }
        let urls = MacFilePanels.openMarkdown()
        guard !urls.isEmpty else { return }
        running = true
        Task {
            let sources = await read(urls)
            running = false
            if !sources.isEmpty { form = Form(sources: sources, target: target, origin: origin) }
        }
    }

    /// More files for the open sheet.
    func addMore() {
        let urls = MacFilePanels.openMarkdown()
        Task { let more = await read(urls); form?.sources += more }
    }

    /// Reads the files off the main thread; says what cannot be read and goes on with the rest.
    private func read(_ urls: [URL]) async -> [MarkdownSource] {
        var out: [MarkdownSource] = []
        for url in urls {
            let r = await Task.detached { () -> Result<MarkdownSource, MarkdownSource.Failure> in
                do throws(MarkdownSource.Failure) { return .success(try MarkdownSource.read(url)) } catch { return .failure(error) }
            }.value
            switch r {
            case .success(let s): out.append(s)
            case .failure(.tooLarge): await tooMuch()
            case .failure(let f):
                let why: LocalizedStringResource = switch f {
                case .damaged: "The ZIP archive cannot be read."
                case .noNotes: "There is no Markdown note in it."
                default: "The file cannot be read."
                }
                _ = await ask(url.lastPathComponent, String(localized: why), [String(localized: "OK")])
            }
        }
        return out
    }

    // MARK: the import

    /// Asks about notes of the same name, sends the files and offers the import back. False when the sheet should stay
    /// open with the files still chosen.
    @discardableResult
    func run(_ sources: [MarkdownSource], into target: ImportTarget, metadata: Bool, from origin: Origin, store: NotesStore, model: AppModel) async -> Bool {
        guard !running, let tree = store.tree else { return false }
        running = true
        defer { running = false; busy = nil; upload = nil; sending = nil }
        let skipped = sources.flatMap(\.skipped)
        let there = tree.data.nodes.filter { $0.collectionId == target.collectionId && $0.parentId == target.parentId }
        let plan = MarkdownImportPlan(sources, existing: there)
        guard !plan.notes.isEmpty else {
            _ = await ask(String(localized: "There is no Markdown note in it."), reasons(skipped), [String(localized: "OK")])
            return false
        }
        guard plan.notes.count <= MarkdownSource.maxNotes else { await tooMuch(); return false }
        guard let choices = await settle(plan, place: placePhrase(target, tree), canReplace: tree.data.importUndo) else { return true }
        let count = plan.count(choices)
        guard count > 0 else { return true }

        // only now, so that time spent on questions does not count
        let waiting = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            busy = Busy(place: target.id, origin: origin, notes: count)
        }
        defer { waiting.cancel() }
        upload = Upload(notes: count)
        guard let archive = await Task.detached(operation: { try? plan.archive(metadata: metadata, choices: choices) }).value,
              archive.count <= MarkdownSource.maxUpload else { await tooMuch(); return false }

        var result: NoteImportResult?
        while result == nil {
            upload = Upload(notes: count, total: Int64(archive.count))
            let task = Task<NoteImportResult, any Error> {
                try await store.sendImport(archive, into: target.collectionId, parent: target.parentId, progress: { [weak self] sent in
                    Task { @MainActor in self?.upload?.sent = sent }
                }, arriving: { arriving(tree: store.tree) })
            }
            sending = task
            do { result = try await task.value } catch {
                if task.isCancelled { await store.refresh(); return false }
                if case .network? = error as? APIError {
                    let again = await ask(String(localized: "The server cannot be reached"),
                                          String(localized: "An import needs a connection. Nothing was imported and the files stay chosen."),
                                          [String(localized: "Try Again"), String(localized: "Cancel")], cancel: 1)
                    if again.button != 0 { return false }
                } else if let e = error as? APIError, ["too_large", "too_many"].contains(e.code ?? "") {
                    await tooMuch()
                    return false
                } else {
                    let text = (error as? APIError).map(NoteTransfer.message) ?? "The server refused the change. Try again."
                    _ = await ask(String(localized: "Nothing was imported"), String(localized: text), [String(localized: "OK")])
                    return false
                }
            }
        }
        guard let result else { return false }
        waiting.cancel()
        busy = nil
        form = nil
        if origin == .sidebar { pulse = (target.id, pulse.count + 1) }
        finish(result, skipped: skipped, target: target, origin: origin, store: store, model: model)
        return true
    }

    func cancelUpload() { sending?.cancel() }

    private func finish(_ r: NoteImportResult, skipped: [MarkdownSource.Skipped], target: ImportTarget, origin: Origin, store: NotesStore, model: AppModel) {
        let back: @MainActor () -> Void = { [weak self] in
            self?.before = nil // taking back does not animate (⌘Z)
            Task { _ = await store.undoImport(r, in: target.collectionId) }
        }
        let undo = r.created == nil ? nil : back
        let name = placeName(target, store.tree)
        let message = target.parentId == nil ? String(localized: "\(r.notes) notes imported into the collection \(name)")
                                             : String(localized: "\(r.notes) notes imported into the folder \(name)")
        if skipped.isEmpty, origin != .settings, let undo {
            model.offerUndo(message, symbol: "square.and.arrow.down", action: undo)
            return
        }
        // the settings window has no Undo bar, and what was left out has to be said
        let title = skipped.isEmpty ? message : String(localized: "Imported \(r.notes) of \(r.notes + skipped.count) notes")
        Task {
            // an alert put on the closing import sheet would go away with it
            for _ in 0..<40 where window?.attachedSheet != nil { try? await Task.sleep(for: .milliseconds(50)) }
            let a = await ask(title, reasons(skipped), [String(localized: "OK")] + (undo == nil ? [] : [String(localized: "Undo Import")]))
            if a.button == 1 { undo?() }
        }
    }

    private func arriving(tree: NoteTree?) {
        let ids = Set(tree?.data.nodes.map(\.id) ?? [])
        before = ids
        Task {
            try? await Task.sleep(for: .milliseconds(1500))
            if before == ids { before = nil }
        }
    }

    // MARK: questions

    /// What to do with every note whose name is taken; nil when the import is called off.
    private func settle(_ plan: MarkdownImportPlan, place: String, canReplace: Bool) async -> [String: MarkdownImportPlan.Choice]? {
        var out: [String: MarkdownImportPlan.Choice] = [:]
        for (i, c) in plan.conflicts.enumerated() {
            let left = plan.conflicts.count - i
            var options: [(String, MarkdownImportPlan.Choice?)] = [(String(localized: "Keep Both"), .keepBoth)]
            if canReplace { options.append((String(localized: "Replace"), .replace)) }
            options += [(String(localized: "Skip"), .skip), (String(localized: "Cancel Import"), nil)]
            let a = await ask(String(localized: "“\(c.title)” already exists \(place)"),
                              canReplace ? String(localized: "Replacing overwrites its text. The previous version stays in its history.") : "",
                              options.map(\.0), cancel: options.count - 1,
                              check: left > 1 ? String(localized: "Apply to all (\(left))") : nil)
            guard options.indices.contains(a.button), let choice = options[a.button].1 else { return nil }
            out[c.path] = choice
            if a.checked {
                for rest in plan.conflicts[i...] { out[rest.path] = choice }
                break
            }
        }
        return out
    }

    private func tooMuch() async {
        _ = await ask(String(localized: "That is too much at once"),
                      String(localized: "An import takes at most 2000 notes and 64 MB. Split the files into several parts."), [String(localized: "OK")])
    }

    private func reasons(_ skipped: [MarkdownSource.Skipped]) -> String {
        guard !skipped.isEmpty else { return "" }
        let lines = skipped.prefix(5).map { s in
            s.why == .empty ? String(localized: "\(s.name) is empty") : String(localized: "\(s.name) is larger than 2 MB")
        }
        let more = skipped.count > 5 ? [String(localized: "and \(skipped.count - 5) more")] : []
        return ([String(localized: "\(skipped.count) files were skipped:")] + lines + more).joined(separator: "\n")
    }

    /// An alert on this window, or on the sheet it shows. The first button is the default one.
    func ask(_ title: String, _ text: String, _ buttons: [String], cancel: Int? = nil, check: String? = nil) async -> (button: Int, checked: Bool) {
        await Self.ask(on: window, title, text, buttons, cancel: cancel, check: check)
    }

    static func ask(on window: NSWindow?, _ title: String, _ text: String, _ buttons: [String], cancel: Int? = nil, check: String? = nil) async -> (button: Int, checked: Bool) {
        NSApp.activate() // a drag from Finder leaves Finder in front
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        for (i, b) in buttons.enumerated() {
            let button = alert.addButton(withTitle: b)
            if i == cancel { button.keyEquivalent = "\u{1b}" }
        }
        if let check { alert.showsSuppressionButton = true; alert.suppressionButton?.title = check }
        let r: NSApplication.ModalResponse = if let host = window?.attachedSheet ?? window, host.isVisible { await alert.beginSheetModal(for: host) } else { alert.runModal() }
        return (r.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue, alert.suppressionButton?.state == .on)
    }

    /// "in the folder Projects"
    func placePhrase(_ t: ImportTarget, _ tree: NoteTree?) -> String {
        t.parentId == nil ? String(localized: "in the collection \(placeName(t, tree))") : String(localized: "in the folder \(placeName(t, tree))")
    }

    func placeName(_ t: ImportTarget, _ tree: NoteTree?) -> String {
        (t.parentId.flatMap { tree?.node($0)?.title } ?? tree?.collection(t.collectionId)?.name) ?? ""
    }
}

// MARK: - the window's part

extension View {
    /// The import sheet and the alerts of `importer` on this window.
    func markdownImport(_ importer: MarkdownImporter, store: NotesStore) -> some View {
        modifier(MarkdownImportHost(importer: importer, store: store))
    }
}

private struct MarkdownImportHost: ViewModifier {
    @Bindable var importer: MarkdownImporter
    let store: NotesStore

    func body(content: Content) -> some View {
        content
            .background(WindowReader { importer.window = $0 })
            .sheet(item: $importer.form) { form in MarkdownImportSheet(importer: importer, store: store, form: form) }
    }
}

struct WindowReader: NSViewRepresentable {
    let found: (NSWindow?) -> Void

    final class Probe: NSView {
        var found: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); found?(window) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Probe { let v = Probe(); v.found = found; return v }
    func updateNSView(_ v: Probe, context: Context) { v.found = found }
}

// MARK: - dropping

/// The files of the drag in progress, when an import takes every one of them. SwiftUI hands a drop its files only once
/// it is made; the drag pasteboard says at once whether the place should light up.
@MainActor
enum MarkdownDrag {
    static func urls(_ pasteboard: NSPasteboard = NSPasteboard(name: .drag)) -> [URL] {
        let all = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return all.allSatisfy(MarkdownSource.accepts) ? all : []
    }
}

struct MarkdownDropDelegate: DropDelegate {
    @Binding var targeted: Bool
    /// Nil where nothing may be written: the place does not light up.
    let drop: (([URL]) -> Void)?
    var hover: ((Bool) -> Void)?
    var moved: (() -> Void)?

    func validateDrop(info: DropInfo) -> Bool { drop != nil && !MarkdownDrag.urls().isEmpty }
    func dropEntered(info: DropInfo) { targeted = true; hover?(true) }
    func dropExited(info: DropInfo) { targeted = false; hover?(false) }
    func dropUpdated(info: DropInfo) -> DropProposal? { moved?(); return DropProposal(operation: .copy) }
    func performDrop(info: DropInfo) -> Bool {
        targeted = false
        hover?(false)
        let urls = MarkdownDrag.urls()
        guard let drop, !urls.isEmpty else { return false }
        drop(urls)
        return true
    }
}

/// A folder or collection in the sidebar that takes files: it lights up at once, and a folded one opens when the files
/// are held over it.
struct FolderDrop: ViewModifier {
    let canEdit: Bool
    let drop: ([URL]) -> Void
    /// Opens the folder, nil when it is open or has nothing to show.
    let open: (() -> Void)?
    @State private var targeted = false
    @State private var opening: Task<Void, Never>?
    @State private var watch: Task<Void, Never>?
    @State private var area = Area()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .environment(\.dropTargeted, targeted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // the target is the whole row with its margins: in a gap the list itself takes the drag and never tells the
            // row that the files have left
            .padding(.horizontal, 16).padding(.vertical, 4).contentShape(.rect)
            .onDrop(of: [.fileURL], delegate: MarkdownDropDelegate(targeted: $targeted, drop: canEdit ? drop : nil, hover: { over in
                opening?.cancel()
                watch?.cancel()
                if over { watch = Task { await clearWhenGone() } }
                guard over, let open else { return }
                opening = Task {
                    try? await Task.sleep(for: .milliseconds(600))
                    guard !Task.isCancelled else { return }
                    withAnimation(reduceMotion ? nil : .settle(0.16)) { open() }
                }
            }, moved: { area.seen = .now }))
            .background(area.probe)
            .background {
                if targeted { RoundedRectangle(cornerRadius: 6).fill(Color(hex: "#0066cc")).padding(.horizontal, 10) }
            }
            .padding(.horizontal, -16).padding(.vertical, -4)
    }

    /// At the very edge of the sidebar the list takes the drag, and files leaving from there are not reported.
    private func clearWhenGone() async {
        area.seen = .now
        while !Task.isCancelled, targeted {
            try? await Task.sleep(for: .milliseconds(150))
            if Date.now.timeIntervalSince(area.seen) > 0.3, !area.holdsPointer { targeted = false; opening?.cancel() }
        }
    }

    /// Where the row is, to ask whether the pointer is still in it.
    @MainActor private final class Area {
        var seen = Date.now
        private weak var view: NSView?
        var holdsPointer: Bool {
            guard let view, let window = view.window else { return false }
            return view.bounds.contains(view.convert(window.mouseLocationOutsideOfEventStream, from: nil))
        }
        var probe: some View { Probe(area: self) }

        private struct Probe: NSViewRepresentable {
            let area: Area
            func makeNSView(context: Context) -> NSView { let v = NSView(); area.view = v; return v }
            func updateNSView(_ v: NSView, context: Context) { area.view = v }
        }
    }
}

extension EnvironmentValues {
    /// Files hang over this row: its text and icon are white on the accent colour.
    @Entry var dropTargeted = false
}

/// The list of notes that takes files: a frame around it and a light tint.
struct ListDrop: ViewModifier {
    let drop: (([URL]) -> Void)?
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .onDrop(of: [.fileURL], delegate: MarkdownDropDelegate(targeted: $targeted, drop: drop))
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: 10).fill(Color(hex: "#0066cc").opacity(0.06))
                        .strokeBorder(Color(hex: "#0066cc"), lineWidth: 2.5)
                        .padding(.horizontal, 6).padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
            }
    }
}

/// A note that came in with an import: it rises 8 points as it appears, one after another.
struct ImportedRow: ViewModifier {
    /// Its place among the new ones, nil for a row that was there.
    let order: Int?
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let hidden = order != nil && !shown
        content
            .opacity(hidden ? 0 : 1)
            .offset(y: hidden && !reduceMotion ? 8 : 0)
            .onAppear {
                guard let order else { shown = true; return }
                // the sixth and all after it come together
                withAnimation(.settle(0.2).delay(reduceMotion ? 0 : Double(min(order, 5)) * 0.04)) { shown = true }
            }
    }
}

// MARK: - the sheet

private struct MarkdownImportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(MarkdownImporter.metadataKey) private var metadata = true
    let importer: MarkdownImporter
    let store: NotesStore
    let form: MarkdownImporter.Form
    @State private var target: ImportTarget
    /// The collection's properties, nil until known.
    @State private var defs: [PropDef]?
    @State private var folderMenu = PlaceMenu()

    init(importer: MarkdownImporter, store: NotesStore, form: MarkdownImporter.Form) {
        self.importer = importer; self.store = store; self.form = form
        _target = State(initialValue: form.target)
    }

    private var sources: [MarkdownSource] { form.sources }
    private var plan: MarkdownImportPlan {
        MarkdownImportPlan(sources, existing: store.tree?.data.nodes.filter { $0.collectionId == target.collectionId && $0.parentId == target.parentId } ?? [])
    }

    var body: some View {
        Group {
            if importer.busy != nil, let u = importer.upload { progress(u) } else { page }
        }
        .font(.system(size: NSFont.systemFontSize))
        .foregroundStyle(EK.ink)
        .background(EK.ground)
        .fixedSize(horizontal: false, vertical: true)
        .task(id: target.collectionId) {
            defs = nil
            defs = try? await store.service.collectionProperties(target.collectionId)
        }
        .interactiveDismissDisabled(importer.running)
    }

    private var page: some View {
        let plan = plan
        let count = plan.notes.count
        return VStack(alignment: .leading, spacing: 0) {
            Text("Markdown Import").font(.system(size: 13, weight: .bold)).accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 8)
            VStack(alignment: .leading, spacing: 12) {
                files(Set(plan.conflicts.map(\.path)))
                EKGroup(heading: "Destination") {
                    EKRow {
                        Text("Import Into")
                        Spacer(minLength: 8)
                        place
                    }
                    .frame(minHeight: 36)
                }
                VStack(alignment: .leading, spacing: 6) {
                    metadataGroup
                    if let footnote { MacFootnote(text: footnote) }
                }
            }
            .padding(.horizontal, 14).padding(.bottom, 14)
            Rectangle().fill(EK.line).frame(height: 0.5)
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel") { importer.form = nil }.buttonStyle(EKButtonStyle()).keyboardShortcut(.cancelAction)
                Button(count > 0 ? "Import (\(count))" : "Import") { go() }
                    .buttonStyle(EKButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
                    .disabled(count == 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(EK.cell)
        }
        .frame(width: 500)
        .disabled(importer.running)
    }

    // MARK: files

    @ViewBuilder private func files(_ taken: Set<String>) -> some View {
        let group = EKGroup {
            ForEach(sources) { s in
                EKRow {
                    Image(systemName: s.kind == .file ? "doc.text" : s.kind == .zip ? "doc.zipper" : "folder").frame(width: 18).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: s.name).lineLimit(1).truncationMode(.middle)
                        Text(verbatim: detail(s, taken)).font(.system(size: 11)).foregroundStyle(EK.muted).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button { importer.form?.sources.removeAll { $0.id == s.id } } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(EK.muted).frame(width: 24, height: 24).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Remove \(s.name)"))
                }
                .frame(minHeight: 40)
            }
            Button { importer.addMore() } label: {
                EKRow { EKActionLabel(icon: "plus", title: "Add Files or a Folder…") }.frame(minHeight: 36)
            }
            .buttonStyle(.plain)
        }
        VStack(alignment: .leading, spacing: 5) {
            Text("Files").font(.system(size: 11, weight: .semibold)).foregroundStyle(EK.muted).padding(.horizontal, EK.pad)
            if sources.count > 6 { ScrollView { group }.frame(height: 262) } else { group }
        }
    }

    /// "2 properties · the folder has a note of this name", "Folder, 18 notes in 3 subfolders".
    private func detail(_ s: MarkdownSource, _ taken: Set<String>) -> String {
        if s.notes.isEmpty, let why = s.skipped.first?.why { return why == .empty ? String(localized: "Empty, will be skipped") : String(localized: "Larger than 2 MB, will be skipped") }
        var parts: [String] = []
        if s.kind != .file {
            let n = String(localized: "\(s.notes.count) notes")
            let kind = s.kind == .zip ? "ZIP" : String(localized: "Folder")
            parts.append(kind + ", " + (s.subfolders > 0 ? n + " " + String(localized: "in \(s.subfolders) subfolders") : n))
            if !s.skipped.isEmpty { parts.append(String(localized: "\(s.skipped.count) skipped")) }
        }
        if !s.properties.isEmpty { parts.append(String(localized: "\(s.properties.count) properties")) } else if s.kind == .file { parts.append(String(localized: "No metadata")) }
        if s.notes.contains(where: { taken.contains($0.path) }) { parts.append(String(localized: "the place has a note of this name")) }
        return parts.joined(separator: " · ")
    }

    // MARK: destination

    private var placeTitle: String {
        guard let tree = store.tree else { return "" }
        let folders = target.parentId.map { tree.ancestry($0).reversed().map(\.title) } ?? []
        return ([tree.collection(target.collectionId)?.name ?? ""] + folders).joined(separator: " › ")
    }

    private var place: some View {
        Button { openPlaces() } label: {
            HStack(spacing: 6) {
                Image(systemName: "folder").font(.system(size: 11)).foregroundStyle(EK.muted)
                Text(verbatim: placeTitle).lineLimit(1).truncationMode(.head)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold))
            }
            .padding(.leading, 8).padding(.trailing, 6).frame(height: 22).frame(maxWidth: 340, alignment: .trailing).fixedSize(horizontal: true, vertical: false)
            .background(EK.cell, in: .rect(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(EK.line, lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(PlaceMenu.Anchor(menu: folderMenu))
        .accessibilityLabel(Text("Import Into")).accessibilityValue(Text(verbatim: placeTitle))
    }

    private func openPlaces() {
        guard let tree = store.tree else { return }
        folderMenu.open(tree, current: target) { target = $0 } newFolder: { newFolder() }
    }

    private func newFolder() {
        Task {
            guard let name = await PlaceMenu.askName(on: importer.window?.attachedSheet, in: importer.placePhrase(target, store.tree)) else { return }
            if let id = await store.create(.folder, in: target.collectionId, parent: target.parentId, title: name) {
                target = ImportTarget(collectionId: target.collectionId, parentId: id)
            }
        }
    }

    // MARK: metadata

    private var names: [String] {
        var seen: Set<String> = []
        return sources.flatMap(\.properties).filter { seen.insert($0.lowercased()).inserted }
    }

    private func known(_ name: String) -> PropDef? { defs?.first { $0.name.lowercased() == name.lowercased() } }

    private var footnote: Text? {
        if names.isEmpty { return nil }
        if !metadata { return Text("The YAML header is left out, only the text of the note is imported.") }
        guard defs != nil, names.contains(where: { known($0) == nil }) else { return nil }
        return Text("New properties are added to the whole collection \(store.tree?.collection(target.collectionId)?.name ?? "").")
    }

    @ViewBuilder private var metadataGroup: some View {
        let used = names.compactMap { known($0)?.name }, new = names.filter { known($0) == nil }
        EKGroup(heading: "Metadata") {
            VStack(spacing: 0) {
                EKRow {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Import Metadata")
                        Text("The YAML header becomes properties").font(.system(size: 11)).foregroundStyle(EK.muted)
                    }
                    Spacer(minLength: 8)
                    Toggle("Import Metadata", isOn: $metadata).toggleStyle(.switch).controlSize(.small).labelsHidden().tint(EK.accent)
                }
                .frame(minHeight: 46)
                if metadata, defs != nil {
                    VStack(spacing: 0) {
                        if !used.isEmpty { chips("Will Be Used", used, new: false) }
                        if !new.isEmpty { chips("Will Be Created", new, new: true) }
                    }
                    .transition(.opacity)
                }
            }
            .clipped()
            .animation(reduceMotion ? nil : .settle(0.2), value: metadata)
        }
    }

    private func chips(_ label: LocalizedStringKey, _ names: [String], new: Bool) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(EK.line).frame(height: 0.5)
            EKRow {
                Text(label)
                Spacer(minLength: 16)
                FlowLayout(spacing: 5, trailing: true) {
                    ForEach(names.prefix(20), id: \.self) { n in
                        Text(verbatim: n).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                            .foregroundStyle(new ? EK.accent : EK.ink)
                            .padding(.horizontal, 8).frame(height: 19)
                            .background(new ? EK.accent.opacity(0.14) : EK.fill, in: .capsule)
                    }
                    if names.count > 20 { Text(verbatim: "+\(names.count - 20)").font(.system(size: 11)).foregroundStyle(EK.muted).frame(height: 19) }
                }
                .frame(maxWidth: 320).fixedSize(horizontal: false, vertical: true)
            }
            .frame(minHeight: 36)
        }
    }

    // MARK: going

    private func go() {
        Task {
            if await importer.run(sources, into: target, metadata: metadata, from: form.origin == .settings ? .settings : .sheet, store: store, model: model) {
                importer.form = nil
            }
        }
    }

    private func progress(_ u: MarkdownImporter.Upload) -> some View {
        let total = u.total ?? 0, sent = min(u.sent, total), all = u.total != nil && sent >= total
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Importing \(u.notes) notes").font(.system(size: 13, weight: .bold)).accessibilityAddTraits(.isHeader)
                ProgressView(value: u.total == nil ? nil : Double(sent), total: Double(max(total, 1))).progressViewStyle(.linear)
                    .animation(.linear(duration: 0.2), value: sent)
                (u.total == nil ? Text("Preparing the files…") : all ? Text("The server is saving the notes…")
                     : Text("Sending to the server, \(sent.formatted(.byteCount(style: .file))) of \(total.formatted(.byteCount(style: .file)))"))
                    .font(.system(size: 12)).foregroundStyle(EK.muted).monospacedDigit()
            }
            .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 14)
            Rectangle().fill(EK.line).frame(height: 0.5)
            HStack {
                Spacer()
                // once everything is sent the server finishes on its own; Undo takes it back
                Button("Cancel") { importer.cancelUpload() }.buttonStyle(EKButtonStyle()).keyboardShortcut(.cancelAction).disabled(all || u.total == nil)
            }
            .padding(.horizontal, 14).padding(.vertical, 12).background(EK.cell)
        }
        .frame(width: 340)
    }
}

/// The menu of places: every collection one may write to with its folders indented under it, and New Folder. An AppKit
/// menu, as SwiftUI's cannot indent an item together with its icon.
@MainActor
private final class PlaceMenu: NSObject {
    weak var anchor: NSView?
    private var pick: ((ImportTarget) -> Void)?
    private var create: (() -> Void)?

    struct Anchor: NSViewRepresentable {
        let menu: PlaceMenu
        func makeNSView(context: Context) -> NSView { let v = NSView(); menu.anchor = v; return v }
        func updateNSView(_ v: NSView, context: Context) { menu.anchor = v }
    }

    func open(_ tree: NoteTree, current: ImportTarget, pick: @escaping (ImportTarget) -> Void, newFolder: @escaping () -> Void) {
        guard let anchor else { return }
        self.pick = pick
        create = newFolder
        let menu = NSMenu()
        var chosen: NSMenuItem?
        func add(_ title: String, _ target: ImportTarget, _ depth: Int, _ color: NSColor) {
            let item = NSMenuItem(title: title, action: #selector(picked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = target
            item.indentationLevel = depth
            item.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(paletteColors: [color]))
            Self.showImage(item)
            if target.id == current.id { item.state = .on; chosen = item }
            menu.addItem(item)
        }
        func walk(_ collection: String, _ parent: String?, _ depth: Int) {
            for f in tree.folders(collection, parent) {
                add(f.title, ImportTarget(collectionId: collection, parentId: f.id), depth, f.color.map { NSColor(Color(hex: $0)) } ?? .secondaryLabelColor)
                walk(collection, f.id, depth + 1)
            }
        }
        for c in tree.collections where c.canEdit {
            add(c.name, ImportTarget(collectionId: c.id, parentId: nil), 0, c.color.map { NSColor(Color(hex: $0)) } ?? .controlAccentColor)
            walk(c.id, nil, 1)
        }
        menu.addItem(.separator())
        let new = NSMenuItem(title: String(localized: "New Folder…"), action: #selector(makeFolder), keyEquivalent: "")
        new.target = self
        new.image = NSImage(systemSymbolName: "folder.badge.plus", accessibilityDescription: nil)
        Self.showImage(new)
        menu.addItem(new)
        menu.popUp(positioning: chosen, at: NSPoint(x: 0, y: anchor.isFlipped ? 0 : anchor.bounds.height), in: anchor)
    }

    /// macOS 27 hides the images of menu items unless told otherwise; here they tell collections apart by colour.
    private static func showImage(_ item: NSMenuItem) {
        #if compiler(>=6.4) // the release runner may still have an older SDK
        if #available(macOS 27, *) { item.preferredImageVisibility = .visible }
        #endif
    }

    @objc private func picked(_ item: NSMenuItem) { if let t = item.representedObject as? ImportTarget { pick?(t) } }
    @objc private func makeFolder() { create?() }

    /// The name of a new folder inside `place`; nil when cancelled or empty.
    static func askName(on window: NSWindow?, in place: String) async -> String? {
        let alert = NSAlert()
        alert.messageText = String(localized: "New Folder")
        alert.informativeText = String(localized: "It will be created \(place).")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 228, height: 24))
        field.placeholderString = String(localized: "Folder Name")
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Create"))
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"
        alert.window.initialFirstResponder = field
        let r = if let window { await alert.beginSheetModal(for: window) } else { alert.runModal() }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return r == .alertFirstButtonReturn && !name.isEmpty ? name : nil
    }
}

// MARK: - into an open note

/// Markdown dropped into the text of a note (design: "Co udělat se souborem").
@MainActor
enum NoteTextDrop {
    enum Answer { case importNotes, insertText, attach }

    static func ask(_ urls: [URL], note: String, place: String?, canInsert: Bool, on window: NSWindow?) async -> Answer? {
        let plain = urls.allSatisfy { !$0.hasDirectoryPath && $0.pathExtension.lowercased() != "zip" }
        let one = urls.count == 1
        var options: [(String, Answer?)] = []
        if place != nil { options.append((one && plain ? String(localized: "Import as New Note") : String(localized: "Import as New Notes"), .importNotes)) }
        if one, plain, canInsert { options.append((String(localized: "Insert Text into the Note"), .insertText)) }
        if plain { options.append((one ? String(localized: "Attach as File") : String(localized: "Attach as Files"), .attach)) }
        guard !options.isEmpty else { return nil }
        options.append((String(localized: "Cancel"), nil))
        var text: [String] = []
        if let place { text.append(one && plain ? String(localized: "The new note is made \(place).") : String(localized: "The new notes are made \(place).")) }
        if one, plain, canInsert { text.append(String(localized: "The text goes into “\(note)” where you dropped the file.")) }
        let title = one ? String(localized: "What should be done with \(urls[0].lastPathComponent)?") : String(localized: "What should be done with \(urls.count) files?")
        let a = await MarkdownImporter.ask(on: window, title, text.joined(separator: " "), options.map(\.0), cancel: options.count - 1)
        return options.indices.contains(a.button) ? options[a.button].1 : nil
    }
}
#endif
