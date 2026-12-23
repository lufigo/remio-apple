import RemioCore
import SwiftUI

/// "Information" of a note (IphoneVlastnosti on iPhone as a sheet, IpadPoznamkyInfo on iPad as a side panel):
/// its properties with an editor each, what it links to, what links to it, and who made it.
struct NoteInfoView: View {
    let extras: NoteExtras
    let store: NotesStore
    let editable: Bool
    let openNote: (String) -> Void
    /// On iPad the information is a column beside the split view (`NotesView`): it shows its title and Close in the
    /// list, as the design has them.
    var panel = false
    var close: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var newProperty = false
    @State private var showHistory = false

    var body: some View {
        NavigationStack {
            container {
                if panel {
                    HStack {
                        Text("Information").font(.title3.bold())
                        Spacer()
                        #if os(iOS)
                        // the Mac closes its inspector from the toolbar and with ⌥⌘I (MacPoznamky)
                        Button(action: close) { Label("Close", systemImage: "xmark.circle.fill") }
                            .labelStyle(.iconOnly).font(.title2).foregroundStyle(.secondary).buttonStyle(.plain)
                        #endif
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 0, trailing: 4))
                }
                NoteCard("Properties") {
                    ForEach(extras.shown) { d in
                        PropertyRow(def: d, value: extras.values[d.id], extras: extras, store: store, editable: editable)
                            .swipeActions {
                                if editable { Button("Remove", systemImage: "minus.circle", role: .destructive) { extras.remove(d.id) } }
                            }
                            #if os(macOS)
                            .contextMenu {
                                if editable { Button("Remove", systemImage: "minus.circle", role: .destructive) { extras.remove(d.id) } }
                            }
                            #endif
                    }
                    if extras.shown.isEmpty && !editable {
                        Text("No properties").foregroundStyle(.secondary)
                    }
                    if editable {
                        Menu {
                            ForEach(extras.unused) { d in
                                Button { extras.add(d) } label: { Label(d.name, systemImage: Self.symbol(d.type)) }
                            }
                            if extras.collectionId != nil {
                                if !extras.unused.isEmpty { Divider() }
                                Button { newProperty = true } label: { Label("New Property…", systemImage: "plus") }
                            }
                        } label: {
                            Label("Add Property", systemImage: "plus")
                        }
                        #if os(macOS)
                        // a row of the card in the accent colour, not a button with an arrow (MacPoznamkyInformace)
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                        .foregroundStyle(Color.accentColor)
                        #endif
                        .disabled(extras.unused.isEmpty && extras.collectionId == nil)
                    }
                }
                if !extras.refs.notes.isEmpty || !extras.refs.tasks.isEmpty {
                    NoteCard("Links") {
                        ForEach(extras.refs.notes, id: \.id) { r in
                            Button { open(r.id) } label: { Label(displayTitle(r.title), systemImage: "doc.text") }
                                .cardButton()
                        }
                        ForEach(extras.refs.tasks, id: \.id) { r in
                            let state = extras.taskStates[r.id]
                            Label {
                                Text(verbatim: r.title).strikethrough(state?.done == true).foregroundStyle(state?.deleted == true ? .secondary : .primary)
                            } icon: {
                                Image(systemName: state?.done == true ? "checkmark.circle.fill" : "circle")
                            }
                            .accessibilityValue(Text(state?.done == true ? "Task completed" : "Task not completed"))
                        }
                    }
                }
                if let backlinks = extras.info?.backlinks, !backlinks.isEmpty {
                    NoteCard(macPanel ? "Links Here" : "Backlinks") {
                        ForEach(backlinks) { b in
                            Button { open(b.id) } label: { Label(displayTitle(b.title), systemImage: "doc.text") }
                                .cardButton()
                        }
                    }
                }
                NoteCommentsSection(social: extras.social)
                if extras.social.canEdit && !macPanel {
                    Section("History") {
                        let versions = LabeledContent("Versions") {
                            if let n = extras.social.versions?.count { Text(n, format: .number) }
                        }
                        if panel {
                            // a link in the panel would push onto the note's column, so the history gets its own sheet
                            Button { showHistory = true } label: {
                                HStack(spacing: 10) {
                                    versions
                                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                                }
                            }
                            .tint(.primary)
                        } else {
                            NavigationLink { NoteHistoryView(social: extras.social) } label: { versions }
                        }
                    }
                    .task { await extras.social.loadVersions() }
                }
                if let info = extras.info, !macPanel {
                    Section {
                        if !info.createdBy.isEmpty { LabeledContent("Created by", value: info.createdBy) }
                        if let d = NoteDates.parse(info.createdAt) { LabeledContent("Created", value: d.formatted(date: .abbreviated, time: .shortened)) }
                        if let d = NoteDates.parse(info.updatedAt) { LabeledContent("Modified", value: d.formatted(date: .abbreviated, time: .shortened)) }
                        LabeledContent("Words", value: info.words.formatted())
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(panel ? Text(verbatim: "") : Text("Information"))
            .titleMode(.inline)
            .toolbar {
                if !panel {
                    ToolbarItem(placement: .confirmationAction) {
                        Button { dismiss() } label: { Label("Close", systemImage: "xmark") }
                    }
                }
            }
            .overlay { if extras.info == nil { ProgressView() } }
            #if os(macOS)
            // the Mac's inspector ends with one line: when, how long, and the history (MacPoznamky)
            .safeAreaInset(edge: .bottom) { if panel { macFooter } }
            #endif
            .sheet(isPresented: $newProperty) { NewPropertySheet(extras: extras) }
            .sheet(isPresented: $showHistory) {
                NavigationStack {
                    NoteHistoryView(social: extras.social)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button { showHistory = false } label: { Label("Close", systemImage: "xmark") }
                            }
                        }
                }
                .macSheet(width: 560, height: 600)
            }
            .alert(Text(extras.social.problem ?? ""), isPresented: Binding(get: { extras.social.problem != nil }, set: { if !$0 { extras.social.problem = nil } })) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    /// The Mac's inspector is a column of cards (MacPoznamkyInformace), the iPhone and iPad keep their grouped list.
    @ViewBuilder private func container(@ViewBuilder _ content: () -> some View) -> some View {
        #if os(macOS)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) { content() }.padding(12)
        }
        .background(EK.ground)
        #else
        List { content() }
        #endif
    }

    /// The Mac's inspector: a footer instead of the History section and the dates (MacPoznamky).
    private var macPanel: Bool {
        #if os(macOS)
        panel
        #else
        false
        #endif
    }

    #if os(macOS)
    private var macFooter: some View {
        HStack(spacing: 4) {
            if let info = extras.info {
                let edited = NoteDates.parse(info.updatedAt).map { NoteInfoView.relative.string(from: $0).localizedLowercase } ?? ""
                Text("Edited \(edited) · \(info.words) words")
            }
            if extras.social.canEdit {
                Text(verbatim: "·")
                Button { extras.historyShown = true } label: { Text("History") + Text(verbatim: " ⌥⌘Y").foregroundStyle(.tertiary) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }

    /// "dnes v 9:41", "včera v 18:03", otherwise the date.
    private static let relative: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        return f
    }()
    #endif

    private func open(_ id: String) {
        dismiss()
        openNote(id)
    }

    static func symbol(_ type: String) -> String {
        switch type {
        case "number": "number"
        case "date": "calendar"
        case "checkbox": "checkmark.square"
        case "select": "chevron.down.circle"
        case "multi": "tag"
        case "url": "link"
        case "user": "person"
        case "note": "doc.text"
        default: "textformat"
        }
    }

    static func typeName(_ type: String) -> LocalizedStringResource {
        switch type {
        case "number": "Number"
        case "date": "Date"
        case "checkbox": "Checkbox"
        case "select": "Select"
        case "multi": "Multi-select"
        case "url": "Link"
        case "user": "Person"
        case "note": "Note"
        default: "Text"
        }
    }
}

/// One property with the editor of its type.
private struct PropertyRow: View {
    let def: PropDef
    let value: JSONValue?
    let extras: NoteExtras
    let store: NotesStore
    let editable: Bool

    var body: some View {
        #if os(macOS)
        HStack(spacing: 8) {
            Image(systemName: NoteInfoView.symbol(def.type)).frame(width: 16).accessibilityHidden(true)
            Text(verbatim: def.name).lineLimit(1)
            Spacer(minLength: 8)
            editor.disabled(!editable).textFieldStyle(.plain).fixedSize(horizontal: ["date", "checkbox", "select", "multi", "user", "note"].contains(def.type), vertical: false)
        }
        #else
        LabeledContent {
            editor.disabled(!editable)
        } label: {
            Label(def.name, systemImage: NoteInfoView.symbol(def.type))
        }
        #endif
    }

    @ViewBuilder private var editor: some View {
        switch def.type {
        case "checkbox":
            Toggle(isOn: Binding(get: { NoteProps.checked(value) }, set: { extras.set(def.id, .bool($0)) })) { Text(verbatim: def.name) }
                .labelsHidden()
        case "number":
            CommitField(initial: NoteProps.number(value).map { $0.formatted(.number.grouping(.never)) } ?? "", keyboard: .decimal) { s in
                let n = Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
                extras.set(def.id, n.map(JSONValue.number))
            }
        case "url":
            HStack {
                CommitField(initial: NoteProps.text(value), keyboard: .url) { extras.set(def.id, .string($0.trimmingCharacters(in: .whitespaces))) }
                if let u = URL(string: NoteProps.text(value)), ["http", "https"].contains(u.scheme?.lowercased() ?? "") {
                    Link(destination: u) { Image(systemName: "arrow.up.right.square") }.accessibilityLabel(Text("Open Link"))
                }
            }
        case "date":
            let day = NoteExtras.day(NoteProps.text(value))
            HStack {
                DatePicker("", selection: Binding(get: { day ?? .now }, set: { extras.set(def.id, .string(NoteExtras.dayString($0))) }), displayedComponents: .date)
                    .labelsHidden()
                    .opacity(day == nil ? 0.4 : 1)
                if day != nil, editable {
                    Button { extras.set(def.id, nil) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).accessibilityLabel(Text("Clear"))
                }
            }
        case "select":
            Menu {
                Button("None") { extras.set(def.id, nil) }
                ForEach(def.options, id: \.name) { o in
                    Button { extras.set(def.id, .string(o.name)) } label: {
                        if NoteProps.text(value) == o.name { Label(o.name, systemImage: "checkmark") } else { Text(verbatim: o.name) }
                    }
                }
            } label: { menuLabel(extras.display(def, value)) }
        case "multi":
            let chosen = NoteProps.multi(value)
            Menu {
                ForEach(def.options, id: \.name) { o in
                    Button {
                        let next = chosen.contains(o.name) ? chosen.filter { $0 != o.name } : chosen + [o.name]
                        extras.set(def.id, .array(next.map(JSONValue.string)))
                    } label: {
                        if chosen.contains(o.name) { Label(o.name, systemImage: "checkmark") } else { Text(verbatim: o.name) }
                    }
                }
            } label: { menuLabel(extras.display(def, value)) }
        case "user":
            Menu {
                Button("None") { extras.set(def.id, nil) }
                ForEach(extras.people) { p in
                    Button { extras.set(def.id, .string(p.userId)) } label: { Text(verbatim: p.displayName) }
                }
            } label: { menuLabel(extras.display(def, value)) }
        case "note":
            Menu {
                Button("None") { extras.set(def.id, nil) }
                ForEach(notes, id: \.id) { n in
                    Button { extras.set(def.id, .string(n.id)) } label: { Text(verbatim: displayTitle(n.title)) }
                }
            } label: { menuLabel(extras.display(def, value)) }
        default:
            CommitField(initial: NoteProps.text(value), keyboard: .text) { extras.set(def.id, .string($0)) }
        }
    }

    private var notes: [NoteListItem] {
        guard let tree = store.tree, let c = extras.collectionId else { return [] }
        return tree.notes(in: .collection(c)).filter { $0.id != extras.noteId }
    }

    private func menuLabel(_ text: String?) -> some View {
        Text(verbatim: text ?? String(localized: "Empty")).foregroundStyle(text == nil ? .secondary : .primary).lineLimit(1)
    }
}

/// A group of the information: a section of the list, on the Mac a card under its heading.
struct NoteCard<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        #if os(macOS)
        EKGroup(heading: title) {
            ForEach(subviews: content) { row in
                EKRow { row }
            }
        }
        #else
        Section(title) { content }
        #endif
    }
}

extension View {
    /// A button that is a row of a card on the Mac.
    @ViewBuilder func cardButton() -> some View {
        #if os(macOS)
        buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading)
        #else
        self
        #endif
    }
}

