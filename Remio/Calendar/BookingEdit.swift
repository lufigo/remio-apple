import RemioCore
import SwiftUI

/// A meeting type (IphoneRezTyp, MacRezTyp): what it is, where the meetings go, who hosts, when guests can book,
/// approval and questions, and the link. Cancel and Save, like the other editors.
struct BookingTypeEditView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let type: BookingType?
    let hostsMax: Int
    /// Set in the panel beside the page: Cancel and Save stand in a bar of the panel and close it.
    var onClose: (() -> Void)?
    @State private var body_ = BookingTypeBody(title: "", calendarId: "")
    @State private var original: BookingTypeBody?
    @State private var current: BookingType?
    @State private var names: [String: String] = [:]
    @State private var status: [String: String] = [:]
    @State private var ownHours = false
    @State private var query = ""
    @State private var found: [Person] = []
    @State private var busy = false
    @State private var error: String?
    @State private var confirm: Confirm?
    @State private var confirmDiscard = false

    enum Confirm: Identifiable { case replace, delete; var id: Self { self } }

    private var dirty: Bool { original != nil && original != body_ }
    private var valid: Bool {
        !body_.title.trimmingCharacters(in: .whitespaces).isEmpty && !body_.calendarId.isEmpty
            && (!ownHours || WeekHoursEditor.valid(body_.hours ?? [:]))
    }

    var body: some View {
        #if os(macOS)
        behaviour(macPanel)
        #else
        NavigationStack {
            behaviour(editorForm)
        }
        #endif
    }

    #if os(iOS)
    private var editorForm: some View {
        Form {
            if let error { Section { Text(error).foregroundStyle(.red) } }
            Section {
                TextField("Name", text: $body_.title, prompt: Text("e.g. Consultation"))
                TextField("Description", text: $body_.description, prompt: Text("What the meeting is about (optional)"), axis: .vertical)
                    .lineLimit(2...6)
            }
            Section {
                Picker("Duration", selection: $body_.durationMin) {
                    ForEach(options([15, 20, 30, 45, 60, 90, 120], body_.durationMin), id: \.self) { Text(CalFormat.duration($0)).tag($0) }
                }
                Picker("Calendar", selection: $body_.calendarId) {
                    if body_.calendarId.isEmpty { Text("Choose").tag("") }
                    ForEach(model.bookingCalendars) { c in Text(c.name).tag(c.id) }
                }
                Picker("Location", selection: $body_.locationKind) {
                    Label("To be agreed", systemImage: "questionmark.circle").tag("none")
                    Label("Video call", systemImage: "video").tag("video")
                    Label("In person", systemImage: "mappin.and.ellipse").tag("place")
                    Label("Phone call", systemImage: "phone").tag("phone")
                }
                if body_.locationKind != "none" {
                    TextField(locationPrompt, text: Binding(get: { body_.location ?? "" }, set: { body_.location = $0.isEmpty ? nil : $0 }))
                }
            } footer: {
                if body_.locationKind == "video" { Text("Without a link of your own, the guest learns it from you by email.") }
            }
            hostsSection
            availabilitySection
            Section("Confirmation") {
                Toggle("I Approve Each Booking", isOn: $body_.approval)
                Toggle("Guests Can Change or Cancel", isOn: $body_.guestChanges)
                if body_.guestChanges {
                    Picker("Until", selection: $body_.changeNoticeMin) {
                        ForEach(options([0, 60, 240, 1440, 2880], body_.changeNoticeMin), id: \.self) { Text(beforeText($0)).tag($0) }
                    }
                }
            }
            questionsSection
            if let current { linkSection(current) }
        }
        .formStyle(.grouped)
        .navigationTitle(type == nil ? Text("New Meeting Type") : Text("Meeting Type"))
        .titleMode(.inline)
        .toolbar {
            if onClose == nil {
                ToolbarItem(placement: .cancellationAction) { cancelButton }
                ToolbarItem(placement: .confirmationAction) { saveButton }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if onClose != nil {
                HStack {
                    Text(type == nil ? "New Meeting Type" : "Meeting Type").font(.headline).lineLimit(1)
                    Spacer()
                    cancelButton
                    saveButton.buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.bar)
            }
        }
    }
    #endif

    /// The dialogs and the loading, the same for the form and the Mac's panel.
    private func behaviour(_ content: some View) -> some View {
        content
        .interactiveDismissDisabled(dirty)
        .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive) { close() }
            Button("Keep Editing", role: .cancel) {}
        }
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                            titleVisibility: .visible, presenting: confirm) { c in
            switch c {
            case .replace: Button("Replace Link", role: .destructive, action: replaceLink)
            case .delete: Button("Delete Meeting Type", role: .destructive, action: delete)
            }
            Button("Cancel", role: .cancel) {}
        } message: { c in
            switch c {
            case .replace: Text("The old link stops working at once. Meetings already booked stay.")
            case .delete: Text("The link stops working. Meetings already booked stay in your calendar.")
            }
        }
        .task(id: query) { await search() }
        .onAppear(perform: start)
    }

    private var cancelButton: some View { Button("Cancel") { if dirty { confirmDiscard = true } else { close() } } }
    private var saveButton: some View { Button("Save", action: save).disabled(!valid || busy) }
    private func close() { if let onClose { onClose() } else { dismiss() } }

    // MARK: sections

    @ViewBuilder private var hostsSection: some View {
        Section {
            Picker("Hosts", selection: $body_.hostsMode) {
                Text("Just Me").tag("solo")
                Text("Together").tag("collective")
                Text("Round Robin").tag("round_robin")
            }
            .pickerStyle(.segmented)
            if body_.hostsMode != "solo" {
                ForEach(body_.hosts, id: \.self) { id in
                    HStack(spacing: 10) {
                        Avatar(name: names[id] ?? "?", color: .green)
                        Text(verbatim: names[id] ?? "").lineLimit(1)
                        Spacer(minLength: 8)
                        Text(hostStatus(status[id])).font(.footnote).foregroundStyle(.secondary)
                        Button { body_.hosts.removeAll { $0 == id } } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(minWidth: touchTarget, minHeight: touchTarget)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("Remove \(names[id] ?? "")"))
                    }
                }
                if body_.hosts.count < hostsMax {
                    TextField("Add a Host", text: $query, prompt: Text("Name or email"))
                        .autocorrectionDisabled()
                    ForEach(found) { p in
                        Button {
                            names[p.id] = p.displayName
                            body_.hosts.append(p.id)
                            query = ""
                        } label: {
                            Label(p.displayName, systemImage: "plus.circle").frame(minHeight: touchTarget, alignment: .leading).contentShape(.rect)
                        }
                    }
                }
            }
        } header: {
            Text("Hosts")
        } footer: {
            switch body_.hostsMode {
            case "collective": Text("Guests see only the times when everyone is free; all of you get the event.")
            case "round_robin": Text("Each booking goes to one free host in turn.")
            default: EmptyView()
            }
        }
    }

    @ViewBuilder private var availabilitySection: some View {
        Section {
            Toggle("Own Hours for This Type", isOn: $ownHours)
                .onChange(of: ownHours) { _, on in body_.hours = on ? (body_.hours ?? defaultHours) : nil }
            if ownHours {
                WeekHoursEditor(hours: Binding(get: { body_.hours ?? [:] }, set: { body_.hours = $0 }))
            }
            Picker("Break Between Meetings", selection: $body_.bufferMin) {
                ForEach(options([0, 5, 10, 15, 30, 60], body_.bufferMin), id: \.self) { m in
                    if m == 0 { Text("None").tag(m) } else { Text(CalFormat.duration(m)).tag(m) }
                }
            }
            Picker("Book At Least", selection: $body_.noticeMin) {
                ForEach(options([0, 60, 240, 1440, 2880, 10080], body_.noticeMin), id: \.self) { Text(beforeText($0)).tag($0) }
            }
            Picker("Book Up To", selection: $body_.horizonDays) {
                ForEach(options([7, 14, 30, 60, 90, 180, 365], body_.horizonDays), id: \.self) { Text("\($0) days ahead").tag($0) }
            }
            Picker("At Most a Day", selection: Binding(get: { body_.maxPerDay ?? 0 }, set: { body_.maxPerDay = $0 == 0 ? nil : $0 })) {
                Text("No Limit").tag(0)
                ForEach(options([1, 2, 3, 4, 5, 6, 8, 10], body_.maxPerDay ?? 1), id: \.self) { Text(verbatim: "\($0)").tag($0) }
            }
        } header: {
            Text("When Guests Can Book")
        } footer: {
            if !ownHours { Text("Your free time decides: working hours and the calendars that count as busy.") }
        }
    }

    @ViewBuilder private var questionsSection: some View {
        Section {
            ForEach($body_.questions.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Question", text: $body_.questions[i].label, axis: .vertical)
                    HStack {
                        Toggle("Required", isOn: $body_.questions[i].required).fixedSize()
                        Spacer()
                        Toggle("Long Answer", isOn: $body_.questions[i].long).fixedSize()
                    }
                    .font(.subheadline)
                    #if os(iOS)
                    .toggleStyle(.button)
                    #endif
                }
                .swipeActions { Button("Delete", role: .destructive) { body_.questions.remove(at: i) } }
                .contextMenu { Button("Delete Question", systemImage: "trash", role: .destructive) { body_.questions.remove(at: i) } }
            }
            if body_.questions.count < 10 {
                Button("Add Question", systemImage: "plus") { body_.questions.append(BookingQuestion(label: "")) }
            }
        } header: {
            Text("Questions for the Guest")
        } footer: {
            Text("The guest always gives a name and an email.")
        }
    }

    @ViewBuilder private func linkSection(_ t: BookingType) -> some View {
        Section("Link") {
            Toggle("Page On", isOn: $body_.enabled)
            if let url = model.bookingLink(t.url) {
                Text(verbatim: url.absoluteString).font(.footnote.monospaced()).textSelection(.enabled).lineLimit(2)
                HStack(spacing: 12) {
                    CopyLinkButton(url: url)
                    ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                }
                .buttonStyle(.bordered)
            }
            Button("Replace Link…", systemImage: "arrow.triangle.2.circlepath") { confirm = .replace }
        }
        Section {
            Button("Delete Meeting Type", role: .destructive) { confirm = .delete }
        }
    }

    // MARK: helpers

    private var locationPrompt: LocalizedStringKey {
        switch body_.locationKind {
        case "video": "Link to the call (optional)"
        case "place": "Address"
        default: "Phone number (optional)"
        }
    }

    private var confirmTitle: Text {
        switch confirm {
        case .replace: Text("Replace the link?")
        default: Text("Delete “\(body_.title)”?")
        }
    }

    private var defaultHours: WeekHours { WeekHoursEditor.workweek }

    /// The choices plus the current value when it is not one of them.
    private func options(_ base: [Int], _ current: Int) -> [Int] { base.contains(current) ? base : (base + [current]).sorted() }

    private func beforeText(_ m: Int) -> String {
        m == 0 ? String(localized: "Any time before") : String(localized: "\(CalFormat.duration(m)) before")
    }

    private func hostStatus(_ s: String?) -> LocalizedStringKey {
        switch s {
        case "accepted": "agreed"
        case "declined": "declined"
        case "pending": "asked"
        default: "will be asked"
        }
    }

    private func start() {
        guard original == nil else { return }
        if let type {
            body_ = BookingTypeBody(type)
            current = type
            for h in type.hosts { names[h.userId] = h.name; status[h.userId] = h.status }
            ownHours = type.hours != nil
        } else {
            body_.calendarId = model.bookingCalendars.first { $0.role == .owner }?.id ?? model.bookingCalendars.first?.id ?? ""
        }
        original = body_
    }

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { found = []; return }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        let hits = await model.searchPeople(q)
        found = hits.filter { $0.id != model.userId && $0.id != current?.ownerId && !body_.hosts.contains($0.id) }
    }

    private func save() {
        var b = body_
        b.title = b.title.trimmingCharacters(in: .whitespacesAndNewlines)
        b.description = b.description.trimmingCharacters(in: .whitespacesAndNewlines)
        b.location = b.location?.trimmingCharacters(in: .whitespaces).nilIfEmpty
        b.questions = b.questions.compactMap { q in
            let l = q.label.trimmingCharacters(in: .whitespacesAndNewlines)
            return l.isEmpty ? nil : BookingQuestion(id: q.id, label: String(l.prefix(200)), required: q.required, long: q.long)
        }
        if b.hostsMode == "solo" { b.hosts = [] }
        busy = true
        Task {
            do throws(APIError) {
                _ = try await model.saveBookingType(id: current?.id, b)
                close()
            } catch { self.error = bookingError(error) }
            busy = false
        }
    }

    private func replaceLink() {
        guard let id = current?.id else { return }
        Task {
            do throws(APIError) { current = try await model.newBookingCode(id) } catch { self.error = bookingError(error) }
        }
    }

    private func delete() {
        guard let id = current?.id else { return }
        Task {
            do throws(APIError) { try await model.deleteBookingType(id); close() } catch { self.error = bookingError(error) }
        }
    }
}

