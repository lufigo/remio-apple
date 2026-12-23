import RemioCore
import SwiftUI
import UniformTypeIdentifiers

/// The parts of a calendar window in a column at its left, the chosen one beside it (A2MacPridatNovy, A2MacNastaveni).
struct SideNav<Item: Hashable, Head: View>: View {
    let items: [(item: Item, title: LocalizedStringKey, symbol: String)]
    @Binding var selected: Item
    @ViewBuilder var head: Head

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            head
            ForEach(items, id: \.item) { i in
                let on = i.item == selected
                Button { selected = i.item } label: {
                    Label(i.title, systemImage: i.symbol)
                        .frame(maxWidth: .infinity, minHeight: platformMac ? 28 : touchTarget, alignment: .leading)
                        .padding(.horizontal, 8)
                        .foregroundStyle(on ? Color.white : .primary)
                        .background(on ? Color.accentColor : .clear, in: .rect(cornerRadius: 7))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled() // the fill already says which one is chosen
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: 180)
        .background(Color.primary.opacity(0.04))
    }
}

/// One window for every way to add a calendar: a new one, an address, holidays, a CalDAV account, a file.
struct AddCalendarView: View {
    @Environment(\.dismiss) private var dismiss
    /// The calendar added from outside, for its settings.
    var added: (String) -> Void

    enum Kind: String, CaseIterable, Identifiable {
        case new, subscription, holidays, caldav, file
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .new: "New Calendar"
            case .subscription: "From an Address"
            case .holidays: "Holidays"
            case .caldav: "CalDAV Account"
            case .file: "From a File"
            }
        }
        var note: LocalizedStringKey {
            switch self {
            case .new: "An empty calendar in remio"
            case .subscription: "Subscribe to .ics, read-only"
            case .holidays: "By country"
            case .caldav: "iCloud, Nextcloud, Fastmail"
            case .file: "Import .ics"
            }
        }
        var symbol: String {
            switch self {
            case .new: "plus"
            case .subscription: CalKind.subscription.symbol
            case .holidays: CalKind.holidays.symbol
            case .caldav: CalKind.caldav.symbol
            case .file: "doc"
            }
        }
    }

    @State private var kind = Kind.new
    @State private var picking = false
    @State private var file: IcsFile?

    var body: some View {
        content
        .macSheet(width: 660, height: 520)
        .fileImporter(isPresented: $picking, allowedContentTypes: IcsFile.types) { result in
            if case .success(let url) = result { file = IcsFile.read(url) }
        }
    }

    @ViewBuilder private var content: some View {
        #if os(macOS)
        columns // the sheet's width is fixed here, and measuring it kept the page from changing (AttributeGraph cycle)
        #else
        // by the sheet's own width: a sheet on the iPad says it is compact, yet the two columns fit it
        GeometryReader { g in
            if g.size.width >= 500 { columns } else { list }
        }
        #endif
    }

    private var columns: some View {
        HStack(spacing: 0) {
            SideNav(items: Kind.allCases.map { ($0, $0.title, $0.symbol) }, selected: $kind) { EmptyView() }
            Divider()
            if kind == .file, let file {
                ImportIcsView(file: file)
            } else {
                NavigationStack { page(kind) }.id(kind)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var list: some View {
        NavigationStack {
            List(Kind.allCases) { k in
                if k == .file {
                    Button { picking = true } label: { row(k) }.buttonStyle(.plain)
                } else {
                    NavigationLink { page(k) } label: { row(k) }
                }
            }
            .groupedList()
            .navigationTitle(Text("Add Calendar"))
            .titleMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .sheet(item: $file) { ImportIcsView(file: $0) }
    }

    private func row(_ k: Kind) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(k.title).foregroundStyle(.primary)
                Text(k.note).font(.footnote).foregroundStyle(.secondary)
            }
        } icon: { Image(systemName: k.symbol) }
        .frame(minHeight: touchTarget)
    }

    @ViewBuilder private func page(_ k: Kind) -> some View {
        switch k {
        case .new: NewCalendarForm { dismiss() }
        case .subscription: CalAddView(kind: .subscription, close: { dismiss() }, added: added)
        case .holidays: CalAddView(kind: .holidays, close: { dismiss() }, added: added)
        case .caldav: CalAddView(kind: .caldav, close: { dismiss() }, added: added)
        case .file:
            ContentUnavailableView {
                Label("Import .ics", systemImage: "doc")
            } description: {
                Text("Choose a file, then the calendar its events go to.")
            } actions: {
                Button("Choose File…") { picking = true }.buttonStyle(.borderedProminent)
            }
            .navigationTitle(Text("From a File"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

/// The colours a calendar can have, as dots with a tick on the chosen one.
struct CalColorPicker: View {
    @Binding var color: String

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: platformMac ? 28 : 44), spacing: 6)], spacing: 6) {
            ForEach(calColors, id: \.self) { c in
                // a calendar the server made carries a name ("blue"), not a hex: the first dot stands for it
                let on = c == color || (c == calColors.first && !color.isEmpty && !color.hasPrefix("#"))
                Button { color = c } label: {
                    Circle().fill(Color(hex: c)).frame(width: platformMac ? 22 : 28, height: platformMac ? 22 : 28)
                        .overlay { if on { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white) } }
                        .frame(minWidth: touchTarget, minHeight: touchTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: c))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

private struct NewCalendarForm: View {
    @Environment(AppModel.self) private var model
    var close: () -> Void
    @State private var name = ""
    @State private var color = ""

    var body: some View {
        Form {
            TextField("Name", text: $name, prompt: Text("e.g. Sport"))
            Section("Color") { CalColorPicker(color: $color) }
        }
        .formStyle(.grouped)
        .navigationTitle(Text("New Calendar"))
        .titleMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: close) }
            ToolbarItem(placement: .confirmationAction) {
                Button("Create") { model.createCalendar(name: name, color: color); close() }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear { if color.isEmpty { color = model.nextCalendarColor } }
    }
}
