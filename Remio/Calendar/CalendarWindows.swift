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
                    #if os(macOS)
                    HStack(spacing: 8) {
                        Image(systemName: i.symbol).frame(width: 15).accessibilityHidden(true)
                        Text(i.title)
                    }
                    .fontWeight(on ? .semibold : .regular)
                    .frame(maxWidth: .infinity, minHeight: EK.row, alignment: .leading)
                    .padding(.horizontal, 9)
                    .foregroundStyle(on ? Color.white : EK.ink)
                    .background(on ? Color(hex: "#0066cc") : .clear, in: .rect(cornerRadius: 8))
                    .contentShape(.rect)
                    #else
                    Label(i.title, systemImage: i.symbol)
                        .frame(maxWidth: .infinity, minHeight: touchTarget, alignment: .leading)
                        .padding(.horizontal, 8)
                        .foregroundStyle(on ? Color.white : .primary)
                        .background(on ? Color.accentColor : .clear, in: .rect(cornerRadius: 7))
                        .contentShape(.rect)
                    #endif
                }
                .buttonStyle(.plain)
                .focusEffectDisabled() // the fill already says which one is chosen
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, platformMac ? 14 : 10)
        .frame(width: 180)
        .background(sideFill)
    }

    private var sideFill: Color {
        #if os(macOS)
        .adaptive(light: "#ececef", dark: "#1f1f22")
        #else
        .primary.opacity(0.04)
        #endif
    }
}

#if os(macOS)
/// A page of a calendar window as on the boards: the heading, cards that scroll, buttons at the bottom right.
struct MacSheetPage<Content: View, Footer: View>: View {
    let title: Text
    /// Off for a page that only centres something in the height it has.
    var scrolls = true
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            title.font(.system(size: 16, weight: .bold)).accessibilityAddTraits(.isHeader).padding(.bottom, 12)
            Group {
                if scrolls {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) { content }
                            .padding(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    content
                }
            }
            .frame(maxHeight: .infinity)
            HStack(spacing: 8) {
                Spacer()
                footer
            }
            .padding(.top, 10)
        }
        .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 14)
        .font(.system(size: NSFont.systemFontSize))
        .foregroundStyle(EK.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(EK.ground)
    }
}

/// The small muted text under a card.
struct MacFootnote: View {
    let text: Text
    var color = EK.muted

    var body: some View {
        text.font(.system(size: 11)).foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, EK.pad)
    }
}

/// The default alert of a calendar: none or one of the offsets.
struct MacAlarmPopUp: View {
    let value: Int?
    let allDay: Bool
    let label: LocalizedStringKey
    var set: (Int?) -> Void