#if os(macOS)
// MARK: - the Mac's panel (A2MacRezervaceTyp)

extension BookingTypeEditView {
    fileprivate var macPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Group {
                    if !body_.title.isEmpty { Text(verbatim: body_.title) }
                    else { Text(type == nil ? "New Meeting Type" : "Meeting Type") }
                }
                .font(.system(size: 15, weight: .bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                cancelButton.buttonStyle(EKButtonStyle()).keyboardShortcut(.cancelAction)
                saveButton.buttonStyle(EKButtonStyle(primary: true))
            }
            .frame(height: 52)
            .padding(.horizontal, 12)

            ScrollView {
                VStack(spacing: 12) {
                    if let error { Text(error).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading) }
                    macName
                    macBasics
                    macHosts
                    macAvailability
                    macConfirmation
                    macQuestions
                    if let current { macLink(current) }
                }
                .padding(.horizontal, 12).padding(.bottom, 14)
            }
        }
        .font(.system(size: NSFont.systemFontSize))
        .foregroundStyle(EK.ink)
        .background(EK.ground)
    }

    private var macName: some View {
        EKGroup {
            EKFieldRow(label: "Title", text: $body_.title, prompt: "e.g. Consultation")
            EKRow {
                Text("Description").foregroundStyle(EK.muted).frame(width: 80, alignment: .leading).accessibilityHidden(true)
                TextField(text: $body_.description, prompt: Text("What the meeting is about (optional)").foregroundStyle(EK.muted), axis: .vertical) {
                    Text("Description")
                }
                .textFieldStyle(.plain).labelsHidden().lineLimit(1...6)
            }
        }
    }

    private var macBasics: some View {
        VStack(alignment: .leading, spacing: 5) {
            EKGroup {
                EKValueRow(label: "Duration") {
                    EKPopUp(value: CalFormat.duration(body_.durationMin), label: "Duration") {
                        Picker("Duration", selection: $body_.durationMin) {
                            ForEach(options([15, 20, 30, 45, 60, 90, 120], body_.durationMin), id: \.self) { Text(CalFormat.duration($0)).tag($0) }
                        }
                        .pickerStyle(.inline).labelsHidden()
                    }
                }
                EKValueRow(label: "Calendar") {
                    let c = model.cal.calMap[body_.calendarId]
                    EKPopUp(value: c?.name ?? String(localized: "Choose"), dot: c?.tint, label: "Calendar") {
                        Picker("Calendar", selection: $body_.calendarId) {
                            ForEach(model.bookingCalendars) { c in Text(c.name).tag(c.id) }
                        }
                        .pickerStyle(.inline).labelsHidden()
                    }
                }
                EKValueRow(label: "Location") {
                    EKPopUp(value: locationName(body_.locationKind), label: "Location") {
                        Picker("Location", selection: $body_.locationKind) {
                            ForEach(["none", "video", "place", "phone"], id: \.self) { Text(verbatim: locationName($0)).tag($0) }
                        }
                        .pickerStyle(.inline).labelsHidden()
                    }
                }
                if body_.locationKind != "none" {
                    EKRow {
                        TextField(text: Binding(get: { body_.location ?? "" }, set: { body_.location = $0.isEmpty ? nil : $0 }),
                                  prompt: Text(locationPrompt).foregroundStyle(EK.muted)) { Text(locationPrompt) }
                            .textFieldStyle(.plain).labelsHidden().autocorrectionDisabled()
                    }
                }
            }
            if body_.locationKind == "video" { macNote("Without a link of your own, the guest learns it from you by email.") }
        }
    }

    private var macHosts: some View {
        VStack(alignment: .leading, spacing: 5) {
            EKGroup {
                EKValueRow(label: "Hosts") {
                    Picker("Hosts", selection: $body_.hostsMode) {
                        Text("Just Me").tag("solo")
                        Text("Together").tag("collective")
                        Text("Round Robin").tag("round_robin")
                    }
                    .pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
                }
                if body_.hostsMode != "solo" {
                    ForEach(body_.hosts, id: \.self) { id in
                        EKRow {
                            Text(verbatim: names[id] ?? "").lineLimit(1)
                            Spacer(minLength: 8)
                            Text(hostStatus(status[id])).font(.system(size: 11.5)).foregroundStyle(EK.muted)
                            Button { body_.hosts.removeAll { $0 == id } } label: {
                                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(EK.muted)
                                    .frame(width: 22, height: 22).contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Remove \(names[id] ?? "")"))
                        }
                    }
                    if body_.hosts.count < hostsMax {
                        EKRow {
                            TextField(text: $query, prompt: Text("Name or email").foregroundStyle(EK.muted)) { Text("Add a Host") }
                                .textFieldStyle(.plain).labelsHidden().autocorrectionDisabled()
                        }
                        ForEach(found) { p in
                            Button {
                                names[p.id] = p.displayName
                                body_.hosts.append(p.id)
                                query = ""
                            } label: {
                                EKRow { EKActionLabel(icon: "plus", title: "\(p.displayName)") }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            switch body_.hostsMode {
            case "collective": macNote("Guests see only the times when everyone is free; all of you get the event.")
            case "round_robin": macNote("Each booking goes to one free host in turn.")
            default: EmptyView()
            }
        }
    }

    private var macAvailability: some View {
        VStack(alignment: .leading, spacing: 5) {
            EKGroup(heading: "Booking Times") {
                macSwitch("Own Hours", $ownHours)
                    .onChange(of: ownHours) { _, on in body_.hours = on ? (body_.hours ?? defaultHours) : nil }
                if ownHours {
                    WeekHoursEditor(hours: Binding(get: { body_.hours ?? [:] }, set: { body_.hours = $0 }))
                        .toggleStyle(.switch).controlSize(.small).tint(EK.accent) // as in a form; outside one it is a checkbox
                        .padding(.horizontal, EK.pad).padding(.vertical, 4)
                        .frame(maxWidth: .infinity, minHeight: EK.row, alignment: .leading)
                }
                macChoice("Break Between Meetings", $body_.bufferMin, options([0, 5, 10, 15, 30, 60], body_.bufferMin)) {
                    $0 == 0 ? String(localized: "None") : CalFormat.duration($0)
                }
                macChoice("Book At Least", $body_.noticeMin, options([0, 60, 240, 1440, 2880, 10080], body_.noticeMin), text: beforeText)
                macChoice("Book Ahead Up To", $body_.horizonDays, options([7, 14, 30, 60, 90, 180, 365], body_.horizonDays)) {
                    String(localized: "\($0) days ahead")
                }
                macChoice("At Most a Day", Binding(get: { body_.maxPerDay ?? 0 }, set: { body_.maxPerDay = $0 == 0 ? nil : $0 }),
                          [0] + options([1, 2, 3, 4, 5, 6, 8, 10], body_.maxPerDay ?? 1)) {
                    $0 == 0 ? String(localized: "No Limit") : "\($0)"
                }
            }
            if !ownHours { macNote("Your free time decides: working hours and the calendars that count as busy.") }
        }
    }

    private var macConfirmation: some View {
        EKGroup(heading: "Confirmation") {
            macSwitch("Approve Each Booking", $body_.approval)
            macSwitch("Guests Can Change or Cancel", $body_.guestChanges)
            if body_.guestChanges {
                macChoice("Until", $body_.changeNoticeMin, options([0, 60, 240, 1440, 2880], body_.changeNoticeMin), text: beforeText)
            }
        }
    }

    /// The question and whether it is required; the rest of its settings are in the menu behind that word.
    private var macQuestions: some View {
        VStack(alignment: .leading, spacing: 5) {
            EKGroup(heading: "Questions for the Guest") {
                ForEach($body_.questions.indices, id: \.self) { i in
                    EKRow {
                        TextField(text: $body_.questions[i].label, prompt: Text("Question").foregroundStyle(EK.muted), axis: .vertical) {
                            Text("Question")
                        }
                        .textFieldStyle(.plain).labelsHidden()
                        Menu {
                            Toggle("Required", isOn: $body_.questions[i].required)
                            Toggle("Long Answer", isOn: $body_.questions[i].long)
                            Divider()
                            Button("Delete Question", systemImage: "trash", role: .destructive) { body_.questions.remove(at: i) }
                        } label: {
                            Group {
                                if body_.questions[i].required { Text("required") } else { Image(systemName: "ellipsis") }
                            }
                            .foregroundStyle(EK.muted).frame(minWidth: 22, minHeight: 22).contentShape(.rect)
                        }
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                        .accessibilityLabel(Text("Question Options"))
                    }
                }
                if body_.questions.count < 10 {
                    Button { body_.questions.append(BookingQuestion(label: "")) } label: {
                        EKRow { EKActionLabel(icon: "plus", title: "Add Question") }
                    }
                    .buttonStyle(.plain)
                }
            }
            macNote("The guest always gives a name and an email.")
        }
    }

    @ViewBuilder private func macLink(_ t: BookingType) -> some View {
        EKGroup(heading: "Link") {
            macSwitch("Page On", $body_.enabled)
            if let url = model.bookingLink(t.url) {
                EKRow {
                    Text(verbatim: url.absoluteString.replacingOccurrences(of: "https://", with: ""))
                        .font(.system(size: 11.7, design: .monospaced)).lineLimit(1).textSelection(.enabled)
                    Spacer(minLength: 4)
                    // not on the board: sharing stays reachable
                    ShareLink(item: url) { Image(systemName: "square.and.arrow.up").accessibilityLabel(Text("Share")) }
                        .buttonStyle(EKButtonStyle())
                    CopyLinkButton(url: url, title: "Copy").buttonStyle(EKButtonStyle()).fixedSize()
                }
            }
            Button { confirm = .replace } label: {
                EKRow { EKActionLabel(icon: "arrow.clockwise", title: "Replace Link…") }
            }
            .buttonStyle(.plain)
        }
        EKGroup {
            Button(role: .destructive) { confirm = .delete } label: {
                EKRow {
                    Image(systemName: "trash").frame(width: 15).accessibilityHidden(true)
                    Text("Delete Meeting Type")
                }
                .foregroundStyle(Color.adaptive(light: "#b3261e", dark: "#ff7b72"))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private func macSwitch(_ title: LocalizedStringKey, _ on: Binding<Bool>) -> some View {
        EKValueRow(label: title) {
            Toggle(title, isOn: on).toggleStyle(.switch).controlSize(.small).labelsHidden().tint(EK.accent)
        }
    }

    private func macChoice(_ title: LocalizedStringKey, _ value: Binding<Int>, _ choices: [Int], text: @escaping (Int) -> String) -> some View {
        EKValueRow(label: title) {
            EKPopUp(value: text(value.wrappedValue), label: title) {
                Picker(title, selection: value) {
                    ForEach(choices, id: \.self) { Text(verbatim: text($0)).tag($0) }
                }
                .pickerStyle(.inline).labelsHidden()
            }
        }
    }

    private func macNote(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(EK.muted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, EK.pad)
    }

    private func locationName(_ kind: String) -> String {
        switch kind {
        case "video": String(localized: "Video call")
        case "place": String(localized: "In person")
        case "phone": String(localized: "Phone call")
        default: String(localized: "To be agreed")
        }
    }
}
#endif

/// Working hours by weekday: a day on or off and its first range; further ranges (from the web) are kept as they are.
struct WeekHoursEditor: View {
    @Binding var hours: WeekHours

    static let workweek: WeekHours = Dictionary(uniqueKeysWithValues: (1...5).map { (String($0), [["09:00", "17:00"]]) })

    /// Every range starts before it ends.
    static func valid(_ h: WeekHours) -> Bool {
        h.values.allSatisfy { rs in rs.allSatisfy { r in r.count == 2 && r[0] < r[1] } }
    }

    /// ISO weekdays in the order of the region's week.
    private var days: [Int] {
        let first = Calendar.current.firstWeekday // 1 is Sunday
        return (0..<7).map { ((first + $0 + 5) % 7) + 1 }
    }

    var body: some View {
        ForEach(days, id: \.self) { d in
            let key = String(d)
            let on = !(hours[key] ?? []).isEmpty
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(verbatim: dayName(d)).lineLimit(1)
                    Spacer(minLength: 4)
                    if on {
                        DatePicker("From", selection: time(key, 0), displayedComponents: .hourAndMinute).labelsHidden()
                        DatePicker("To", selection: time(key, 1), displayedComponents: .hourAndMinute).labelsHidden()
                        if (hours[key]?.count ?? 0) > 1 { Text("+\((hours[key]?.count ?? 1) - 1)").font(.footnote).foregroundStyle(.secondary) }
                    } else {
                        Text("free").foregroundStyle(.secondary)
                    }
                    Toggle(dayName(d), isOn: Binding(get: { on }, set: { hours[key] = $0 ? [["09:00", "17:00"]] : nil })).labelsHidden()
                }
                if on, let r = hours[key]?.first, r.count == 2, r[0] >= r[1] { Text("The end must be after the start.").font(.footnote).foregroundStyle(.red) }
            }
        }
    }

    private func dayName(_ iso: Int) -> String { Calendar.current.standaloneWeekdaySymbols[iso % 7].localizedCapitalized }

    private func time(_ key: String, _ i: Int) -> Binding<Date> {
        Binding(get: {
            let s = hours[key]?.first?[i] ?? "09:00"
            return instantOf("2001-01-01T" + s, nil)
        }, set: { d in
            guard var rs = hours[key], !rs.isEmpty, rs[0].count == 2 else { return }
            rs[0][i] = String(wallIn(d, nil).suffix(5))
            hours[key] = rs
        })
    }
}

/// Free time (IphoneRezVolno): whether busy time counts at all, which calendars make me busy, who may see it, and the
/// working hours booking pages and "Find a Time" use. Each change is saved at once.
struct FreeTimeView: View {
    @Environment(AppModel.self) private var model
    @State private var a: Availability?
    @State private var error: String?
    @State private var saving: Task<Void, Never>?

    var body: some View {
        page
        .navigationTitle("Free Time")
        .titleMode(.inline)
        .task { await load() }
    }

    #if os(iOS)
    private var page: some View {
        GeometryReader { geo in
            Group {
                if geo.size.width >= 760, let a {
                    // settings beside the week on a time line (A2MacVolnyCas)
                    HStack(alignment: .top, spacing: 0) {
                        Form { settings(a) }.formStyle(.grouped).frame(width: 340)
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Working Hours").font(.headline)
                                WorkHoursTimeline(hours: Binding(get: { self.a?.hours ?? [:] }, set: { h in update { $0.hours = h } })).pageCard()
                                Text("Drag the ends or the middle of a bar. Time zone: \(a.timezone ?? TimeZone.current.identifier)")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            .padding(16)
                        }
                    }
                } else {
                    Form {
                        if let a {
                            settings(a)
                            Section {
                                WeekHoursEditor(hours: Binding(get: { a.hours }, set: { h in update { $0.hours = h } }))
                            } header: {
                                Text("Working Hours")
                            } footer: {
                                Text("Time zone: \(a.timezone ?? TimeZone.current.identifier)")
                            }
                        } else if error == nil {
                            ProgressView().frame(maxWidth: .infinity)
                        } else if let error {
                            Section { Text(error).foregroundStyle(.red) }
                        }
                    }
                    .formStyle(.grouped)
                }
            }
        }
    }

    @ViewBuilder private func settings(_ a: Availability) -> some View {
        if let error { Section { Text(error).foregroundStyle(.red) } }
        Section {
            Toggle("Count My Free Time", isOn: bind(\.enabled))
        } footer: {
            Text("Booking pages offer only times when you are free, and people on this server can find a time with you.")
        }
        Section {
            ForEach(model.cal.calendars.filter { $0.kind != "holidays" }) { c in
                Toggle(isOn: Binding(get: { a.calendarIds.contains(c.id) }, set: { on in
                    var ids = a.calendarIds.filter { $0 != c.id }
                    if on { ids.append(c.id) }
                    update { $0.calendarIds = ids }
                })) {
                    Label { Text(c.name) } icon: { Image(systemName: "circle.fill").foregroundStyle(c.tint) }
                }
            }
        } header: {
            Text("Calendars That Make Me Busy")
        }
        Section {
            Picker("Who Sees When I Am Busy", selection: bind(\.visibility)) {
                Text("Nobody").tag("nobody")
                Text("People on This Server").tag("instance")
            }
            .disabled(!a.enabled || !a.freeBusyAllowed)
        } footer: {
            if !a.freeBusyAllowed { Text("The admin does not allow sharing busy time on this server.") }
            else { Text("They see only busy or free, never the events.") }
        }
    }

    #else
    /// Settings beside the week on a time line, one under the other in a narrow window (A2MacVolnyCas).
    private var page: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 700
            let columns = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 20)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Changes are saved right away.").foregroundStyle(EK.muted)
                    if let error { Text(error).foregroundStyle(.red) }
                    if let a {
                        columns {
                            macSettings(a).frame(width: wide ? 340 : nil)
                            macHours(a).frame(maxWidth: .infinity)
                        }
                    } else if error == nil {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24).padding(.vertical, 16)
            }
        }
        .font(.system(size: NSFont.systemFontSize))
        .foregroundStyle(EK.ink)
        .background(EK.ground)
    }

    private func macSettings(_ a: Availability) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                EKGroup {
                    EKValueRow(label: "Count My Free Time") {
                        Toggle("Count My Free Time", isOn: bind(\.enabled))
                            .toggleStyle(.switch).controlSize(.small).labelsHidden().tint(EK.accent)
                    }
                }
                macNote("Booking pages offer only times when you are free, and people on this server can find a time with you.")
            }
            EKGroup(heading: "Makes Me Busy") {
                ForEach(model.cal.calendars.filter { $0.kind != "holidays" }) { c in
                    EKRow {
                        Toggle(isOn: Binding(get: { a.calendarIds.contains(c.id) }, set: { on in
                            var ids = a.calendarIds.filter { $0 != c.id }
                            if on { ids.append(c.id) }
                            update { $0.calendarIds = ids }
                        })) { Text(c.name).lineLimit(1) }
                        .toggleStyle(CalendarCheckStyle(color: c.tint))
                    }
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                EKGroup {
                    EKValueRow(label: "Who Sees That I Am Busy") {
                        EKPopUp(value: a.visibility == "instance" ? String(localized: "People on This Server") : String(localized: "Nobody"),
                                label: "Who Sees That I Am Busy") {
                            Picker("Who Sees That I Am Busy", selection: bind(\.visibility)) {
                                Text("Nobody").tag("nobody")
                                Text("People on This Server").tag("instance")
                            }
                            .pickerStyle(.inline).labelsHidden()
                        }
                        .disabled(!a.enabled || !a.freeBusyAllowed)
                    }
                }
                if !a.freeBusyAllowed { macNote("The admin does not allow sharing busy time on this server.") }
                else { macNote("They see only busy or free, never the events.") }
            }
        }
    }

    private func macHours(_ a: Availability) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Working Hours").font(.system(size: 11, weight: .semibold)).foregroundStyle(EK.muted)
                .padding(.horizontal, EK.pad).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 8) {
                WorkHoursTimeline(hours: Binding(get: { self.a?.hours ?? [:] }, set: { h in update { $0.hours = h } }))
                macNote("Drag the ends or the middle of a bar. Time zone: \(a.timezone ?? TimeZone.current.identifier)")
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(EK.cell, in: .rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(EK.line, lineWidth: 0.5) }
        }
    }

    private func macNote(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(EK.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, EK.pad)
    }
    #endif

    private func bind<T>(_ k: WritableKeyPath<Availability, T>) -> Binding<T> {
        Binding(get: { a![keyPath: k] }, set: { v in update { $0[keyPath: k] = v } })
    }

    /// Changes the settings here at once and saves them shortly after (a time picker changes them while it turns);
    /// a refusal brings back what the server has.
    private func update(_ change: (inout Availability) -> Void) {
        guard var next = a else { return }
        change(&next)
        a = next
        guard WeekHoursEditor.valid(next.hours) else { return }
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            do throws(APIError) { a = try await model.saveAvailability(next); error = nil }
            catch { self.error = bookingError(error); await load() }
        }
    }

    private func load() async {
        do throws(APIError) {
            var got = try await model.availability()
            if got.timezone == nil && got.hours.isEmpty { got.hours = WeekHoursEditor.workweek } // never saved yet
            a = got
        } catch { self.error = bookingError(error) }
    }
}

#if os(macOS)
/// A square of the calendar's colour with a tick (A2MacVolnyCas); the whole row toggles.
private struct CalendarCheckStyle: ToggleStyle {
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 9) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(configuration.isOn ? color : .clear)
                    .strokeBorder(color, lineWidth: 1.5)
                    .frame(width: 15, height: 15)
                    .overlay {
                        if configuration.isOn { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white) }
                    }
                configuration.label
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}
#endif
