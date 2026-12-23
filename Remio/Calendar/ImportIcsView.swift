import RemioCore
import SwiftUI
import UniformTypeIdentifiers

/// A .ics file picked or dropped, waiting for the preview (D-093).
struct IcsFile: Identifiable {
    let id = UUID()
    let name: String
    let text: String
    var calendarId: String?

    /// The types a drop or the file picker accepts.
    static let types: [UTType] = [.calendarEvent, UTType(filenameExtension: "ics") ?? .calendarEvent]

    /// Reads a picked or dropped file as text (UTF-8, else Latin-1 as some exporters write it); nil when it is not text.
    static func read(_ url: URL) -> IcsFile? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count <= 20 * 1024 * 1024 else { return nil }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return nil }
        return IcsFile(name: url.lastPathComponent, text: text)
    }
}

/// The import preview (IpadKalNova import sheet, WebKalImport): new, changed and unchanged events and warnings,
/// into a local calendar the user writes to; after the import the Undo bar offers it back.
struct ImportIcsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let file: IcsFile
    @State private var calendarId = ""
    @State private var preview: ImportPreview?
    @State private var loading = false
    @State private var importing = false
    @State private var error: String?

    private var targets: [CalendarT] { model.cal.calendars.filter { model.cal.canEdit($0.id) && $0.kind == "local" } }

    var body: some View {
        content
            .onAppear {
                if calendarId.isEmpty { calendarId = file.calendarId.flatMap { id in targets.first { $0.id == id }?.id } ?? targets.first?.id ?? "" }
            }
            .task(id: calendarId) { await load() }
    }

    private var importTitle: LocalizedStringKey { importCount > 0 ? "Import (\(importCount))" : "Import" }
    private var blocked: Bool { importCount == 0 || importing || calendarId.isEmpty }

    @ViewBuilder private var content: some View {
        #if os(macOS)
        MacSheetPage(title: Text("Import Events")) {
            EKGroup {
                EKValueRow(label: "File") { Text(verbatim: file.name).lineLimit(1).foregroundStyle(EK.muted) }
                EKValueRow(label: "Into Calendar") {
                    let target = targets.first { $0.id == calendarId }
                    EKPopUp(value: target?.name ?? "", dot: target?.tint, label: "Into Calendar") {
                        Picker("Into Calendar", selection: $calendarId) {
                            ForEach(targets) { c in Text(c.name).tag(c.id) }
                        }
                        .pickerStyle(.inline).labelsHidden()
                    }
                }
            }
            if loading {
                HStack { ProgressView().controlSize(.small); Text("Reading the file…").foregroundStyle(EK.muted) }
            }
            if let error {
                MacFootnote(text: Text(verbatim: error), color: .red)
            }
            if let p = preview { macResult(p) }
        } footer: {
            Button("Cancel") { dismiss() }.buttonStyle(EKButtonStyle()).keyboardShortcut(.cancelAction)
            Button(importTitle) { go() }.buttonStyle(EKButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
                .disabled(blocked)
        }
        #else
        NavigationStack {
            Form {
                Section {
                    LabeledContent("File") { Text(verbatim: file.name).lineLimit(1) }
                    Picker("Into Calendar", selection: $calendarId) {
                        ForEach(targets) { c in
                            Label { Text(c.name) } icon: { CalDot(color: c.tint) }.tag(c.id)
                        }
                    }
                }
                if loading {
                    Section { HStack { ProgressView(); Text("Reading the file…").foregroundStyle(.secondary) } }
                }
                if let error {
                    Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                }
                if let p = preview { result(p) }
            }
            .groupedList()
            .navigationTitle(Text("Import Events"))
            .titleMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(importTitle) { go() }.disabled(blocked)
                }
            }
        }
        #endif
    }

    #if os(macOS)
    @ViewBuilder private func macResult(_ p: ImportPreview) -> some View {
        VStack(spacing: 5) {
            EKGroup {
                EKRow { Text("New: \(p.counts.new) · Changed: \(p.counts.changed) · Unchanged: \(p.counts.same)").fontWeight(.semibold) }
                ForEach(p.items.filter { $0.status != "same" }.prefix(100)) { i in EKRow { macItemRow(i) } }
            }
            MacFootnote(text: Text("Events with the same UID are updated. You can undo the import."))
        }
        if !p.warnings.isEmpty {
            EKGroup(heading: "Warnings (\(p.warnings.count))") {
                ForEach(Array(p.warnings.prefix(50).enumerated()), id: \.offset) { _, w in
                    EKRow { Text(verbatim: w.message).font(.system(size: 12)).foregroundStyle(EK.muted) }
                }
            }
        }
    }

    @ViewBuilder private func macItemRow(_ i: ImportPreview.Item) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(i.title.isEmpty ? String(localized: "New Event") : i.title).lineLimit(2)
            Text(when(i)).font(.system(size: 11)).foregroundStyle(EK.muted)
        }
        Spacer(minLength: 8)
        // the state in words, not only in colour (D-103)
        Text(i.status == "new" ? String(localized: "new") : String(localized: "change"))
            .font(.system(size: 11, weight: .bold))
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(i.status == "new" ? Color(hex: "#28a046").opacity(0.18) : Color(hex: "#e68c00").opacity(0.2), in: .capsule)
    }
    #endif

    private func itemRow(_ i: ImportPreview.Item) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(i.title.isEmpty ? String(localized: "New Event") : i.title).lineLimit(2)
                Text(when(i)).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            // the state in words, not only in colour (D-103)
            Text(i.status == "new" ? String(localized: "new") : String(localized: "change"))
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background((i.status == "new" ? Color.green : Color.orange).opacity(0.18), in: .capsule)
        }
    }

    private var importCount: Int { preview.map { $0.counts.new + $0.counts.changed } ?? 0 }

    @ViewBuilder private func result(_ p: ImportPreview) -> some View {
        Section {
            Text("New: \(p.counts.new) · Changed: \(p.counts.changed) · Unchanged: \(p.counts.same)").font(.subheadline.weight(.semibold))
            ForEach(p.items.filter { $0.status != "same" }.prefix(100)) { i in itemRow(i) }
        } footer: {
            Text("Events with the same UID are updated. You can undo the import.")
        }
        if !p.warnings.isEmpty {
            Section("Warnings (\(p.warnings.count))") {
                ForEach(Array(p.warnings.prefix(50).enumerated()), id: \.offset) { _, w in
                    Text(verbatim: w.message).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func when(_ i: ImportPreview.Item) -> String {
        let d = instantOf(i.start, i.startTz)
        let s = isAllDay(i.start) ? d.formatted(date: .abbreviated, time: .omitted) : d.formatted(date: .abbreviated, time: .shortened)
        return i.rrule == nil ? s : String(localized: "\(s), repeats")
    }

    private func load() async {
        guard !calendarId.isEmpty else { return }
        loading = true; error = nil; preview = nil
        defer { loading = false }
        do throws(APIError) {
            preview = try await model.importPreview(calendarId, ics: file.text)
        } catch { self.error = error.calendarMessage }
    }

    private func go() {
        importing = true
        Task {
            do throws(APIError) {
                try await model.importIcs(calendarId, ics: file.text)
                dismiss()
            } catch {
                self.error = error.calendarMessage
                importing = false
            }
        }
    }
}