/// A text field that writes its value when the user is done with it (Return or leaving the field), not per letter.
private struct CommitField: View {
    let initial: String
    let keyboard: KeyboardKind
    let commit: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Empty", text: $text)
            .multilineTextAlignment(.trailing)
            .keyboard(keyboard)
            .capitalization(keyboard == .text ? .sentences : .never)
            .focused($focused)
            .onAppear { text = initial }
            .onChange(of: initial) { if !focused { text = initial } }
            .onChange(of: focused) { if !focused, text != initial { commit(text) } }
            .onSubmit { if text != initial { commit(text) } }
    }
}

/// A new property of the collection: its name and type (the rest is set on the web, D-063).
private struct NewPropertySheet: View {
    let extras: NoteExtras
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var type = "text"
    @State private var saving = false
    private static let types = ["text", "number", "date", "checkbox", "url", "user", "note"]

    private func add() {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty, !saving else { return }
        saving = true
        Task {
            await extras.create(name: name, type: type)
            dismiss()
        }
    }

    var body: some View {
        #if os(macOS)
        mac
        #else
        content.macSheet()
        #endif
    }

    #if os(macOS)
    private var mac: some View {
        MacSheetFrame(title: "New Property", width: 300) {
            EKGroup {
                TextField("Property Name", text: $name).textFieldStyle(.plain)
                    .padding(.horizontal, 10).frame(minHeight: 34)
                    .onSubmit(add)
                EKRow {
                    Text("Type")
                    Spacer()
                    Picker("Type", selection: $type) {
                        ForEach(Self.types, id: \.self) { t in
                            Label { Text(NoteInfoView.typeName(t)) } icon: { Image(systemName: NoteInfoView.symbol(t)) }.tag(t)
                        }
                    }
                    .labelsHidden().fixedSize()
                }
            }
            Text("Choices for select properties are set up in the web app.").font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } actions: {
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Add", action: add).keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || saving)
        }
    }
    #endif

