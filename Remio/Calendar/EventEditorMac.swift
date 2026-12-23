#if os(macOS)
import AppKit
import RemioCore
import SwiftUI

// The Mac's editor as approved in the design: a new event in a window of two columns (A2MacOknoNova), a change of one
// in the side panel (A2MacUprava). Both are made of the same grouped cards, rows, chips and pop-ups.

/// The design's measures and colours, light and dark.
enum EK {
    static let row: CGFloat = 30
    static let pad: CGFloat = 10
    static let ground = Color.adaptive(light: "#f2f2f7", dark: "#161618")
    static let cell = Color.adaptive(light: "#ffffff", dark: "#242427")
    static let ink = Color.adaptive(light: "#1d1d1f", dark: "#f5f5f7")
    static let muted = Color.adaptive(light: "#5f5f64", dark: "#a1a1a8")
    static let accent = Color.adaptive(light: "#0066cc", dark: "#4aa8ff")
    static let line = Color.primary.opacity(0.12)
    static let fill = Color.primary.opacity(0.07)
}

// MARK: - parts

/// A card of rows with a hairline between them, under a heading if it has one.
struct EKGroup<Content: View>: View {
    var heading: LocalizedStringKey?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let heading { Text(heading).font(.system(size: 11, weight: .semibold)).foregroundStyle(EK.muted).padding(.horizontal, EK.pad) }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { r in
                        if r.id != rows.first?.id { Rectangle().fill(EK.line).frame(height: 0.5) }
                        r
                    }
                }
            }
            .background(EK.cell, in: .rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(EK.line, lineWidth: 0.5) }
        }
    }
}

struct EKRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 6) { content }
            .padding(.horizontal, EK.pad).padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: EK.row, alignment: .leading)
    }
}

/// A label and its value at the end.
struct EKValueRow<Value: View>: View {
    let label: LocalizedStringKey
    @ViewBuilder var value: Value

    var body: some View {
        EKRow {
            Text(label)
            Spacer(minLength: 8)
            value
        }
    }
}

/// A muted label in a column of its own and a plain field.
struct EKFieldRow: View {
    let label: LocalizedStringKey
    @Binding var text: String
    let prompt: LocalizedStringKey

    var body: some View {
        EKRow {
            Text(label).foregroundStyle(EK.muted).frame(width: 80, alignment: .leading).accessibilityHidden(true)
            TextField(text: $text, prompt: Text(prompt).foregroundStyle(EK.muted)) { Text(label) }
                .textFieldStyle(.plain).labelsHidden().autocorrectionDisabled()
        }
    }
}

/// A blue row that adds something.
struct EKActionLabel: View {
    let icon: String
    let title: LocalizedStringKey

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon).frame(width: 15).accessibilityHidden(true)
            Text(title)
            Spacer(minLength: 0)
        }
        .foregroundStyle(EK.accent)
        .contentShape(.rect)
    }
}

/// The pop-up button: the value, a dot for a calendar and the two chevrons.
struct EKPopUp<Items: View>: View {
    let value: String
    var dot: Color?
    var height: CGFloat = 22
    let label: LocalizedStringKey
    @ViewBuilder var items: Items

