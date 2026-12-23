#if os(macOS)
import RemioCore
import SwiftUI

/// The Mac's history (MacPoznamkyHistorie): the versions on the left with Save Version Now under them, the chosen one
/// read-only on the right with Close and Restore above it.
struct MacNoteHistoryView: View {
    let social: NoteSocial
    let title: String
    let close: () -> Void
    @State private var selected: NoteVersion.ID?
    @State private var doc: JSONValue?
    @State private var confirm = false

    private var version: NoteVersion? { social.versions?.first { $0.id == selected } }

    var body: some View {
        HStack(spacing: 0) {
            list.frame(width: 240).background(EK.ground)
            Divider()
            VStack(spacing: 0) {
                header
                Divider()
                preview
            }
            .background(EK.cell)
        }
        .frame(minWidth: 720, idealWidth: 820, minHeight: 460, idealHeight: 580)
        .task {
            await social.loadVersions()
            if selected == nil { selected = social.versions?.first?.id }
        }
        .task(id: selected) {
            doc = nil
            if let version { doc = await social.document(of: version) }
        }
        .confirmationDialog("Restore this version?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Restore") {
                if let version { Task { if await social.restore(version) { close() } } }
            }
        } message: {
            Text("The note will read as it did then, for everyone. Its current text is kept in the history.")
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("History").font(.headline)
                (Text(verbatim: title + " · ") + Text("\(social.versions?.count ?? 0) versions"))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 6)
            List(selection: $selected) {
                if let versions = social.versions {
                    if versions.isEmpty { Text("No saved versions yet").foregroundStyle(.secondary) }
                    ForEach(versions) { row($0).tag($0.id) }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .overlay { if social.versions == nil { ProgressView() } }
            if social.canEdit {
                Button { Task { await social.saveVersion() } } label: {
                    Label("Save Version Now", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
                }
                .padding(10)
            }
        }
    }

    private func row(_ v: NoteVersion) -> some View {
        HStack(spacing: 8) {
            let by = v.createdBy ?? ""
            PeerAvatar(name: by.isEmpty ? "?" : by, color: NotePalette.color(for: by), size: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: Self.when(v)).font(.body.weight(.medium))
                (Text(verbatim: by.isEmpty ? "" : by + " · ") + Text(VersionRow.reason(v.reason)))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var header: some View {
        HStack(spacing: 8) {
            if let version {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: [Self.when(version), version.createdBy].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.headline).lineLimit(1)
                    (Text(VersionRow.reason(version.reason)) + Text(verbatim: " · ") + Text("read only"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Button("Close", action: close).keyboardShortcut(.cancelAction)
            if version != nil && social.canEdit {
                Button("Restore This Version…") { confirm = true }.buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 16).frame(minHeight: 56)
    }

    @ViewBuilder private var preview: some View {
        if version == nil {
            ContentUnavailableView("Choose a version", systemImage: "clock.arrow.circlepath")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let doc {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    NoteDocumentPreview(doc: doc)
                    Text("Restoring first saves the current text as a version, nothing is lost.")
                        .font(.caption).foregroundStyle(.secondary).padding(.top, 12)
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// "dnes 9:41", "včera 18:03", otherwise the date.
    private static func when(_ v: NoteVersion) -> String {
        NoteDates.parse(v.createdAt).map { formatter.string(from: $0).localizedLowercase } ?? v.createdAt
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        return f
    }()
}

/// A saved version's ProseMirror JSON as read-only text with its headings, lists, checklists, quotes, code and tables.
struct NoteDocumentPreview: View {
    let doc: JSONValue

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(Self.children(doc).enumerated()), id: \.offset) { _, node in block(node) }
        }
    }

    private static func object(_ v: JSONValue) -> [String: JSONValue] {
        if case .object(let o) = v { o } else { [:] }
    }

    private static func children(_ v: JSONValue) -> [JSONValue] {
        if case .array(let a)? = object(v)["content"] { a } else { [] }
    }

    private static func attr(_ v: JSONValue, _ key: String) -> JSONValue? { object(object(v)["attrs"] ?? .null)[key] }

    private func block(_ node: JSONValue) -> AnyView {
        let type = Self.object(node)["type"]?.string ?? ""
        let inner = Self.children(node)
        switch type {
        case "paragraph":
            return AnyView(Text(Self.inline(node)))
        case "heading":
            let level: Int = if case .number(let n)? = Self.attr(node, "level") { Int(n) } else { 1 }
            return AnyView(Text(Self.inline(node)).font(level == 1 ? .title.bold() : level == 2 ? .title2.bold() : .title3.bold()).padding(.top, 4))
        case "codeBlock":
            return AnyView(Text(Self.inline(node)).font(.body.monospaced()).padding(8)
                .frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 6)))
        case "bulletList", "orderedList", "taskList":
            return AnyView(VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(inner.enumerated()), id: \.offset) { i, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if type == "orderedList" {
                            Text(verbatim: "\(i + 1).").foregroundStyle(.secondary)
                        } else if type == "taskList" {
                            let done = Self.attr(item, "checked") == .bool(true)
                            Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(done ? Color.accentColor : .secondary)
                        } else {
                            Text(verbatim: "•").foregroundStyle(.secondary)
                        }
                        group(Self.children(item))
                    }
                }
            })
        case "blockquote", "callout":
            return AnyView(group(inner).padding(.leading, 12)
                .overlay(alignment: .leading) { Rectangle().fill(.tertiary).frame(width: 3) })
        case "table":
            return AnyView(Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                ForEach(Array(inner.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(Array(Self.children(row).enumerated()), id: \.offset) { _, cell in group(Self.children(cell)) }
                    }
                    Divider()
                }
            })
        case "horizontalRule":
            return AnyView(Divider())
        default:
            // images, files and anything newer: their words, as the plain text of a version has them
            return inner.isEmpty ? AnyView(Text(verbatim: NoteVersionText.text(node)).foregroundStyle(.secondary)) : AnyView(group(inner))
        }
    }

    private func group(_ nodes: [JSONValue]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(nodes.enumerated()), id: \.offset) { _, n in block(n) }
        }
    }

    /// The text of a block with its marks; mentions and links to notes as their words.
    private static func inline(_ node: JSONValue) -> AttributedString {
        var out = AttributedString()
        for child in children(node) {
            let o = object(child)
            guard o["type"]?.string == "text" else { out += AttributedString(NoteVersionText.text(child)); continue }
            var run = AttributedString(o["text"]?.string ?? "")
            var intent = InlinePresentationIntent()
            if case .array(let marks)? = o["marks"] {
                for mark in marks {
                    switch object(mark)["type"]?.string {
                    case "bold": intent.insert(.stronglyEmphasized)
                    case "italic": intent.insert(.emphasized)
                    case "code": intent.insert(.code)
                    case "strike": intent.insert(.strikethrough)
                    case "underline": run.underlineStyle = .single
                    case "link": run.foregroundColor = .accentColor; run.underlineStyle = .single
                    default: break
                    }
                }
            }
            run.inlinePresentationIntent = intent
            out += run
        }
        return out
    }
}
#endif
