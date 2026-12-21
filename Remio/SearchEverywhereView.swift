import RemioCore
import SwiftUI
#if os(iOS)
import GameController
#endif

/// What the place showing Search Everywhere does for it: the Mac's panel or the iPad's sheet.
struct SearchHost {
    var close: () -> Void
    /// Closes the search and brings back the window under it, before a result is shown there.
    var returnToWindow: () -> Void
    /// A result in a window of its own (Mac only).
    var newWindow: ((SearchWindowTarget) -> Void)?
}

enum SearchWindowTarget { case note(String), list(String) }

/// How the search was opened: from where, and whether it starts narrowed to that place (the search button of a
/// screen) or everywhere (⌘K).
struct SearchRequest: Identifiable {
    let id = UUID()
    var place: SearchPlace?
    var narrowed = false
}

#if os(iOS)
/// The magnifier of a screen: Search Everywhere narrowed to what the screen shows.
struct SearchButton: View {
    var place: SearchPlace?
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.search = SearchRequest(place: place, narrowed: true) } label: {
            Label("Search", systemImage: "magnifyingglass")
        }
    }
}
#endif

/// Bumped on every show: the view clears its query and plays its entrance.
@MainActor @Observable
final class SearchSession {
    var count = 0
    @ObservationIgnored var request = SearchRequest()
    /// The panel's keys (Mac): the panel hands them here before its text field and the menu bar see them.
    @ObservationIgnored var key: ((SearchKey) -> Bool)?

    init(_ request: SearchRequest = SearchRequest()) { self.request = request }
}

enum SearchKey { case up, down, openNew, escape, scope, delete }

/// A row of the results.
private struct Hit: Identifiable, Equatable {
    enum Kind: Equatable { case note, task, event, recent, searchAll, newTask, newEvent, newNote }
    enum Group: Int { case events, notes, tasks, recent, actions }
    let id: String
    let kind: Kind
    let group: Group
    let title: String
    var meta = ""
    /// The text shown in the preview: the note's text found, the task's notes, the event's place.
    var snippet = ""
    var color: Color = .accentColor
    var symbol = "doc.text"
    /// The task, note, event, list, calendar or collection id.
    var target = ""
    var listId = ""
    var done = false

    var isResult: Bool { kind == .note || kind == .task || kind == .event }
}

/// Search Everywhere, ⌘K (D-111, as on the web): tasks, notes and events at once, or only what the place it was opened
/// from holds. Tasks and events are matched on this device, notes by the server. With nothing typed it shows the recent
/// searches; with nothing found the query can become a task, an event or a note.
struct SearchEverywhereView: View {
    let session: SearchSession
    let host: SearchHost
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var compact: Bool { sizeClass == .compact }
    private var hasKeyboard: Bool { GCKeyboard.coalesced != nil }
    #else
    private let compact = false
    private let hasKeyboard = true
    #endif
    @State private var query = ""
    @State private var selected: String?
    @State private var narrowed = false
    @State private var place: SearchPlace?
    @State private var noteHits: [NoteSearchHit] = []
    /// The query the notes on screen were searched for: until it is the one typed, the old ones stay up.
    @State private var answered = ""
    @State private var offline = false
    @State private var recent: [String] = []
    /// Task ids in the order of the query they were found for: a task completed here keeps its row until the panel
    /// closes or the query changes.
    @State private var taskOrder: [String] = []
    @State private var shown = false
    @FocusState private var focused: Bool