    var body: some View {
        EKPopUp(value: value.map { CalFormat.alarm($0, allDay: allDay) } ?? String(localized: "None"), label: label) {
            Picker(label, selection: Binding(get: { value }, set: { set($0) })) {
                Text("None").tag(Int?.none)
                ForEach(allDay ? allDayAlarms : timedAlarms, id: \.self) { Text(CalFormat.alarm($0, allDay: allDay)).tag(Int?.some($0)) }
            }
            .pickerStyle(.inline).labelsHidden()
        }
    }
}
#endif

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
            case .subscription: platformMac ? "globe" : CalKind.subscription.symbol
            case .holidays: platformMac ? "gift" : CalKind.holidays.symbol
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
        #if os(macOS)
        .frame(width: 660, height: macHeight) // fixed, so that the sheet follows the page chosen
        #endif
        .fileImporter(isPresented: $picking, allowedContentTypes: IcsFile.types) { result in
            if case .success(let url) = result { file = IcsFile.read(url) }
        }
    }

    #if os(macOS)
    /// As tall as the boards draw each page (A2MacPridatCaldavPrihlaseni, A2MacImport).
    private var macHeight: CGFloat {
        switch kind {
        case .caldav: 500
        case .file where file != nil: 600
        default: 470
        }
    }
    #endif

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
                #if os(macOS)
                page(kind).id(kind)
                #else
                NavigationStack { page(kind) }.id(kind)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                #endif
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
            #if os(macOS)
            MacSheetPage(title: Text("From a File"), scrolls: false) {
                VStack(spacing: 10) {
                    Image(systemName: "doc").font(.system(size: 36)).foregroundStyle(EK.muted).accessibilityHidden(true)
                    Text("Import .ics").font(.system(size: 17, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Text("Choose a file, then the calendar its events go to.")
                        .foregroundStyle(EK.muted).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 300)
                    Button("Choose File…") { picking = true }
                        .buttonStyle(EKButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } footer: {
                Button("Cancel") { dismiss() }.buttonStyle(EKButtonStyle()).keyboardShortcut(.cancelAction)
            }
            #else
            ContentUnavailableView {
                Label("Import .ics", systemImage: "doc")
            } description: {
                Text("Choose a file, then the calendar its events go to.")
            } actions: {
                Button("Choose File…") { picking = true }.buttonStyle(.borderedProminent)
            }
            .navigationTitle(Text("From a File"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            #endif
        }
    }
}

/// The colours a calendar can have, as dots with a tick on the chosen one.
struct CalColorPicker: View {
    @Binding var color: String

    var body: some View {
        #if os(macOS)
        HStack(spacing: 8) {
            ForEach(calColors, id: \.self) { c in
                let on = isOn(c)
                Button { color = c } label: {
                    Circle().fill(Color(hex: c)).frame(width: 20, height: 20)
                        .overlay { if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white) } }
                        .overlay {
                            if on {
                                Circle().stroke(EK.cell, lineWidth: 2).padding(-1)
                                Circle().stroke(Color(hex: c), lineWidth: 2).padding(-3)
                            }
                        }
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: c))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        #else
        LazyVGrid(columns: [GridItem(.adaptive(minimum: platformMac ? 28 : 44), spacing: 6)], spacing: 6) {
            ForEach(calColors, id: \.self) { c in
                let on = isOn(c)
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
        #endif
    }

    /// A calendar the server made carries a name ("blue"), not a hex: the first dot stands for it.
    private func isOn(_ c: String) -> Bool { c == color || (c == calColors.first && !color.isEmpty && !color.hasPrefix("#")) }
}

private struct NewCalendarForm: View {
    @Environment(AppModel.self) private var model
    var close: () -> Void
    @State private var name = ""
    @State private var color = ""
    #if os(macOS)
    @State private var timed = CalAlarms.defaults.timed.first
    @State private var allDay = CalAlarms.defaults.allDay.first
    #endif

    private var empty: Bool { name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        content.onAppear { if color.isEmpty { color = model.nextCalendarColor } }
    }

    @ViewBuilder private var content: some View {
        #if os(macOS)
        MacSheetPage(title: Text("New Calendar")) {
            EKGroup {
                EKFieldRow(label: "Title", text: $name, prompt: "e.g. Sport")
                EKValueRow(label: "Color") { CalColorPicker(color: $color) }
            }
            EKGroup(heading: "Defaults for New Events") {
                EKValueRow(label: "Reminder") { MacAlarmPopUp(value: timed, allDay: false, label: "Reminder") { timed = $0 } }
                EKValueRow(label: "All-Day Events") { MacAlarmPopUp(value: allDay, allDay: true, label: "All-Day Events") { allDay = $0 } }
            }
        } footer: {
            Button("Cancel", action: close).buttonStyle(EKButtonStyle()).keyboardShortcut(.cancelAction)
            Button("Create") {
                model.createCalendar(name: name, color: color, alarms: CalAlarms(timed: timed.map { [$0] } ?? [], allDay: allDay.map { [$0] } ?? []))
                close()
            }
            .buttonStyle(EKButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
            .disabled(empty)
        }
        #else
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
                    .disabled(empty)
            }
        }
        #endif
    }
}
