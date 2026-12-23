import RemioCore
import SwiftUI

/// "Find a Time" (IphoneRezNajit, MacRezNajit): the busy time of the people invited for a day, suggestions when
/// everyone known is free, and Use to move the event there. People who do not share busy time are left out, and the
/// screen says so.
struct FindTimeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let occ: Occ
    let attendees: EventAttendees
    @State private var day = ""
    @State private var start = Date()
    @State private var duration = 30
    @State private var workOnly = true
    @State private var busy: [String: FreeBusyUser] = [:]
    @State private var hours: WeekHours?
    @State private var hoursKnown = false
    @State private var error: String?
    @State private var askScope = false

    struct Person: Identifiable, Hashable { let id: String; let name: String }

    /// Me, the organizer and everyone who has not declined, at most 20 (the server's limit).
    private var people: [Person] {
        var out: [Person] = []
        func add(_ id: String, _ name: String) { if !out.contains(where: { $0.id == id }) { out.append(Person(id: id, name: name)) } }
        if let me = model.userId { add(me, String(localized: "You")) }
        if let o = attendees.organizer { add(o.userId, o.displayName) }
        for a in attendees.attendees where a.response != "declined" { add(a.userId, a.displayName) }
        return Array(out.prefix(20))
    }

    private var known: [[FindTime.Block]] { busy.values.filter(\.known).map { $0.busy.map(FindTime.Block.init) } }
    private var unknown: [Person] { people.filter { busy[$0.id].map { !$0.known } ?? false } }
    private var end: Date { start.addingTimeInterval(TimeInterval(duration * 60)) }

    private var suggestions: [Date] {
        guard !busy.isEmpty else { return [] }
        return FindTime.suggestions(known: known, from: day, zone: .current, durationMin: duration, hours: hours, hoursKnown: hoursKnown,
                                    workOnly: workOnly, now: Date())
    }

    /// The hours the grid shows: working hours of the day, or 8 to 20.
    private var window: (Int, Int) {
        guard workOnly else { return (8, 20) }
        let rs = hoursKnown ? FindTime.ranges(hours, day: day) : [(start: 480, end: 1080)]
        guard let a = rs.map(\.start).min(), let b = rs.map(\.end).max() else { return (8, 18) }
        return (a / 60, (b + 59) / 60)
    }

    var body: some View {
        layout
            .confirmationDialog("This is a repeating event.", isPresented: $askScope, titleVisibility: .visible) {
                // D-103: the narrowest first
                Button("Save for This Event Only") { use(.this) }
                Button("Save for Future Events") { use(.following) }
                Button("Save for All Events") { use(.all) }
                Button("Cancel", role: .cancel) {}
            }
            .onAppear(perform: begin)
            .task(id: day) { await load() }
    }

    private func apply() { if occ.recurring { askScope = true } else { use(nil) } }

    private var durations: [Int] { Set([15, 30, 45, 60, 90, 120, duration]).sorted() }

    private func slot(_ s: Date, _ dayName: String) -> String {
        "\(dayName) · \(CalFormat.time(s))–\(CalFormat.time(s.addingTimeInterval(TimeInterval(duration * 60))))"
    }

    #if os(macOS)
    // MARK: the Mac's sheet (A2MacNajitCas)

    private var layout: some View {
        VStack(spacing: 0) {
            ZStack {
                Text("Find a Time").font(.system(size: 15, weight: .bold)).accessibilityAddTraits(.isHeader)
                HStack {
                    Button("Cancel") { dismiss() }.buttonStyle(EKButtonStyle()).keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Use") { apply() }.buttonStyle(EKButtonStyle(primary: true)).keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Rectangle().fill(EK.line).frame(height: 0.5)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let error { Text(error).foregroundStyle(.red) }
                    EKGroup { dayChips }
                    VStack(alignment: .leading, spacing: 5) {
                        EKGroup { grid }
                        legend
                    }
                    EKGroup {
                        EKValueRow(label: "Start") { EKChip(date: $start, time: true, label: "Start") }
                        EKValueRow(label: "Duration") {
                            EKPopUp(value: CalFormat.duration(duration), label: "Duration") {
                                Picker("Duration", selection: $duration) {
                                    ForEach(durations, id: \.self) { Text(CalFormat.duration($0)).tag($0) }
                                }
                                .pickerStyle(.inline).labelsHidden()
                            }
                        }
                        EKValueRow(label: "Working Hours Only") {
                            Toggle("Working Hours Only", isOn: $workOnly).toggleStyle(.switch).controlSize(.mini).labelsHidden().tint(EK.accent)
                        }
                    }
                    if !busy.isEmpty { macSuggestions }
                }
                .padding(.horizontal, 18).padding(.vertical, 12)
            }
        }
        .font(.system(size: NSFont.systemFontSize))
        .foregroundStyle(EK.ink)
        .background(EK.ground)
    }

    private var macSuggestions: some View {
        VStack(alignment: .leading, spacing: 5) {
            EKGroup(heading: "Times When Everyone Is Free") {
                ForEach(suggestions, id: \.self) { s in
                    Button { setStart(s) } label: {
                        EKRow {
                            Text(verbatim: slot(s, macDay(localDate(s))))
                            Spacer(minLength: 8)
                            if s == start { Image(systemName: "checkmark").foregroundStyle(EK.accent).accessibilityLabel(Text("Chosen")) }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                if suggestions.isEmpty { EKRow { Text("No common free time in the next 8 days.").foregroundStyle(EK.muted) } }
            }
            if !unknown.isEmpty {
                Text("Not sharing free time: \(unknown.map(\.name).formatted(.list(type: .and))). The suggestions leave them out.")
                    .font(.system(size: 11)).foregroundStyle(EK.muted)
            }
        }
    }

    /// "st 23. 12."
    private func macDay(_ d: String) -> String {
        CalDay.date(d).formatted(.dateTime.weekday(.abbreviated).day().month(.defaultDigits))
    }
    #else
    private var layout: some View {
        NavigationStack {
            List {
                if let error { Section { Text(error).foregroundStyle(.red) } }
                Section { dayChips }
                Section { grid } footer: { legend }
                Section {
                    DatePicker("Start", selection: $start, displayedComponents: .hourAndMinute)
                    Picker("Duration", selection: $duration) {
                        ForEach(durations, id: \.self) { Text(CalFormat.duration($0)).tag($0) }
                    }
                    Toggle("Working Hours Only", isOn: $workOnly)
                }
                Section {
                    ForEach(suggestions, id: \.self) { s in
                        Button { setStart(s) } label: {
                            HStack {
                                Text(verbatim: slot(s, CalFormat.shortDay(localDate(s))))
                                Spacer()
                                if s == start { Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityLabel(Text("Chosen")) }
                            }
                            .frame(minHeight: touchTarget).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                    if !busy.isEmpty && suggestions.isEmpty { Text("No common free time in the next 8 days.").foregroundStyle(.secondary) }
                } header: {
                    Text("Times When Everyone Is Free")
                } footer: {
                    if !unknown.isEmpty {
                        Text("Not sharing free time: \(unknown.map(\.name).formatted(.list(type: .and))). The suggestions leave them out.")
                    }
                }
            }
            .groupedList()
            .navigationTitle("Find a Time")
            .titleMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Use") { apply() } }
            }
        }
    }
    #endif

    // MARK: parts

    private var dayChips: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(0..<14, id: \.self) { i in
                        let d = addDays(CalDay.today(), i)
                        let on = d == day
                        Button { pick(d) } label: {
                            chipText(d, on: on)
                                .padding(.horizontal, 12).frame(minHeight: platformMac ? 30 : 36)
                                .background(on ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.clear), in: .capsule)
                                .overlay { Capsule().strokeBorder(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: platformMac ? 0.5 : 1) }
                                .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .id(d)
                    }
                }
                .padding(.vertical, platformMac ? 8 : 4)
                .padding(.horizontal, platformMac ? 10 : 0)
                #if os(macOS)
                .tint(EK.accent)
                #endif
            }
            .onAppear { proxy.scrollTo(day, anchor: .center) }
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
    }

    private func chipText(_ d: String, on: Bool) -> Text {
        #if os(macOS)
        Text(verbatim: macDay(d)).fontWeight(on ? .semibold : .regular)
        #else
        Text(verbatim: CalFormat.shortDay(d)).font(.subheadline.weight(on ? .semibold : .regular))
        #endif
    }

    #if os(macOS)
    private var nameFont: Font { .system(size: NSFont.systemFontSize) }
    private var hourFont: Font { .system(size: 11) }
    private var trackFill: AnyShapeStyle { AnyShapeStyle(EK.fill) }
    private var busyFill: Color { EK.accent.opacity(0.55) }
    private var chosenColor: Color { Color(hex: "#e08a00") }
    #else
    private var nameFont: Font { .subheadline }
    private var hourFont: Font { .caption2 }
    private var busyFill: Color { Color.accentColor.opacity(0.55) }
    private var chosenColor: Color { .orange }
    #endif

    private func track(known: Bool?) -> some View {
        let r = RoundedRectangle(cornerRadius: 6)
        #if os(macOS)
        return r.fill(trackFill)
        #else
        return r.fill(.quaternary.opacity(known == false ? 1 : 0.5))
        #endif
    }

    private var grid: some View {
        let (h0, h1) = window
        let span = Double(max(1, h1 - h0) * 3600)
        let dayStart = instantOf(day + String(format: "T%02d:00", h0), nil)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                Color.clear.frame(width: 96)
                GeometryReader { g in
                    ForEach(h0...h1, id: \.self) { h in
                        Text(verbatim: "\(h)").font(hourFont).foregroundStyle(.secondary)
                            .position(x: g.size.width * Double(h - h0) / Double(max(1, h1 - h0)), y: 7)
                    }
                }
                .frame(height: 14)
            }
            ForEach(people) { p in
                HStack(spacing: 0) {
                    Text(verbatim: p.name).font(nameFont).lineLimit(1).frame(width: 96, alignment: .leading)
                    GeometryReader { g in
                        let w = g.size.width
                        let u = busy[p.id]
                        ZStack(alignment: .leading) {
                            track(known: u?.known)
                            if let u, u.known {
                                ForEach(Array(u.busy.enumerated()), id: \.offset) { _, b in
                                    let s = max(0, isoDate(b.start).timeIntervalSince(dayStart)), e = min(span, isoDate(b.end).timeIntervalSince(dayStart))
                                    if e > s {
                                        RoundedRectangle(cornerRadius: 4).fill(busyFill)
                                            .frame(width: w * (e - s) / span).offset(x: w * s / span)
                                    }
                                }
                            } else if u?.known == false {
                                Text("does not share free time").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                            }
                            let s = start.timeIntervalSince(dayStart), e = end.timeIntervalSince(dayStart)
                            if e > 0 && s < span {
                                RoundedRectangle(cornerRadius: 6).strokeBorder(chosenColor, lineWidth: 2)
                                    .frame(width: max(4, w * (min(e, span) - max(s, 0)) / span)).offset(x: w * max(s, 0) / span)
                            }
                        }
                        .contentShape(.rect)
                        .onTapGesture { loc in
                            let m = Int((loc.x / w * span / 60 / 15).rounded(.down)) * 15
                            setStart(dayStart.addingTimeInterval(TimeInterval(m * 60)))
                        }
                    }
                    .frame(height: 32)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: p.name))
                .accessibilityValue(accessibleBusy(p))
            }
        }
        .padding(.top, platformMac ? 8 : 6)
        .padding(.bottom, platformMac ? 10 : 6)
        .padding(.horizontal, platformMac ? 12 : 0)
    }

    private var legend: some View {
        #if os(macOS)
        HStack(spacing: 6) {
            swatch(chosen: false)
            Text("busy")
            swatch(chosen: true).padding(.leading, 12)
            Text("chosen time")
        }
        .font(.system(size: 11)).foregroundStyle(EK.muted)
        #else
        HStack(spacing: 16) {
            Label { Text("busy") } icon: { swatch(chosen: false) }
            Label { Text("chosen time") } icon: { swatch(chosen: true) }
        }
        .font(.footnote)
        #endif
    }

    @ViewBuilder private func swatch(chosen: Bool) -> some View {
        let r = RoundedRectangle(cornerRadius: platformMac ? (chosen ? 6 : 4) : 3)
        Group {
            if chosen { r.strokeBorder(chosenColor, lineWidth: 2) } else { r.fill(busyFill) }
        }
        .frame(width: 14, height: 14).accessibilityHidden(true)
    }

    private func accessibleBusy(_ p: Person) -> Text {
        guard let u = busy[p.id] else { return Text(verbatim: "") }
        guard u.known else { return Text("does not share free time") }
        if u.busy.isEmpty { return Text("free all day") }
        let parts = u.busy.filter { localDate(isoDate($0.start)) == day || localDate(isoDate($0.end)) == day }
            .map { "\(CalFormat.time(isoDate($0.start)))–\(CalFormat.time(isoDate($0.end)))" }
        return parts.isEmpty ? Text("free all day") : Text("busy \(parts.formatted(.list(type: .and)))")
    }

    // MARK: actions

    private func begin() {
        guard day.isEmpty else { return }
        duration = max(5, Int(occ.endAt.timeIntervalSince(occ.startAt) / 60))
        if occ.startAt > Date() {
            day = localDate(occ.startAt)
            start = occ.startAt
        } else {
            // a past event: keep its time of day, today
            day = CalDay.today()
            start = instantOf(day + "T" + wallIn(occ.startAt, nil).suffix(5), nil)
        }
        Task {
            if let a = try? await model.availability() { hours = a.hours; hoursKnown = a.timezone != nil }
        }
    }

    private func pick(_ d: String) {
        let t = wallIn(start, nil).suffix(5)
        day = d
        start = instantOf(d + "T" + t, nil)
    }

    private func setStart(_ s: Date) {
        start = s
        if localDate(s) != day { day = localDate(s) }
    }

    private func load() async {
        guard !day.isEmpty else { return }
        let from = instantOf(day, nil)
        let to = instantOf(addDays(day, 8), nil)
        do throws(APIError) {
            let r = try await model.freeBusy(people.map(\.id), from: from, to: to, exclude: occ.master.id)
            busy = Dictionary(r.users.map { ($0.userId, $0) }, uniquingKeysWith: { a, _ in a })
            error = nil
        } catch { self.error = bookingError(error) }
    }

    /// Moves the event to the chosen time, the wall times in its own zones like dragging does.
    private func use(_ scope: SeriesScope?) {
        let patch: Patch = ["start": .string(wallIn(start, occ.startTz)), "end": .string(wallIn(end, occ.endTz ?? occ.startTz))]
        model.editOcc(occ, patch, scope: scope ?? .this)
        dismiss()
    }
}
