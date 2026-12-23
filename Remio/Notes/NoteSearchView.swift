import RemioCore
import SwiftUI

/// Search across both modules (IphoneHledani, IpadPoznamkyHledani): notes by their text on the server, everywhere or
/// in this collection, and below them the tasks on this device that match.
struct NoteSearchResults: View {
    let store: NotesStore
    let query: String
    /// The collection the list is showing, for "In This Collection"; nil for notes shared with me.
    let collectionId: String?
    @Binding var selection: String?
    /// How many notes and tasks are shown, for the Mac's heading.
    @Binding var found: (notes: Int, tasks: Int)
    @Environment(AppModel.self) private var model
    @State private var hits: [NoteSearchHit] = []
    @State private var loading = false
    @State private var failed = false
    @State private var onlyHere = false

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        let notes = onlyHere ? hits.filter { $0.collectionId == collectionId } : hits
        let tasks = Array(model.library.search(trimmed).prefix(20))
        List(selection: $selection) {
            Section {
                ForEach(notes) { h in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(platformMac ? Self.marked(displayTitle(h.title), trimmed) : AttributedString(displayTitle(h.title))).font(.headline).lineLimit(1)
                        let place = store.tree?.collection(h.collectionId)?.name
                        (Text(verbatim: place.map { $0 + "  " } ?? "").foregroundStyle(.primary) + Text(Self.highlight(h.snippet, trimmed)).foregroundStyle(.secondary))
                            .font(.subheadline).lineLimit(2)
                    }
                    .tag(h.id)
                }
                if failed { Label("Notes cannot be searched without a connection.", systemImage: "wifi.slash").foregroundStyle(.secondary) }
            } header: {
                VStack(alignment: .leading, spacing: 12) {
                    if collectionId != nil {
                        Picker("Where", selection: $onlyHere) {
                            Text("Everywhere").tag(false)
                            Text("In This Collection").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .textCase(nil)
                        #if os(macOS)
                        .labelsHidden()
                        #endif
                    }
                    #if os(macOS)
                    if !notes.isEmpty { Text("Notes") }
                    #else
                    if !notes.isEmpty { Text("\(notes.count) notes") }
                    #endif
                }
            }
            if !tasks.isEmpty {
                Section {
                    ForEach(tasks) { t in
                        Button {
                            model.taskToOpen = t.id
                            model.module = .tasks
                        } label: {
                            Label {
                                #if os(macOS)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Self.marked(t.title, trimmed)).strikethrough(t.isDone).foregroundStyle(t.isDone ? .secondary : .primary)
                                    if let list = model.library.lists.first(where: { $0.id == t.listId }) {
                                        (Text(verbatim: list.name + " · ") + Text("opens in Tasks")).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                #else
                                Text(verbatim: t.title).strikethrough(t.isDone).foregroundStyle(t.isDone ? .secondary : .primary)
                                #endif
                            } icon: {
                                Image(systemName: t.isDone ? "checkmark.circle.fill" : "circle").foregroundStyle(.secondary)
                            }
                        }
                        #if os(macOS)
                        .buttonStyle(.plain)
                        #endif
                    }
                } header: {
                    #if os(macOS)
                    Text("Tasks")
                    #else
                    Text("\(tasks.count) tasks")
                    #endif
                }
            }
        }
        .groupedList()
        .tint(.primary)
        .onChange(of: [notes.count, tasks.count], initial: true) { _, n in found = (n[0], n[1]) }
        .overlay {
            if !loading && !failed && notes.isEmpty && tasks.isEmpty && trimmed.count >= 2 {
                ContentUnavailableView.search(text: trimmed)
            } else if loading && hits.isEmpty {
                ProgressView()
            }
        }
        .task(id: trimmed) {
            guard trimmed.count >= 2 else { hits = []; return }
            loading = true // also while typing pauses: no "no results" before the server answered
            defer { loading = false }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            do throws(APIError) {
                hits = try await store.service.searchNotes(trimmed)
                failed = false
            } catch {
                if case .network = error { failed = true }
            }
        }
    }

    /// A title with the words marked, in its own font.
    static func marked(_ text: String, _ query: String) -> AttributedString {
        var a = AttributedString(text)
        for word in query.split(whereSeparator: \.isWhitespace) {
            var from = a.startIndex
            while let r = a[from...].range(of: String(word), options: [.caseInsensitive, .diacriticInsensitive]) {
                a[r].backgroundColor = Color.yellow.opacity(0.35)
                from = r.upperBound
            }
        }
        return a
    }

    /// The words of the query marked in the snippet, ignoring case and accents.
    static func highlight(_ text: String, _ query: String) -> AttributedString {
        var a = AttributedString(text)
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        guard folded.count == text.count else { return a }
        for w in words {
            let fw = w.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            var from = folded.startIndex
            while let r = folded.range(of: fw, range: from..<folded.endIndex) {
                let lo = folded.distance(from: folded.startIndex, to: r.lowerBound), len = folded.distance(from: r.lowerBound, to: r.upperBound)
                let s = a.index(a.startIndex, offsetByCharacters: lo), e = a.index(s, offsetByCharacters: len)
                a[s..<e].foregroundColor = .primary
                a[s..<e].font = .subheadline.bold()
                #if os(macOS)
                a[s..<e].backgroundColor = Color.yellow.opacity(0.35)
                #endif
                from = r.upperBound
            }
        }
        return a
    }
}