    private var content: some View {
        NavigationStack {
            Form {
                TextField("Property Name", text: $name)
                Picker("Type", selection: $type) {
                    ForEach(Self.types, id: \.self) { t in
                        Label { Text(NoteInfoView.typeName(t)) } icon: { Image(systemName: NoteInfoView.symbol(t)) }.tag(t)
                    }
                }
                Section {} footer: { Text("Choices for select properties are set up in the web app.") }
            }
            .navigationTitle("New Property")
            .titleMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || saving)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// The pills under the title (IphoneVlastnosti): the first values, "+n" for the rest, a tap opens the information.
struct NotePropertyPills: View {
    let extras: NoteExtras
    let open: () -> Void

    var body: some View {
        let pills = extras.pills
        Button(action: open) {
            HStack(spacing: 6) {
                ForEach(Array(pills.prefix(3).enumerated()), id: \.offset) { i, p in
                    Text(verbatim: p.text)
                        .font(.footnote.weight(.medium))
                        .lineLimit(1)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .foregroundStyle(i == 0 ? Color.accentColor : Color.primary)
                        .background(i == 0 ? Color.accentColor.opacity(0.14) : Color.tertiaryFill, in: Capsule())
                }
                if pills.count > 3 {
                    Text(verbatim: "+\(pills.count - 3)").font(.footnote.weight(.medium))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color.tertiaryFill, in: Capsule())
                }
                Image(systemName: "chevron.down").font(.footnote).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Properties"))
        .accessibilityValue(Text(verbatim: pills.map { "\($0.def.name): \($0.text)" }.joined(separator: ", ")))
        .accessibilityHint(Text("Opens the note's information"))
    }
}

/// Picks a note to link to (PoznamkyVlozitOdkaz): every note of the tree but this one, searchable.
struct NoteLinkPicker: View {
    let store: NotesStore
    let exclude: String
    let pick: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        #if os(macOS)
        mac
        #else
        content.macSheet()
        #endif
    }

    #if os(macOS)
    private var mac: some View {
        MacSheetFrame(title: "Link to Note", width: 310) {
            MacPickerSearch(query: $query) { if let first = items.first { choose(first) } }
            if items.isEmpty {
                Text("Nothing found").foregroundStyle(.secondary).frame(maxWidth: .infinity)
            } else {
                MacPickerRows {
                    ForEach(items, id: \.id) { n in
                        MacPickerRow { choose(n) } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: displayTitle(n.title)).lineLimit(1)
                                if let loc = n.location { Text(verbatim: loc).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                            }
                        }
                    }
                }
            }
        } actions: {
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        }
    }