    var body: some View {
        Menu { items } label: {
            HStack(spacing: 6) {
                if let dot { Circle().fill(dot).frame(width: 9, height: 9) }
                Text(verbatim: value).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(EK.ink)
            .padding(.leading, 8).padding(.trailing, 6)
            .frame(height: height)
            .background(EK.cell, in: .rect(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(EK.line, lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
            .contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(Text(label)).accessibilityValue(Text(verbatim: value))
    }
}

/// A date or a time in a grey chip, typed or stepped in place; a click on a date also shows the month.
struct EKChip: View {
    @Binding var date: Date
    let time: Bool
    var min: Date?
    let label: LocalizedStringKey

    var body: some View {
        Field(date: $date, time: time, min: min)
            .fixedSize()
            .padding(.horizontal, 6)
            .frame(height: 22)
            .background(EK.fill, in: .rect(cornerRadius: 6))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(label))
    }

    private struct Field: NSViewRepresentable {
        @Binding var date: Date
        let time: Bool
        let min: Date?

        func makeCoordinator() -> Coordinator { Coordinator(date: $date) }

        func makeNSView(context: Context) -> NSDatePicker {
            let p = NSDatePicker()
            p.datePickerStyle = .textField
            p.datePickerElements = time ? .hourMinute : .yearMonthDay
            p.presentsCalendarOverlay = !time
            p.isBordered = false
            p.isBezeled = false
            p.drawsBackground = false
            p.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            p.locale = .autoupdatingCurrent
            p.target = context.coordinator
            p.action = #selector(Coordinator.changed(_:))
            return p
        }

        func updateNSView(_ p: NSDatePicker, context: Context) {
            context.coordinator.date = $date
            p.minDate = min
            if p.dateValue != date { p.dateValue = date }
        }

        final class Coordinator: NSObject {
            var date: Binding<Date>
            init(date: Binding<Date>) { self.date = date }
            @MainActor @objc func changed(_ sender: NSDatePicker) { date.wrappedValue = sender.dateValue }
        }
    }
}

/// The title beside a bar of the calendar's colour.
struct EKTitle: View {
    @Binding var title: String
    let color: Color
    /// The window underlines the field, the panel does not.
    var underlined = false
    var focused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 4).accessibilityHidden(true)
            TextField(text: $title, prompt: Text("New Event").foregroundStyle(EK.muted)) { Text("Title") }
                .textFieldStyle(.plain).labelsHidden()
                .font(.system(size: 17, weight: .bold))
                .focused(focused)
                .frame(height: 34)
                .overlay(alignment: .bottom) {
                    if underlined { Rectangle().fill(focused.wrappedValue ? EK.accent : EK.line).frame(height: focused.wrappedValue ? 2 : 1) }
                }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The white and the blue button of the design.
struct EKButtonStyle: ButtonStyle {
    var primary = false
    var height: CGFloat = 24

    func makeBody(configuration: Configuration) -> some View { Face(style: self, configuration: configuration) }

    private struct Face: View {
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        let style: EKButtonStyle
        let configuration: Configuration

        var body: some View {
            configuration.label
                .fontWeight(style.primary ? .semibold : .regular)
                .foregroundStyle(style.primary ? Color.white : EK.ink)
                .padding(.horizontal, 11)
                .frame(height: style.height)
                .background(style.primary ? Color(hex: "#0066cc") : EK.cell, in: .rect(cornerRadius: 7))
                .overlay { if !style.primary { RoundedRectangle(cornerRadius: 7).strokeBorder(EK.line, lineWidth: 0.5) } }
                .shadow(color: .black.opacity(style.primary ? 0 : 0.1), radius: 1, y: 1)
                .opacity(enabled ? 1 : 0.45)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
                .contentShape(.rect)
        }
    }
}

/// The multi-line notes, a card of their own or the last row of one.
struct EKNotes: View {
    @Binding var text: String
    let height: CGFloat

    var body: some View {
        TextEditor(text: $text)
            .scrollContentBackground(.hidden)
            .font(.system(size: NSFont.systemFontSize))
            .frame(height: height)
            .overlay(alignment: .topLeading) {
                if text.isEmpty { Text("Notes").foregroundStyle(EK.muted).padding(.leading, 5).allowsHitTesting(false).accessibilityHidden(true) }
            }
            .padding(.horizontal, 5).padding(.vertical, 6)
            .accessibilityLabel(Text("Notes"))
    }
}

// MARK: - the editor

extension EventEditView {
    private var tint: Color { model.cal.calMap[form.calendarId]?.tint ?? occ?.tint ?? EK.accent }

    // MARK: the window of a new event (A2MacOknoNova)

    var macWindow: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                EKTitle(title: $form.title, color: tint, underlined: true, focused: $titleFocused)
                calendarPopUp(height: 28)
            }
            .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 12)

            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 12) {
                    EKGroup {
                        timeRows
                        repeatRow(endInMenu: false)
                        if form.preset != .none { endRow }
                        travelRow
                    }
                    timeZoneNote
                    EKGroup {
                        EKFieldRow(label: "Location", text: $form.location, prompt: "Add Location")
                        EKFieldRow(label: "Video Call", text: $form.video, prompt: "Paste Link")
                        EKFieldRow(label: "URL", text: $form.url, prompt: "Add Address")
                    }
                }
                VStack(spacing: 12) {
                    EKGroup(heading: "Alerts") {
                        ForEach(form.alarms.sorted(by: >), id: \.self) { a in
                            EKRow {
                                alarmPopUp(a, label: "Alerts")
                                Spacer(minLength: 8)
                                removeButton(Text("Remove Alert")) { removeAlarm(a) }
                            }
                        }
                        if form.alarms.count < 5 { addAlarmRow("Add Alert") }
                    }
                    if canInvite {
                        EKGroup(heading: "Attendees") {
                            inviteeRows
                            inviteSearch(focus: false)
                        }
                    }
                    EKGroup { EKNotes(text: $form.notes, height: 96) }
                }
            }
            .padding(.horizontal, 18)