    private var notes: NotesStore? { model.notes }
    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }
    private var pending: Bool { notes != nil && !trimmed.isEmpty && answered != trimmed }
    private var recentKey: String { "search.recent." + (model.me?.id ?? "") }

    /// The row the keyboard acts on. Without a keyboard nothing looks selected until something is pointed at.
    private func current(_ rows: [Hit]) -> Hit? { rows.first { $0.id == selected } ?? rows.first }

    var body: some View {
        let rows = rows()
        let current = current(rows)
        VStack(spacing: 0) {
            field
            scopes
            Divider()
            HStack(spacing: 0) {
                results(rows, current: hasKeyboard || selected != nil ? current : nil)
                if !compact, let current, current.isResult {
                    Divider()
                    SearchPreview(hit: current, query: trimmed, open: { open(current, newWindow: false) },
                                  openNew: canOpenNew(current) ? { open(current, newWindow: true) } : nil)
                        .frame(width: 300)
                }
            }
            .frame(maxHeight: .infinity)
            if hasKeyboard {
                Divider()
                footer
            }
        }
        #if os(macOS)
        .frame(width: 780, height: 560)
        .background(.regularMaterial)
        .clipShape(.rect(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.primary.opacity(0.12), lineWidth: 0.5) }
        #else
        .frame(idealWidth: 780, maxWidth: compact ? .infinity : 780, idealHeight: 560, maxHeight: compact ? .infinity : 560)
        // swiping down or Esc with something typed must not throw the search away
        .interactiveDismissDisabled(!query.isEmpty)
        #endif
        .scaleEffect(shown || reduceMotion ? 1 : 0.98)
        .background { keys }
        .onAppear { session.key = { key in handle(key) } }
        .onChange(of: session.count, initial: true) {
            query = ""
            selected = nil
            place = session.request.place
            narrowed = session.request.narrowed && place != nil
            noteHits = []
            answered = ""
            offline = false
            recent = UserDefaults.standard.stringArray(forKey: recentKey) ?? []
            // the field takes the keyboard once the panel or sheet is on screen; set at once it can go to a row
            focused = false
            Task { @MainActor in focused = true }
            shown = false
            withAnimation(.snappy(duration: 0.15)) { shown = true }
            if let notes, notes.tree == nil { Task { await notes.refresh() } }
        }
        .onChange(of: trimmed) { refresh() }
        .onChange(of: narrowed) { refresh() }
        .task(id: trimmed) {
            let q = trimmed
            guard !q.isEmpty, let notes else { noteHits = []; answered = ""; return }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            var found: [NoteSearchHit] = []
            var failed = false
            do throws(APIError) {
                found = try await notes.service.searchNotes(q)
            } catch {
                if case .network = error { failed = true }
            }
            guard !Task.isCancelled else { return }
            noteHits = Array(found.prefix(searchNoteLimit))
            offline = failed
            answered = q
        }
    }

    // MARK: parts

    private var field: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.system(size: compact ? 17 : 20)).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search tasks, notes and events…", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: compact ? 17 : 22))
                .focused($focused)
                #if os(iOS)
                .submitLabel(.search)
                .onKeyPress(.escape) { _ = handle(.escape); return .handled }
                .onKeyPress(.tab) { handle(.scope) ? .handled : .ignored }
                .onKeyPress(.upArrow) { _ = handle(.up); return .handled }
                .onKeyPress(.downArrow) { _ = handle(.down); return .handled }
                .onKeyPress(.delete) { handle(.delete) ? .handled : .ignored }
                #endif
                .onSubmit {
                    if let hit = current(rows()) { open(hit, newWindow: false) }
                    focused = true // the caret stays in the field
                }
            if !query.isEmpty {
                Button { query = ""; focused = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        .frame(width: compact ? 44 : 28, height: compact ? 44 : 28).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .focusable(false) // the keyboard stays in the search field; arrows and Return pick
                .help(Text("Clear"))
                .accessibilityLabel(Text("Clear"))
            }
            if compact {
                Button("Cancel", action: host.close)
                    .frame(minHeight: touchTarget)
            }
        }
        .padding(.horizontal, compact ? 16 : 20)
        .frame(height: 62)
    }

    private var scopes: some View {
        HStack(spacing: 6) {
            chip("Everywhere", on: !narrowed) { narrowed = false }
            switch place {
            case .list: chip("In This List", on: narrowed) { narrowed = true }
            case .collection: chip("In This Collection", on: narrowed) { narrowed = true }
            case .calendar: chip("Calendar", on: narrowed) { narrowed = true }
            case nil: EmptyView()
            }
            Spacer()
        }
        .padding(.horizontal, 16).padding(.bottom, 14)
    }

    private func chip(_ title: LocalizedStringKey, on: Bool, pick: @escaping () -> Void) -> some View {
        Button { pick(); selected = nil; focused = true } label: {
            Text(title).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).frame(height: compact ? 34 : 28)
                .foregroundStyle(on ? Color.white : Color.primary)
                .background(on ? Color.accentColor : Color.primary.opacity(0.06), in: .capsule)
                .frame(minHeight: compact ? 44 : 28)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusable(false) // the keyboard stays in the search field; arrows and Return pick
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func results(_ rows: [Hit], current: Hit?) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !trimmed.isEmpty && !pending && !rows.contains(where: \.isResult) {
                        Text("Nothing found").font(.headline).foregroundStyle(.secondary).padding(12)
                    }
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, hit in
                        if hit.group != .actions && (i == 0 || rows[i - 1].group != hit.group) { header(hit.group) }
                        SearchRow(hit: hit, query: trimmed, selected: hit.id == current?.id,
                                  toggle: hit.kind == .task ? { toggle(hit) } : nil,
                                  forget: hit.kind == .recent ? { forget(hit.title) } : nil,
                                  pick: { open(hit, newWindow: false) })
                            .id(hit.id)
                            .onHover { if $0 { selected = hit.id } }
                    }
                    if offline && !trimmed.isEmpty {
                        Label("Notes cannot be searched without a connection.", systemImage: "wifi.slash")
                            .font(.caption).foregroundStyle(.secondary).padding(12)
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 6)
            }
            .onChange(of: selected) { if let selected { proxy.scrollTo(selected) } }
        }
    }

    private func header(_ g: Hit.Group) -> some View {
        Text(g.title)
            .font(.system(size: 11.5, weight: .bold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }

    private var footer: some View {
        HStack(spacing: 16) {
            hint("↑ ↓", "Select")
            hint("↩", "Open")
            if !trimmed.isEmpty && host.newWindow != nil { hint("⌘↩", "In New Window") }
            if place != nil { hint("⇥", "Scope") }
            Spacer()
            hint("esc", query.isEmpty ? "Close" : "Clear")
        }
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 18).frame(height: 38)
        .background(.primary.opacity(0.025))
    }

    private func hint(_ key: String, _ what: LocalizedStringKey) -> some View {
        HStack(spacing: 5) {
            Text(verbatim: key).padding(.horizontal, 6).padding(.vertical, 1)
                .background(.primary.opacity(0.06), in: .rect(cornerRadius: 5))
            Text(what)
        }
    }

    // MARK: keys

    /// ⌘Return opens in a new window: a button, so it wins over the menu bar's own. The iPad's other keys are on the
    /// field; the Mac's panel takes them all before the field does.
    private var keys: some View {
        Button("") { _ = handle(.openNew) }.keyboardShortcut(.return, modifiers: .command)
            .opacity(0)
            .accessibilityHidden(true)
    }

    /// False lets the key go on to the field.
    private func handle(_ key: SearchKey) -> Bool {
        let rows = rows()
        let current = current(rows)
        switch key {
        case .down: move(rows, current, by: 1)
        case .up: move(rows, current, by: -1)
        case .openNew:
            if let current, canOpenNew(current) { open(current, newWindow: true) }
        case .escape:
            if query.isEmpty { host.close() } else { query = "" }
        case .scope:
            guard place != nil else { return false }
            narrowed.toggle(); selected = nil
        case .delete:
            guard query.isEmpty, let current, current.kind == .recent else { return false }
            forget(current.title)
        }
        return true
    }

    private func move(_ rows: [Hit], _ current: Hit?, by step: Int) {
        guard !rows.isEmpty else { return }
        let i = rows.firstIndex { $0.id == current?.id } ?? 0
        selected = rows[(i + step + rows.count) % rows.count].id
    }

    // MARK: results

    private func refresh() {
        selected = nil
        var listId: String?
        if narrowed, case .list(let id) = place { listId = id }
        taskOrder = model.library.globalSearch(trimmed, listId: listId).map(\.id)
    }

    private func rows() -> [Hit] {
        guard !trimmed.isEmpty else {
            return recent.map { Hit(id: "r:" + $0, kind: .recent, group: .recent, title: $0, color: .gray, symbol: "clock") }
        }
        let hits = searchGroupOrder(place: place, narrowed: narrowed).flatMap { kind in
            switch kind {
            case .event: eventHits()
            case .note: noteRows()
            case .task: taskOrder.compactMap { model.library.task($0) }.map(taskHit)
            }
        }
        return hits.isEmpty && !pending ? actionRows() : hits
    }

    private func eventHits() -> [Hit] {
        searchEvents(model.cal, query: trimmed, today: CalDay.today(), limit: searchEventLimit).map { h in
            let when = [CalSearchResults.when(h), h.recurring ? String(localized: "Repeats") : nil].compactMap { $0 }.joined(separator: " · ")
            return Hit(id: "e:" + h.id, kind: .event, group: .events, title: h.title.isEmpty ? String(localized: "New Event") : h.title,
                       meta: [h.calendarName, when].joined(separator: " · "), snippet: h.location,
                       color: model.cal.calMap[h.calendarId]?.tint ?? .gray, symbol: "calendar", target: h.id)
        }
    }

    private func noteRows() -> [Hit] {
        let tree = notes?.tree
        var here: String?
        if narrowed, case .collection(let id) = place { here = id }
        return noteHits.filter { here == nil || $0.collectionId == here }.map { h in
            var path: [String] = []
            if let tree {
                if let name = tree.collection(h.collectionId)?.name { path.append(name) }
                path += tree.ancestry(h.id).dropFirst().reversed().map(\.title)
            }
            return Hit(id: "n:" + h.id, kind: .note, group: .notes, title: displayTitle(h.title), meta: path.joined(separator: " › "), snippet: h.snippet,
                       color: .orange, symbol: "doc.text", target: h.id)
        }
    }

    private func taskHit(_ t: TaskItem) -> Hit {
        let lib = model.library
        let list = lib.list(t.listId)
        let when = t.remindDate.map { [DateText.day($0, today: lib.today), t.remindTime.map(DateText.time)].compactMap { $0 }.joined(separator: " ") }
        return Hit(id: "t:" + t.id, kind: .task, group: .tasks, title: t.title,
                   meta: [list?.name, when].compactMap { $0 }.joined(separator: " · "),
                   snippet: t.notes, color: Color(hex: list?.color), symbol: "circle",
                   target: t.id, listId: t.listId, done: t.isDone)
    }

    /// No dead ends: with nothing found the query can become a task, an event or a note, each only where it has a
    /// list, a calendar or a collection to go to.
    private func actionRows() -> [Hit] {
        var out: [Hit] = []
        if narrowed {
            out.append(Hit(id: "all", kind: .searchAll, group: .actions, title: String(localized: "Search Everywhere"), symbol: "magnifyingglass"))
        }
        var openList: TaskList?
        if case .list(let id) = place { openList = model.library.list(id) }
        if let list = openList ?? model.library.lists.first {
            out.append(Hit(id: "+t", kind: .newTask, group: .actions, title: String(localized: "New Task “\(trimmed)”"),
                           meta: String(localized: "in the list \(list.name)"), symbol: "checklist", listId: list.id))
        }
        if let c = model.cal.calendar(preferred: model.me?.prefs?.defaultCalendarId) {
            out.append(Hit(id: "+e", kind: .newEvent, group: .actions, title: String(localized: "New Event “\(trimmed)”"),
                           meta: String(localized: "in the calendar \(c.name)"), color: c.tint, symbol: "calendar.badge.plus", target: c.id))
        }
        let writable = notes?.tree?.collections.filter { $0.role != .viewer } ?? []
        var openCollection: NoteCollection?
        if case .collection(let id) = place { openCollection = writable.first { $0.id == id } }
        if let c = openCollection ?? writable.first {
            out.append(Hit(id: "+n", kind: .newNote, group: .actions, title: String(localized: "New Note “\(trimmed)”"),
                           meta: String(localized: "in the collection \(c.name)"), color: .orange, symbol: "square.and.pencil", target: c.id))
        }
        return out
    }

    // MARK: actions

    private func canOpenNew(_ hit: Hit) -> Bool {
        host.newWindow != nil && (hit.kind == .note || hit.kind == .task)
    }

    private func toggle(_ hit: Hit) {
        if let t = model.library.task(hit.target) { model.toggleDone(t) }
    }

    private func save(_ list: [String]) {
        recent = list
        UserDefaults.standard.set(list, forKey: recentKey)
    }

    private func forget(_ title: String) {
        save(RecentSearches.removing(title, from: recent))
        selected = nil
        focused = true
    }

    private func open(_ hit: Hit, newWindow: Bool) {
        switch hit.kind {
        case .recent: query = hit.title; focused = true; return
        case .searchAll: narrowed = false; focused = true; return
        default: break
        }
        save(RecentSearches.adding(trimmed, to: recent))
        if newWindow, let window = host.newWindow {
            if hit.kind == .note { window(.note(hit.target)) } else if hit.kind == .task { window(.list(hit.listId)) }
            return
        }
        switch hit.kind {
        case .task:
            host.returnToWindow(); model.module = .tasks; model.taskToOpen = hit.target
        case .event:
            host.returnToWindow(); model.module = .calendar; model.eventToOpen = EventTarget(id: hit.target, rid: nil)
        case .note:
            host.returnToWindow(); model.module = .notes; model.noteToOpen = hit.target
        case .newTask:
            guard let id = model.addSmartTask(trimmed, to: hit.listId) else { return }
            host.returnToWindow(); model.module = .tasks; model.taskToOpen = id
        case .newEvent:
            let times = searchEventTimes()
            let id = model.createEvent(calendarId: hit.target, fields: newEventFields(title: trimmed, start: times.start, end: times.end, allDay: false))
            host.returnToWindow(); model.module = .calendar; model.awaitedEvent = id; model.eventToOpen = EventTarget(id: id, rid: nil)
        case .newNote:
            guard let notes else { return }
            let title = trimmed
            host.returnToWindow()
            Task {
                if let id = await notes.create(.note, in: hit.target, parent: nil, title: title) {
                    model.module = .notes; model.noteToOpen = id
                }
            }
        case .recent, .searchAll: break
        }
    }
}