    private func choose(_ n: NoteListItem) {
        pick(n.id, n.title)
        dismiss()
    }
    #endif

    private var content: some View {
        NavigationStack {
            List(items, id: \.id) { n in
                Button {
                    pick(n.id, n.title)
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: displayTitle(n.title)).foregroundStyle(.primary)
                        if let loc = n.location { Text(verbatim: loc).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                .tint(.primary)
            }
            .overlay { if items.isEmpty { ContentUnavailableView.search(text: query) } }
            .searchable(text: $query, placement: .alwaysShown)
            .navigationTitle("Link to Note")
            .titleMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private var items: [NoteListItem] {
        guard let tree = store.tree else { return [] }
        var seen = Set<String>()
        let all = (tree.collections.flatMap { tree.notes(in: .collection($0.id)) } + tree.notes(in: .shared))
            .filter { $0.id != exclude && seen.insert($0.id).inserted }
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? all : all.filter { displayTitle($0.title).localizedStandardContains(q) }
    }
}

/// Picks someone to mention (PoznamkyVlozitZminka): the members of the collection.
struct MentionPicker: View {
    let people: [NotePerson]
    let pick: (NotePerson) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        #if os(macOS)
        mac
        #else
        content.macSheet()
        #endif
    }

    #if os(macOS)
    private var mac: some View {
        MacSheetFrame(title: "Mention", width: 300) {
            MacPickerSearch(query: $query) { if let first = items.first { choose(first) } }
            if items.isEmpty {
                VStack(spacing: 4) {
                    Text(query.isEmpty ? "Nobody to mention" : "Nothing found")
                    if query.isEmpty { Text("Share the collection to mention people.").font(.caption) }
                }
                .foregroundStyle(.secondary).frame(maxWidth: .infinity)
            } else {
                MacPickerRows {
                    ForEach(items) { p in
                        MacPickerRow { choose(p) } label: {
                            PeerAvatar(name: p.displayName, color: NotePalette.color(for: p.userId), size: 26)
                            Text(verbatim: p.displayName).lineLimit(1)
                        }
                    }
                }
            }
        } actions: {
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        }
    }

    private func choose(_ p: NotePerson) {
        pick(p)
        dismiss()
    }
    #endif

    private var content: some View {
        NavigationStack {
            List(items) { p in
                Button {
                    pick(p)
                    dismiss()
                } label: {
                    HStack(spacing: 10) {
                        PeerAvatar(name: p.displayName, color: NotePalette.color(for: p.userId))
                        Text(verbatim: p.displayName).foregroundStyle(.primary)
                    }
                }
                .tint(.primary)
            }
            .overlay {
                if items.isEmpty {
                    if query.isEmpty { ContentUnavailableView("Nobody to mention", systemImage: "at", description: Text("Share the collection to mention people.")) }
                    else { ContentUnavailableView.search(text: query) }
                }
            }
            .searchable(text: $query, placement: .alwaysShown)
            .navigationTitle("Mention")
            .titleMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private var items: [NotePerson] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? people : people.filter { $0.displayName.localizedStandardContains(q) }
    }
}

/// An initial on a circle in the person's colour.
struct PeerAvatar: View {
    let name: String
    let color: String
    var size: CGFloat = 28

    var body: some View {
        Text(verbatim: String(name.first.map(String.init) ?? "?").uppercased())
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(hex: color), in: Circle())
            .accessibilityHidden(true)
    }
}

/// Who else has the note open right now: overlapping avatars.
struct NotePeersView: View {
    let peers: [NotePeer]

    var body: some View {
        HStack(spacing: -8) {
            ForEach(peers.prefix(4), id: \.name) { p in
                PeerAvatar(name: p.name, color: p.color, size: 26).overlay(Circle().stroke(Color.pageBackground, lineWidth: 2))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Also editing: \(peers.map(\.name).formatted(.list(type: .and)))"))
    }
}