            Rectangle().fill(EK.line).frame(height: 0.5).padding(.top, 14)
            HStack(spacing: 10) {
                Spacer()
                Button { cancel() } label: { shortcutLabel("Cancel", "esc") }
                    .buttonStyle(EKButtonStyle(height: 28)).keyboardShortcut(.cancelAction)
                Button { save() } label: { shortcutLabel("Add", "⌘↩") }
                    .buttonStyle(EKButtonStyle(primary: true, height: 28)).keyboardShortcut(.return, modifiers: .command)
                    .disabled(!canSave)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
        }
        .font(.system(size: NSFont.systemFontSize))
        .foregroundStyle(EK.ink)
        .frame(width: 720)
        .fixedSize(horizontal: false, vertical: true)
        .background(EK.ground)
        .defaultFocus($titleFocused, true)
    }

    // MARK: the panel of a change (A2MacUprava)

    var macPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("Editing Event").font(.system(size: 15, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Cancel") { cancel() }.buttonStyle(EKButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Done") { save() }.buttonStyle(EKButtonStyle(primary: true)).keyboardShortcut(.return, modifiers: .command)
                    .disabled(!canSave)
            }
            .frame(height: 52)
            .padding(.horizontal, 12)

            ScrollView {
                VStack(spacing: 12) {
                    EKTitle(title: $form.title, color: tint, focused: $titleFocused)
                    EKGroup {
                        EKFieldRow(label: "Location", text: $form.location, prompt: "Add Location")
                        EKFieldRow(label: "Video Call", text: $form.video, prompt: "Paste Link")
                        // not in the design: only an event that has an address already, so that it is not hidden
                        if !original.url.isEmpty { EKFieldRow(label: "URL", text: $form.url, prompt: "Add Address") }
                    }
                    EKGroup {
                        timeRows
                        repeatRow(endInMenu: true)
                        if form.preset != .none, form.ruleEnd != .never { endRow }
                    }
                    timeZoneNote
                    EKGroup {
                        // an invited guest edits the organizer's event in place: it cannot move to a calendar of theirs
                        if occ.map(model.cal.isMember) ?? true { EKValueRow(label: "Calendar") { calendarPopUp() } }
                        if form.alarms.isEmpty {
                            EKValueRow(label: "Reminder") {
                                EKPopUp(value: String(localized: "None"), label: "Reminder") { alarmChoices(replacing: nil) }
                            }
                        }
                        ForEach(form.alarms.sorted(by: >), id: \.self) { a in
                            EKValueRow(label: "Reminder") { alarmPopUp(a, label: "Reminder") }
                        }
                        if !form.alarms.isEmpty, form.alarms.count < 5 { addAlarmRow("Add Another Reminder") }
                        travelRow
                    }
                    EKGroup {
                        if canInvite {
                            inviteeRows
                            if inviting {
                                inviteSearch(focus: true)
                            } else {
                                Button { inviting = true } label: {
                                    EKRow { EKActionLabel(icon: "person.2", title: "Invite People from remio or by Email") }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        EKNotes(text: $form.notes, height: 52)
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 14)
            }
        }
        .font(.system(size: NSFont.systemFontSize))
        .foregroundStyle(EK.ink)
        .background(EK.ground)
    }

    // MARK: rows

    @ViewBuilder private var timeRows: some View {
        EKValueRow(label: "All-day") {
            Toggle("All-day", isOn: allDayBinding).toggleStyle(.switch).controlSize(.mini).labelsHidden().tint(EK.accent)
        }
        EKValueRow(label: "Starts") {
            EKChip(date: startBinding, time: false, label: "Starts")
            if !form.allDay { EKChip(date: startBinding, time: true, label: "Starts") }
        }
        EKValueRow(label: "Ends") {
            EKChip(date: $form.end, time: false, min: Calendar.current.startOfDay(for: form.start), label: "Ends")
            if !form.allDay { EKChip(date: $form.end, time: true, min: form.start, label: "Ends") }
        }
    }

    @ViewBuilder private var timeZoneNote: some View {
        if let tz = occ?.startTz, tz != TimeZone.current.identifier, !form.allDay {
            Text("Times are shown in your time zone; the event keeps \(tz).")
                .font(.system(size: 11)).foregroundStyle(EK.muted)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, EK.pad).padding(.top, -7)
        }
    }

    private var presetName: String {
        if form.preset == .custom, let o = occ, let label = CalFormat.repeatLabel(o.master) { return label }
        return String(localized: CalFormat.preset(form.preset))
    }

    private var endName: String {
        switch form.ruleEnd {
        case .never: String(localized: "Never")
        case .until: String(localized: "On Date")
        case .count: String(localized: "After")
        }
    }

    private var endItems: some View {
        Picker("End Repeat", selection: endKind) {
            Text("Never").tag(0)
            Text("On Date").tag(1)
            Text("After").tag(2)
        }
    }

    /// The panel has no row for the end of a repeat until there is one, so it is chosen in this menu.
    private func repeatRow(endInMenu: Bool) -> some View {
        EKValueRow(label: "Repeat") {
            EKPopUp(value: presetName, label: "Repeat") {
                Picker("Repeat", selection: $form.preset) {
                    ForEach(EventRepeat.allCases.filter { $0 != .custom || original.preset == .custom }, id: \.self) { p in
                        if p == .custom, let o = occ, let label = CalFormat.repeatLabel(o.master) { Text(label).tag(p) } else { Text(CalFormat.preset(p)).tag(p) }
                    }
                }
                .pickerStyle(.inline).labelsHidden()
                if endInMenu, form.preset != .none { endItems.pickerStyle(.menu) }
            }
        }
    }

    private var endRow: some View {
        EKValueRow(label: "End Repeat") {
            if case .until(let d) = form.ruleEnd {
                EKChip(date: Binding(get: { CalDay.date(d) }, set: { form.ruleEnd = .until(localDate($0)) }), time: false, min: form.start, label: "End Date")
            }
            if case .count(let n) = form.ruleEnd {
                Stepper(value: Binding(get: { n }, set: { form.ruleEnd = .count(max(1, $0)) }), in: 1...999) { Text("\(n) times") }
            }
            EKPopUp(value: endName, label: "End Repeat") { endItems.pickerStyle(.inline).labelsHidden() }
        }
    }

    @ViewBuilder private var travelRow: some View {
        if !form.allDay {
            EKValueRow(label: "Travel Time") {
                EKPopUp(value: form.travel == 0 ? String(localized: "No travel time") : CalFormat.duration(form.travel), label: "Travel Time") {
                    Picker("Travel Time", selection: $form.travel) {
                        Text("No travel time").tag(0)
                        ForEach(travelTimes, id: \.self) { t in Text(CalFormat.duration(t)).tag(t) }
                    }
                    .pickerStyle(.inline).labelsHidden()
                }
            }
        }
    }

    private func calendarPopUp(height: CGFloat = 22) -> some View {
        EKPopUp(value: model.cal.calMap[form.calendarId]?.name ?? "", dot: tint, height: height, label: "Calendar") {
            Picker("Calendar", selection: $form.calendarId) {
                ForEach(writable) { c in Text(c.name).tag(c.id) }
            }
            .pickerStyle(.inline).labelsHidden()
        }
    }

    // MARK: alerts

    private func setAlarms(_ next: Set<Int>) {
        form.alarms = next
        alarmsTouched = true
    }

    private func removeAlarm(_ a: Int) { setAlarms(form.alarms.subtracting([a])) }

    /// The offsets one can pick; with `replacing` the row's own one stays among them.
    private func alarmChoices(replacing old: Int?) -> some View {
        ForEach((form.allDay ? allDayAlarms : timedAlarms).filter { $0 == old || !form.alarms.contains($0) }, id: \.self) { m in
            Button {
                setAlarms(form.alarms.subtracting(old.map { [$0] } ?? []).union([m]))
            } label: {
                if m == old { Label(CalFormat.alarm(m, allDay: form.allDay), systemImage: "checkmark") } else { Text(CalFormat.alarm(m, allDay: form.allDay)) }
            }
        }
    }

    private func alarmPopUp(_ a: Int, label: LocalizedStringKey) -> some View {
        EKPopUp(value: CalFormat.alarm(a, allDay: form.allDay), label: label) {
            Button("None") { removeAlarm(a) }
            alarmChoices(replacing: a)
        }
    }

    private func addAlarmRow(_ title: LocalizedStringKey) -> some View {
        Menu { alarmChoices(replacing: nil) } label: { EKActionLabel(icon: "plus", title: title) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .padding(.horizontal, EK.pad)
            .frame(minHeight: EK.row)
    }

    // MARK: attendees

    @ViewBuilder private var inviteeRows: some View {
        if let o = occ {
            ForEach((attendees?.attendees ?? []).filter { !form.uninvited.contains($0.userId) }) { a in
                inviteeRow(name: a.displayName, color: Color(hex: "#7d35b0"), response: CalResponse.of(a.response)) { form.uninvited.insert(a.userId) }
            }
            ForEach(model.cal.guests(of: o.master.id).filter { !form.removedGuests.contains($0.id) }) { g in
                inviteeRow(name: g.name ?? g.email, color: Color(hex: "#8a5200"), response: g.response) { form.removedGuests.insert(g.id) }
            }
        }
        ForEach(form.invites) { i in
            inviteeRow(name: i.name, color: Color(hex: i.email ? "#8a5200" : "#7d35b0"), response: nil) { form.invites.removeAll { $0.id == i.id } }
        }
    }

    private func inviteeRow(name: String, color: Color, response: CalResponse?, remove: @escaping () -> Void) -> some View {
        EKRow {
            Text(verbatim: String(name.prefix(1)).uppercased())
                .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                .frame(width: 22, height: 22).background(color, in: .circle).accessibilityHidden(true)
            Text(verbatim: name).lineLimit(1).padding(.leading, 3)
            Spacer(minLength: 8)
            if let response { ResponseLabel(response: response).labelStyle(.titleOnly).font(.system(size: 11.5)) }
            removeButton(Text("Remove \(name)"), action: remove)
        }
    }

    private func removeButton(_ label: Text, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(EK.muted)
                .frame(width: 22, height: 22).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder private func inviteSearch(focus: Bool) -> some View {
        EKRow {
            TextField(text: $query, prompt: Text("Name or Email").foregroundStyle(EK.muted)) { Text("Invite People from remio or by Email") }
                .textFieldStyle(.plain).labelsHidden().autocorrectionDisabled()
                .focused($inviteFocused)
                .onSubmit { inviteTyped() }
                .onAppear { if focus { inviteFocused = true } }
        }
        ForEach(found) { p in
            Button {
                form.invites.append(.init(id: p.id, name: p.displayName, email: false))
                query = ""
            } label: {
                EKRow { EKActionLabel(icon: "plus", title: "\(p.displayName)") }
            }
            .buttonStyle(.plain)
        }
        if let email = asEmail {
            if mail?.enabled == true {
                Button { inviteTyped() } label: { EKRow { EKActionLabel(icon: "envelope", title: "Invite by Email") } }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text(verbatim: email))
            } else if mail != nil {
                EKRow { Text("Invitations by email are turned off on this server.").foregroundStyle(EK.muted) }
            }
        }
    }

    /// The typed text as an address not on the list yet, else nil.
    private var asEmail: String? {
        let e = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard looksLikeEmail(e), !form.invites.contains(where: { $0.id == e }) else { return nil }
        if let o = occ, model.cal.guests(of: o.master.id).contains(where: { $0.email == e && !form.removedGuests.contains($0.id) }) { return nil }
        return e
    }

    /// Return takes the address typed, or the only person found.
    private func inviteTyped() {
        if let e = asEmail, mail?.enabled == true {
            form.invites.append(.init(id: e, name: e, email: true))
        } else if found.count == 1, let p = found.first {
            form.invites.append(.init(id: p.id, name: p.displayName, email: false))
        } else {
            return
        }
        query = ""
    }

    private func shortcutLabel(_ title: LocalizedStringKey, _ keys: String) -> some View {
        HStack(spacing: 5) {
            Text(title)
            Text(verbatim: keys).font(.system(size: 11)).opacity(0.65).accessibilityHidden(true)
        }
    }
}
#endif