private extension Hit.Group {
    var title: LocalizedStringKey {
        switch self {
        case .events: "Events"
        case .notes: "Notes"
        case .tasks: "Tasks"
        case .recent: "Recent Searches"
        case .actions: ""
        }
    }
}

/// A result: the whole row is one button 44 points high, a task's circle completes it in place (MacHledaniVse).
private struct SearchRow: View {
    let hit: Hit
    let query: String
    let selected: Bool
    let toggle: (() -> Void)?
    /// Removes a recent search.
    let forget: (() -> Void)?
    let pick: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            if let toggle {
                CheckCircle(done: hit.done, font: .system(size: 18), toggle: toggle)
                    .tint(selected ? .white : hit.color)
                    .foregroundStyle(selected ? .white : .secondary)
                    .padding(.leading, 9)
            }
            Button(action: pick) {
                HStack(spacing: 11) {
                    if toggle == nil {
                        Image(systemName: hit.symbol)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(hit.color, in: .rect(cornerRadius: 8))
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(marked(hit.title, hit.isResult ? query : "", selected: selected))
                            .font(.system(size: 13.5, weight: .semibold))
                            .strikethrough(hit.done)
                            .opacity(hit.done ? 0.6 : 1)
                            .lineLimit(1)
                        if !hit.meta.isEmpty {
                            Text(verbatim: hit.meta).font(.system(size: 11.5)).lineLimit(1)
                                .foregroundStyle(selected ? Color.white.opacity(0.85) : .secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    if selected && forget == nil {
                        HStack(spacing: 4) {
                            Text("Open")
                            Text(verbatim: "↩").padding(.horizontal, 5).background(.white.opacity(0.22), in: .rect(cornerRadius: 4))
                        }
                        .font(.system(size: 11))
                    }
                }
                .padding(.horizontal, 10)
                .frame(minHeight: touchTarget)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focusable(false) // the keyboard stays in the search field; arrows and Return pick
            .accessibilityLabel(Text(verbatim: [hit.title, hit.meta].filter { !$0.isEmpty }.joined(separator: ", ")))
            if let forget {
                Button(action: forget) {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .semibold))
                        .frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .focusable(false)
                .foregroundStyle(selected ? Color.white : Color.secondary)
                .help(Text("Remove from Recent Searches"))
                .accessibilityLabel(Text("Remove \(hit.title) from recent searches"))
            }
        }
        .foregroundStyle(selected ? .white : .primary)
        .background(selected ? Color.accentColor : .clear, in: .rect(cornerRadius: 10))
    }
}

/// The preview of the selected result, with the way to open it (MacHledaniVse).
private struct SearchPreview: View {
    let hit: Hit
    let query: String
    let open: () -> Void
    let openNew: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(kind).font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary).textCase(.uppercase)
            Text(verbatim: hit.title).font(.system(size: 19, weight: .heavy)).lineLimit(3)
            if !hit.meta.isEmpty {
                Text(verbatim: hit.meta).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
            }
            if !hit.snippet.isEmpty {
                Text(marked(hit.snippet, query, selected: false)).font(.system(size: 13)).lineSpacing(2).lineLimit(9)
            }
            Spacer(minLength: 0)
            Button(action: open) {
                HStack { Text(openTitle); Spacer(); Text(verbatim: "↩").opacity(0.75) }
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .focusable(false) // the keyboard stays in the search field; arrows and Return pick
            .controlSize(.large)
            if let openNew {
                Button(action: openNew) {
                    HStack { Text("Open in New Window"); Spacer(); Text(verbatim: "⌘↩").opacity(0.75) }
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .focusable(false) // the keyboard stays in the search field; arrows and Return pick
                .controlSize(.large)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.background.opacity(0.5))
    }

    private var kind: LocalizedStringKey {
        switch hit.kind {
        case .note: "Note"
        case .task: "Task"
        default: "Event"
        }
    }

    private var openTitle: LocalizedStringKey {
        switch hit.kind {
        case .note: "Open in Notes"
        case .task: "Open in Tasks"
        default: "Open in Calendar"
        }
    }
}

/// The letters that matched marked in the text: yellow, or lighter on a selected row.
private func marked(_ text: String, _ query: String, selected: Bool) -> AttributedString {
    var a = AttributedString(text)
    for r in WordMatch.highlights(text, query) {
        let s = a.index(a.startIndex, offsetByCharacters: r.lowerBound), e = a.index(s, offsetByCharacters: r.count)
        a[s..<e].backgroundColor = selected ? Color.white.opacity(0.28) : Color.yellow.opacity(0.45)
    }
    return a
}
