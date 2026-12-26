import RemioCore
import SwiftUI

// The calendar's views (artifact IphoneKalAgenda, IphoneKalDen, IpadKalTyden, IpadKalMesic, MacKalTyden, MacKalMesic):
// an agenda, a time grid of one day or a week, a month. Times are in the device's zone, floating ones as written.
// Dated tasks show as a layer (D-094); events and tasks move by dragging (D-094, D-102).

/// What the views do when something is picked or moved; the calendar screen decides how (inspector, popover, sheet).
struct CalHandlers {
    /// An event clicked or tapped: its detail (iPhone, iPad), its popover (Mac).
    var pick: (Occ) -> Void
    /// The full detail (a double click or Show Details in the popover).
    var details: (Occ) -> Void
    /// The editor: the inspector on the Mac, a sheet on the iPad.
    var edit: (Occ) -> Void
    var openTask: (TaskItem) -> Void
    /// A short message: a move refused, a calendar that is view only.
    var notice: (String) -> Void
    /// The event whose detail or popover is open, for its highlight.
    var selected: OccRef?
    var popover: Binding<OccRef?>
    /// The new event drawn by dragging, waiting in the Mac's popover.
    var draft: Binding<CalDraft?>
    /// A drag let go: the Mac keeps it as the draft, iPhone and iPad open the editor.
    var create: (CalDraft) -> Void
    /// More Options of the popover: the editor with what is filled in (title, calendar).
    var more: (CalDraft, String, String) -> Void
}

private extension TaskOcc {
    var tint: Color { Color(hex: color) }
}

/// A drag payload between days (month and all-day lane): an occurrence or a task.
enum CalDrag {
    static func event(_ o: Occ) -> String { "remio-event|\(o.master.id)|\(o.recurrenceId ?? "")" }
    static func task(_ t: TaskItem) -> String { "remio-task|\(t.id)" }
}

extension AppModel {
    /// A drop on a day (month, all-day lane): an event moves by whole days keeping its time, a task gets the date and
    /// keeps its time. Refused ones say why.
    func drop(_ payload: String, on day: String, notice: (String) -> Void) -> Bool {
        let p = payload.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        if p.count == 2, p[0] == "remio-task", let t = library.task(p[1]) {
            moveTask(t, date: day, time: nil, keepTime: true)
            return true
        }
        guard p.count == 3, p[0] == "remio-event",
              let o = cal.find(id: p[1], rid: p[2].isEmpty ? nil : p[2]) else { return false }
        guard canDrag(o, cal: cal) else { notice(String(localized: "You can’t change events in this calendar.")); return false }
        guard let patch = movePatch(o, days: daysBetween(daysOf(o).0, day), minutes: 0) else { return false }
        editOcc(o, patch)
        return true
    }
}

// MARK: agenda

/// The days ahead that have something on them, from `day` on, tasks among them (D-094): a card for each day
/// (A2IphoneAgenda, A2MacAgenda).
struct CalAgendaView: View {
    @Environment(AppModel.self) private var model
    let day: String
    let handlers: CalHandlers

    private var days: [String] { (0..<90).map { addDays(day, $0) } }

    var body: some View {
        let ds = days
        let map = byDay(occurrences(model.cal, days: ds), days: ds)
        let tasks = Dictionary(grouping: model.taskLayer(from: ds[0], to: addDays(ds[0], ds.count)), by: \.date)
        let shown = ds.filter { map[$0]?.isEmpty == false || tasks[$0]?.isEmpty == false }
        if shown.isEmpty {
            ContentUnavailableView("No Events", systemImage: "calendar", description: Text("Nothing in the next 90 days."))
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(shown, id: \.self) { d in
                        Text(CalFormat.relativeDay(d))
                            .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            .padding(.horizontal, 12).padding(.top, 10)
                            .accessibilityAddTraits(.isHeader)
                        card(d, events: map[d] ?? [], tasks: tasks[d] ?? [])
                    }
                }
                .frame(maxWidth: 660)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16).padding(.bottom, 16)
            }
            .background(platformMac ? Color.adaptive(light: "#f2f2f7", dark: "#161618") : Color.groupedBackground)
        }
    }

    private func card(_ d: String, events: [Occ], tasks: [TaskOcc]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(events.enumerated()), id: \.element.key) { i, o in
                if i > 0 { Divider().padding(.leading, 12) }
                AgendaRow(o: o, day: d, selected: handlers.selected == OccRef(o), pick: { handlers.pick(o) })
                    .popoverIf(handlers.popover, ref: OccRef(o)) { EventPopover(ref: OccRef(o), handlers: handlers) }
            }
            ForEach(Array(tasks.enumerated()), id: \.element.id) { i, t in
                if i > 0 || !events.isEmpty { Divider().padding(.leading, 12) }
                TaskAgendaRow(t: t, open: { handlers.openTask(t.task) })
            }
        }
        .background(platformMac ? Color.adaptive(light: "#ffffff", dark: "#242427") : Color.secondaryGroupedBackground, in: .rect(cornerRadius: platformMac ? 10 : 12))
        .overlay { if platformMac { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.separatorLine.opacity(0.6), lineWidth: 0.5) } }
    }
}

private struct AgendaRow: View {
    let o: Occ
    let day: String
    let selected: Bool
    let pick: () -> Void

    private static func where_(_ o: Occ) -> String? {
        guard !o.ev.busy else { return nil }
        let parts = [safeWebURL(o.ev.conferenceUrl).map(conferenceName), o.ev.location].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: pick) {
                HStack(spacing: 10) {
                    VStack(alignment: .trailing, spacing: 1) {
                        if o.allDay || daysOf(o).0 != day {
                            Text("all-day").font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Text(CalFormat.time(o.startAt)).font(.subheadline.weight(.semibold).monospacedDigit())
                            Text(CalFormat.time(o.endAt)).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    .frame(minWidth: 52, alignment: .trailing)
                    RoundedRectangle(cornerRadius: 2).fill(o.tint).frame(width: 3).frame(maxHeight: .infinity).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(o.displayTitle).lineLimit(2).strikethrough(o.ev.status == "cancelled")
                        #if os(macOS)
                        // A2MacAgenda: how to join and where, nothing else
                        if let line = Self.where_(o) { Text(verbatim: line).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                        #else
                        HStack(spacing: 6) {
                            if o.recurring { Image(systemName: "repeat").accessibilityLabel(Text("Repeats")) }
                            if let place = o.ev.location, !place.isEmpty, !o.ev.busy { Text(place) } else { Text(o.cal.name) }
                        }
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        #endif
                    }
                    Spacer(minLength: 0)
                }
                .fixedSize(horizontal: false, vertical: true)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(o.displayTitle), \(CalFormat.when(o)), \(o.cal.name)"))
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            if !o.ev.busy, let join = safeWebURL(o.ev.conferenceUrl) {
                Link(destination: join) { Label("Join", systemImage: "video") }
                    .buttonStyle(.bordered).controlSize(.small)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(minHeight: touchTarget)
        .background(selected ? o.tint.opacity(0.14) : .clear)
    }
}

/// A task in the agenda: the circle completes it, the row opens it.
private struct TaskAgendaRow: View {
    @Environment(AppModel.self) private var model
    let t: TaskOcc
    let open: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(t.time.map { _ in CalFormat.time(t.startAt) } ?? String(localized: "all-day"))
                .font(.subheadline.monospacedDigit()).foregroundStyle(t.time == nil ? .secondary : .primary)
                .frame(minWidth: 52, alignment: .trailing)
            CheckCircle(done: t.task.isDone, font: .body) { model.toggleDone(t.task) }.tint(t.tint)
            Button(action: open) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(t.task.title).strikethrough(t.task.isDone).foregroundStyle(t.task.isDone ? .secondary : .primary).lineLimit(2)
                    Label(t.listName, systemImage: "checklist").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Task \(t.task.title), \(t.listName)"))
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .frame(minHeight: touchTarget)
    }
}

// MARK: time grid (day and week)

/// What the grid lays out: events and timed tasks side by side.
private enum GridEntry {
    case event(Occ)
    case task(TaskOcc)
    var key: String { switch self { case .event(let o): o.key; case .task(let t): t.id } }
    var start: Date { switch self { case .event(let o): o.startAt; case .task(let t): t.startAt } }
    var end: Date {
        switch self {
        case .event(let o): o.endAt
        case .task(let t): t.startAt.addingTimeInterval(TimeInterval(taskRowMinutes * 60))
        }
    }
}

/// A block being dragged: its key and how far the finger or pointer took it.
private struct GridDrag: Equatable {
    var key: String
    var offset: CGSize
    /// The end is dragged, not the whole block.
    var resize = false
}

/// Hours down, days across, all-day events and untimed tasks above. A drag or a double tap on an empty spot makes a new
/// event there; a block moves by dragging and its bottom edge changes the length (a long press first on touch), in 15
/// minute steps.
struct TimeGridView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let days: [String]
    let handlers: CalHandlers
    var onNew: (String, Int) -> Void
    var onDay: ((String) -> Void)?
    /// iPhone: a narrow gutter, hours as plain numbers, titles only in the week's columns.
    var compact = false

    @ScaledMetric(relativeTo: .caption) private var hour: CGFloat = 52
    private var gutter: CGFloat { compact && days.count > 1 ? 30 : 52 }
    private var narrow: Bool { compact && days.count > 1 }
    @State private var drag: GridDrag?
    /// The new event while it is being drawn.
    @State private var sweep: CalDraft?
    @State private var laneWidth: CGFloat = 0
    @State private var lifted = 0
    @State private var scroll = ScrollPosition(edge: .top)

    var body: some View {
        let occs = occurrences(model.cal, days: days)
        let map = byDay(occs, days: days)
        let tasks = Dictionary(grouping: model.taskLayer(from: days[0], to: addDays(days[days.count - 1], 1)), by: \.date)
        VStack(spacing: 0) {
            if days.count > 1 || platformMac { header }
            allDayStrip(map, tasks: tasks)
            Divider()
            // by offset: the hour rows are placed with offsets inside a GeometryReader, where scrollTo(id) found nothing
            ScrollView {
                grid(map, tasks: tasks)
                    .frame(height: hour * 24)
            }
            .scrollPosition($scroll)
            .scrollDisabled(drag != nil || sweep != nil)
            // after the grid has its size: a scrollTo in onAppear waited for the next update and jumped there on a click
            .task(id: days) {
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled else { return }
                scroll.scrollTo(y: CGFloat(startHour) * hour - (platformMac ? 8 : 0))
            }
            // a day and a week are grids of their own: kept, the scroll came out wrong after switching between them
            .id(days.count)
        }
        #if os(iOS)
        .sensoryFeedback(.impact(weight: .medium), trigger: lifted)
        #endif
    }

    /// Scrolls to an hour before now (or 8:00), so the day opens where it happens. The Mac has room for the whole day
    /// and opens at 8:00 (A2MacTyden, A2MacDen).
    private var startHour: Int {
        !platformMac && days.contains(CalDay.today()) ? max(0, Calendar.current.component(.hour, from: Date()) - 1) : 8
    }

    private var header: some View {
        HStack(spacing: 0) {
            // a colour fills all the height it is offered: without a height the header took half the screen
            Color.clear.frame(width: gutter, height: 0)
            ForEach(days, id: \.self) { d in
                let today = d == CalDay.today()
                Button { onDay?(d) } label: {
                    let name = Text(CalFormat.weekday(d)).font(.caption).foregroundStyle(.secondary)
                    let number = Text(CalFormat.dayNumber(d)).font(.title3.weight(today ? .bold : .semibold))
                        .foregroundStyle(today ? Color.white : Color.primary)
                        .frame(minWidth: 28, minHeight: 28)
                        .background(today ? calendarColor : .clear, in: .circle)
                    // above each other in a narrow column, else "Mon 21" in a line
                    Group {
                        if compact { VStack(spacing: 2) { name; number } } else { HStack(spacing: 4) { name; number } }
                    }
                    .frame(maxWidth: .infinity, minHeight: touchTarget)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(CalFormat.dayHeader(d)))
                .accessibilityAddTraits(today ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private func allDayStrip(_ map: [String: [Occ]], tasks: [String: [TaskOcc]]) -> some View {
        let drawn = sweep ?? handlers.draft.wrappedValue
            HStack(alignment: .top, spacing: 0) {
                Text("all-day").font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                    .lineLimit(2).minimumScaleFactor(0.6) // two lines in the narrow gutter of the iPhone week
                    .frame(width: gutter - 6, alignment: .trailing).padding(.trailing, 6)
                ForEach(days, id: \.self) { d in
                    VStack(spacing: 2) {
                        ForEach((map[d] ?? []).filter(\.allDay)) { o in
                            EventChip(o: o, selected: handlers.selected == OccRef(o) || handlers.popover.wrappedValue == OccRef(o))
                                .onTapGesture { handlers.pick(o) }
                                .accessibilityAddTraits(.isButton)
                                .accessibilityAction { handlers.pick(o) }
                                .modifier(DraggableIf(on: canDrag(o, cal: model.cal), payload: CalDrag.event(o)))
                                .popoverIf(handlers.popover, ref: OccRef(o)) { EventPopover(ref: OccRef(o), handlers: handlers) }
                        }
                        ForEach((tasks[d] ?? []).filter { $0.time == nil }) { t in
                            TaskChip(t: t, open: { handlers.openTask(t.task) })
                                .draggable(CalDrag.task(t.task))
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 24, maxHeight: .infinity, alignment: .top)
                    .padding(.horizontal, 1)
                    .background {
                        Color.clear.contentShape(.rect)
                            .calSweep(space: "calLane") { a, b in
                                sweep = .days(days[column(a.x)], days[column(b.x)])
                            } ended: { letGo() }
                    }
                    .background(drawn.map { $0.allDay && $0.first <= d && d <= $0.last } == true ? calendarColor.opacity(0.18) : .clear)
                    .draftPopover(handlers, anchor: handlers.draft.wrappedValue.map { $0.allDay && $0.last == d } == true)
                    .contentShape(.rect)
                    .dropDestination(for: String.self) { items, _ in
                        items.first.map { model.drop($0, on: d, notice: handlers.notice) } ?? false
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { laneWidth = $0 }
            .coordinateSpace(.named("calLane"))
            .padding(.vertical, 4)
    }

    private func column(_ x: CGFloat) -> Int {
        let w = (laneWidth - gutter) / CGFloat(max(1, days.count))
        return w > 0 ? min(days.count - 1, max(0, Int((x - gutter) / w))) : 0
    }

    private func letGo() {
        guard let d = sweep else { return }
        sweep = nil
        handlers.create(d)
    }

    private func grid(_ map: [String: [Occ]], tasks: [String: [TaskOcc]]) -> some View {
        GeometryReader { geo in
            let colW = (geo.size.width - gutter) / CGFloat(max(1, days.count))
            ZStack(alignment: .topLeading) {
                // hour lines and labels
                ForEach(0..<24, id: \.self) { h in
                    HStack(alignment: .top, spacing: 6) {
                        Text(narrow ? String(h) : CalFormat.gutterHour(Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date()) ?? Date()))
                            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .frame(width: gutter - 6, alignment: .trailing)
                            .opacity(h == 0 ? 0 : 1)
                            .offset(y: -7)
                        Rectangle().fill(Color.separatorLine).frame(height: 0.5)
                    }
                    .frame(height: hour, alignment: .top)
                    .offset(y: CGFloat(h) * hour)
                }
                // day separators
                ForEach(1..<max(1, days.count), id: \.self) { i in
                    Rectangle().fill(Color.separatorLine).frame(width: 0.5, height: hour * 24)
                        .offset(x: gutter + colW * CGFloat(i))
                }
                // empty spots: a double tap makes a new event at that half hour
                Color.clear.contentShape(.rect)
                    .frame(width: max(0, geo.size.width - gutter), height: hour * 24)
                    .offset(x: gutter)
                    .gesture(SpatialTapGesture(count: 2).onEnded { v in
                        let i = min(days.count - 1, max(0, Int(v.location.x / colW)))
                        let minutes = Int((v.location.y / hour * 2).rounded(.down)) * 30
                        onNew(days[i], min(23 * 60 + 30, max(0, minutes)))
                    })
                    .calSweep(space: "calGrid") { a, b in
                        let at = { (p: CGPoint) -> Int in
                            let i = colW > 0 ? min(days.count - 1, max(0, Int((p.x - gutter) / colW))) : 0
                            return i * 1440 + Int(min(24, max(0, p.y / hour)) * 60)
                        }
                        let s = sweptSpan(at(a), at(b)), last = (s.to - 1) / 1440 // an end at midnight belongs to the day before
                        sweep = CalDraft(first: days[s.from / 1440], last: days[last], start: s.from % 1440, end: s.to - last * 1440)
                    } ended: { letGo() }
                    .accessibilityHidden(true)
                // events and timed tasks
                ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                    let entries = (map[d] ?? []).filter { !$0.allDay }.map(GridEntry.event) + (tasks[d] ?? []).filter { $0.time != nil }.map(GridEntry.task)
                    let dayStart = CalDay.date(d)
                    ForEach(layoutDay(entries, start: { $0.start }, end: { $0.end }), id: \.item.key) { p in
                        let top = max(0, p.item.start.timeIntervalSince(dayStart)) / 3600 * hour
                        let bottom = min(24 * 3600, p.item.end.timeIntervalSince(dayStart)) / 3600 * hour
                        let w = colW / CGFloat(max(1, p.cols))
                        let stretch = drag?.key == p.item.key && drag?.resize == true ? drag!.offset.height : 0
                        let height = max(22, bottom - top - 1 + stretch)
                        block(p.item, day: i, colW: colW, height: height)
                            .frame(width: max(0, w - 2), height: height)
                            .offset(x: gutter + colW * CGFloat(i) + w * CGFloat(p.col) + 1, y: top)
                            .offset(drag?.key == p.item.key && drag?.resize == false ? drag!.offset : .zero)
                            .zIndex(drag?.key == p.item.key ? 1 : 0)
                    }
                }
                // the event being drawn
                if let drawn = sweep ?? handlers.draft.wrappedValue, let from = drawn.start, let to = drawn.end {
                    ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                        if drawn.first <= d && d <= drawn.last {
                            let top: CGFloat = d == drawn.first ? CGFloat(from) / 60 * hour : 0
                            let bottom: CGFloat = d == drawn.last ? CGFloat(to) / 60 * hour : 24 * hour
                            drawnBlock(drawn, width: max(0, colW - 2), height: max(14, bottom - top - 1))
                                .draftPopover(handlers, anchor: sweep == nil && d == drawn.first)
                                .offset(x: gutter + colW * CGFloat(i) + 1, y: top)
                        }
                    }
                }
                // now
                TimelineView(.everyMinute) { ctx in
                    let today = CalDay.today()
                    if let i = days.firstIndex(of: today) {
                        let y = ctx.date.timeIntervalSince(CalDay.date(today)) / 3600 * hour
                        HStack(spacing: 0) {
                            Circle().fill(calendarColor).frame(width: 8, height: 8)
                            Rectangle().fill(calendarColor).frame(height: 1.5)
                        }
                        .frame(width: colW + 4)
                        .offset(x: gutter + colW * CGFloat(i) - 4, y: y - 4)
                        .accessibilityHidden(true)
                    }
                }
                .allowsHitTesting(false)
            }
            .coordinateSpace(.named("calGrid"))
        }
    }

    // MARK: blocks and dragging

    /// One day's part of the event being drawn. A function of its own: inside the grid it was too much for the type checker of Xcode 26.
    private func drawnBlock(_ drawn: CalDraft, width: CGFloat, height: CGFloat) -> some View {
        let start: String = CalFormat.time(instantOf(drawn.walls.start, nil))
        return VStack(alignment: .leading, spacing: 1) {
            Text("New Event").font(.caption.weight(.semibold))
            Text(start).font(.caption2)
        }
        .lineLimit(1)
        .padding(.horizontal, 4).padding(.vertical, 2)
        .frame(width: width, height: height, alignment: .topLeading)
        .background(calendarColor.opacity(0.25), in: .rect(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(calendarColor, lineWidth: 1) }
        .clipped()
    }

    @ViewBuilder private func block(_ e: GridEntry, day: Int, colW: CGFloat, height: CGFloat) -> some View {
        let lift = drag?.key == e.key && drag?.resize == false && !reduceMotion
        switch e {
        case .event(let o):
            let ref = OccRef(o)
            EventBlock(o: o, selected: handlers.selected == ref || handlers.popover.wrappedValue == ref, compact: height < 36, narrow: narrow)
                .scaleEffect(lift ? 1.02 : 1)
                .shadow(color: .black.opacity(lift ? 0.25 : 0), radius: lift ? 8 : 0, y: lift ? 4 : 0)
                .gesture(moveGesture(key: o.key, allowed: canDrag(o, cal: model.cal), colW: colW, day: day) { days, minutes in
                    guard let patch = movePatch(o, days: days, minutes: minutes) else { return false }
                    model.editOcc(o, patch)
                    return true
                })
                .simultaneousGesture(TapGesture(count: 2).onEnded { handlers.details(o) })
                .simultaneousGesture(TapGesture().onEnded { if drag == nil { handlers.pick(o) } })
                .accessibilityAction { handlers.pick(o) }
                .accessibilityActions {
                    if canDrag(o, cal: model.cal) {
                        Button("Move 15 Minutes Later") { if let p = movePatch(o, days: 0, minutes: 15) { model.editOcc(o, p) } }
                        Button("Move 15 Minutes Earlier") { if let p = movePatch(o, days: 0, minutes: -15) { model.editOcc(o, p) } }
                    }
                }
                .overlay(alignment: .bottom) {
                    if canDrag(o, cal: model.cal) && height >= 30 { resizeHandle(o, day: day, colW: colW) }
                }
                .popoverIf(handlers.popover, ref: ref) { EventPopover(ref: ref, handlers: handlers) }
        case .task(let t):
            TaskBlock(t: t, open: { handlers.openTask(t.task) })
                .scaleEffect(lift ? 1.02 : 1)
                .shadow(color: .black.opacity(lift ? 0.25 : 0), radius: lift ? 8 : 0, y: lift ? 4 : 0)
                .gesture(moveGesture(key: t.id, allowed: true, colW: colW, day: day) { days, minutes in
                    let at = (Calendar.current.date(byAdding: .day, value: days, to: t.startAt) ?? t.startAt).addingTimeInterval(TimeInterval(minutes * 60))
                    let wall = wallIn(at, nil)
                    model.moveTask(t.task, date: String(wall.prefix(10)), time: String(wall.suffix(5)), keepTime: false)
                    return true
                })
        }
    }

    /// The bottom edge of a block: dragging it changes when the event ends.
    private func resizeHandle(_ o: Occ, day: Int, colW: CGFloat) -> some View {
        Color.clear
            .frame(height: platformMac ? 6 : 14)
            .contentShape(.rect)
            #if os(macOS)
            .pointerStyle(.frameResize(position: .bottom))
            #endif
            .gesture(moveGesture(key: o.key, allowed: true, colW: colW, day: day, resize: true) { _, minutes in
                guard let patch = resizePatch(o, minutes: minutes) else { return false }
                model.editOcc(o, patch)
                return true
            })
            .onTapGesture { handlers.pick(o) }
            .accessibilityHidden(true)
    }

    /// Lifts after a long press on touch, at once with a pointer on the Mac. On release the block settles on its 15
    /// minute slot in 120 ms; a refused move goes back in 200 ms with a message (D-102). Reduce Motion: no lift, no
    /// settling, the block still follows the finger.
    private func moveGesture(key: String, allowed: Bool, colW: CGFloat, day: Int, resize: Bool = false, commit: @escaping (Int, Int) -> Bool) -> some Gesture {
        #if os(iOS)
        return LongPressGesture(minimumDuration: 0.35).sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .onChanged { v in
                guard case .second(true, let d) = v else { return }
                guard allowed else { return }
                if drag?.key != key {
                    lifted += 1
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) { drag = GridDrag(key: key, offset: .zero, resize: resize) }
                }
                if let d { drag = GridDrag(key: key, offset: d.translation, resize: resize) }
            }
            .onEnded { v in
                guard case .second(true, let d) = v else { return }
                guard allowed else { handlers.notice(String(localized: "You can’t change events in this calendar.")); return }
                finish(key: key, translation: d?.translation ?? .zero, colW: colW, day: day, resize: resize, commit: commit)
            }
        #else
        return DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { v in
                guard allowed else { return }
                drag = GridDrag(key: key, offset: v.translation, resize: resize)
            }
            .onEnded { v in
                guard allowed else { handlers.notice(String(localized: "You can’t change events in this calendar.")); return }
                finish(key: key, translation: v.translation, colW: colW, day: day, resize: resize, commit: commit)
            }
        #endif
    }

    private func finish(key: String, translation: CGSize, colW: CGFloat, day: Int, resize: Bool, commit: @escaping (Int, Int) -> Bool) {
        let shift = colW > 0 && !resize ? Int((translation.width / colW).rounded()) : 0
        let dDays = min(days.count - 1, max(0, day + shift)) - day
        let minutes = snappedMinutes(points: translation.height, hourHeight: hour)
        let snapped = CGSize(width: CGFloat(dDays) * colW, height: CGFloat(minutes) / 60 * hour)
        if dDays == 0 && minutes == 0 {
            // nothing moved: back to its place
            withAnimation(reduceMotion ? nil : .timingCurve(0.77, 0, 0.175, 1, duration: 0.2)) { drag = nil }
            return
        }
        if reduceMotion {
            if !commit(dDays, minutes) { handlers.notice(String(localized: "The event could not be moved.")) }
            drag = nil
            return
        }
        withAnimation(.easeOut(duration: 0.12)) { drag = GridDrag(key: key, offset: snapped, resize: resize) }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            if commit(dDays, minutes) {
                // the block is drawn at its new place now; the offset goes without animation
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { drag = nil }
            } else {
                withAnimation(.timingCurve(0.77, 0, 0.175, 1, duration: 0.2)) { drag = nil }
                handlers.notice(String(localized: "The event could not be moved."))
            }
        }
    }
}

/// An event in the time grid: its colour as a bar and a tint, the title in text (D-103).
struct EventBlock: View {
    let o: Occ
    let selected: Bool
    let compact: Bool
    var narrow = false

    /// The chosen one is filled with its colour and written in white on the Mac (A2MacDen, A2MacPozvanka).
    private var solid: Bool { platformMac && selected }
    private var quiet: AnyShapeStyle { solid ? AnyShapeStyle(Color.white.opacity(0.85)) : AnyShapeStyle(.secondary) }

    var body: some View {
        HStack(spacing: 0) {
            Rectangle().fill(o.tint).frame(width: narrow ? 2 : 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(o.displayTitle).font(narrow ? .caption2.weight(.semibold) : .caption.weight(.semibold)).lineLimit(compact ? 1 : 3)
                if !compact && !narrow {
                    Text(CalFormat.time(o.startAt)).font(.caption2).foregroundStyle(quiet)
                    if let place = o.ev.location, !place.isEmpty, !o.ev.busy { Text(place).font(.caption2).foregroundStyle(quiet).lineLimit(1) }
                }
            }
            .foregroundStyle(solid ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, narrow ? 2 : 4).padding(.vertical, 2)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(o.tint.opacity(solid ? 1 : selected ? 0.45 : 0.18), in: .rect(cornerRadius: 5))
        .background(.background, in: .rect(cornerRadius: 5)) // opaque while it is dragged over others
        .overlay { if o.ev.status == "tentative" { RoundedRectangle(cornerRadius: 5).strokeBorder(o.tint, style: StrokeStyle(lineWidth: 1, dash: [3, 2])) } }
        .clipShape(.rect(cornerRadius: 5))
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(o.displayTitle), \(CalFormat.when(o)), \(o.cal.name)"))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// A timed task in the grid: a narrow row with its circle, the list's colour as an outline, not a fill, so it does not
/// read as an event (D-094, D-103).
private struct TaskBlock: View {
    @Environment(AppModel.self) private var model
    let t: TaskOcc
    let open: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            CheckCircle(done: t.task.isDone, font: .caption) { model.toggleDone(t.task) }.tint(t.tint)
            Text(t.task.title).font(.caption2.weight(.medium)).lineLimit(1)
                .strikethrough(t.task.isDone).foregroundStyle(t.task.isDone ? .secondary : .primary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.background, in: .rect(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(t.tint.opacity(0.7), lineWidth: 1) }
        .contentShape(.rect)
        .onTapGesture(perform: open)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Task \(t.task.title), \(CalFormat.time(t.startAt)), \(t.listName)"))
        .accessibilityAction(named: Text("Open Task"), open)
    }
}

/// An untimed task in the all-day lane or a month cell.
struct TaskChip: View {
    @Environment(AppModel.self) private var model
    let t: TaskOcc
    let open: () -> Void

    var body: some View {
        HStack(spacing: 3) {
            CheckCircle(done: t.task.isDone, font: .caption2) { model.toggleDone(t.task) }.tint(Color(hex: t.color))
            Text(t.task.title).font(.caption2).lineLimit(1)
                .strikethrough(t.task.isDone).foregroundStyle(t.task.isDone ? .secondary : .primary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 2)
        .contentShape(.rect)
        .onTapGesture(perform: open)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Task \(t.task.title), \(t.listName)"))
        .accessibilityAction(named: Text("Open Task"), open)
    }
}

/// An all-day event or a month cell's event: a dot of its colour and the title.
struct EventChip: View {
    let o: Occ
    var selected = false
    /// A month cell with room: the time of a timed event at the right.
    var time = false
    /// iPhone's month: a bar in place of the dot, the title as far as it goes.
    var narrow = false

    var body: some View {
        HStack(spacing: narrow ? 2 : 4) {
            if !o.allDay {
                if narrow { Rectangle().fill(o.tint).frame(width: 2, height: 11).accessibilityHidden(true) } else { CalDot(color: o.tint, size: 7) }
            }
            Text(o.displayTitle).font(narrow ? .system(size: 10) : .caption2).fontWeight(o.allDay ? .semibold : .regular).lineLimit(1)
            Spacer(minLength: 0)
            if time && !o.allDay { Text(CalFormat.time(o.startAt)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).fixedSize() }
        }
        .padding(.horizontal, narrow ? 1 : 4).padding(.vertical, narrow ? 1 : 2)
        .background(o.allDay ? o.tint.opacity(selected ? 0.45 : 0.18) : (selected ? o.tint.opacity(0.25) : .clear), in: .rect(cornerRadius: 4))
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(o.displayTitle), \(CalFormat.when(o)), \(o.cal.name)"))
    }
}

/// `.draggable` only for what the user may move.
private struct DraggableIf: ViewModifier {
    let on: Bool
    let payload: String
    func body(content: Content) -> some View {
        if on { content.draggable(payload) } else { content }
    }
}

extension View {
    /// The event popover of the Mac and the iPad (A2MacUdalost, A2IpadUdalost), anchored to the block; on the iPhone
    /// the detail is pushed instead and this never opens.
    func popoverIf<P: View>(_ popover: Binding<OccRef?>, ref: OccRef, @ViewBuilder content: @escaping () -> P) -> some View {
        self.popover(isPresented: Binding(get: { popover.wrappedValue == ref }, set: { if !$0, popover.wrappedValue == ref { popover.wrappedValue = nil } }),
                     arrowEdge: .trailing, content: content)
    }
}

// MARK: month

struct MonthGridView: View {
    @Environment(AppModel.self) private var model
    let month: String
    let handlers: CalHandlers
    var onDay: (String) -> Void
    /// iPhone: short titles, a tap on a day makes a new event there; iPad and Mac: titles and times, each event to pick.
    var compact: Bool
    /// The new event while it is being drawn over days.
    @State private var sweep: CalDraft?
    @State private var size = CGSize.zero

    var body: some View {
        let days = CalDay.monthGrid(month)
        let map = byDay(occurrences(model.cal, days: days), days: days)
        let tasks = Dictionary(grouping: model.taskLayer(from: days[0], to: addDays(days[days.count - 1], 1)), by: \.date)
        let today = CalDay.today()
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(days.prefix(7), id: \.self) { d in
                    Text(CalFormat.weekday(d)).font(.caption).foregroundStyle(.secondary)
                        .padding(.trailing, platformMac ? 8 : 0)
                        .frame(maxWidth: .infinity, alignment: platformMac ? .trailing : .center)
                }
            }
            .padding(.vertical, 6)
            Divider()
            GeometryReader { geo in
                let rowH = geo.size.height / 6
                VStack(spacing: 0) {
                    ForEach(0..<6, id: \.self) { r in
                        HStack(spacing: 0) {
                            ForEach(days[(r * 7)..<(r * 7 + 7)], id: \.self) { d in
                                cell(d, items: map[d] ?? [], tasks: tasks[d] ?? [], inMonth: d.prefix(7) == month.prefix(7), today: d == today, height: rowH)
                            }
                        }
                        Divider()
                    }
                }
                .coordinateSpace(.named("calMonth"))
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            }
        }
    }

    /// The day of the grid under a point.
    private func day(at p: CGPoint) -> String {
        let col = size.width > 0 ? min(6, max(0, Int(p.x / (size.width / 7)))) : 0
        let row = size.height > 0 ? min(5, max(0, Int(p.y / (size.height / 6)))) : 0
        return CalDay.monthGrid(month)[row * 7 + col]
    }

    private func cell(_ d: String, items: [Occ], tasks: [TaskOcc], inMonth: Bool, today: Bool, height: CGFloat) -> some View {
        let fit = max(0, Int((height - 34) / (compact ? 14 : 18)))
        let shownEvents = Array(items.prefix(fit)), shownTasks = Array(tasks.prefix(max(0, fit - shownEvents.count)))
        let more = items.count + tasks.count - shownEvents.count - shownTasks.count
        return VStack(alignment: compact ? .center : .leading, spacing: 2) {
            // the number keeps its place whether the day has events or not
            Text(CalFormat.dayNumber(d))
                .font(.callout.weight(today ? .bold : .regular).monospacedDigit())
                .foregroundStyle(today ? Color.white : inMonth ? Color.primary : Color.secondary)
                .frame(minWidth: 26, minHeight: 26)
                .background(today ? calendarColor : .clear, in: .circle)
                .frame(maxWidth: .infinity, alignment: platformMac ? .trailing : compact ? .center : .leading)
            if compact {
                ForEach(shownEvents) { EventChip(o: $0, narrow: true) }
                ForEach(shownTasks) { t in
                    // a task has a ring, an event a bar: not told apart by colour alone (D-103)
                    HStack(spacing: 2) {
                        Circle().strokeBorder(Color(hex: t.color), lineWidth: 1.2).frame(width: 6, height: 6)
                        Text(t.task.title).font(.system(size: 10)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                }
                if more > 0, fit > 0 {
                    Text("\(more) more").font(.system(size: 10)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ForEach(shownEvents) { o in
                    EventChip(o: o, selected: handlers.selected == OccRef(o) || handlers.popover.wrappedValue == OccRef(o), time: size.width > 700)
                        .onTapGesture { handlers.pick(o) }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { handlers.pick(o) }
                        .modifier(DraggableIf(on: canDrag(o, cal: model.cal), payload: CalDrag.event(o)))
                        .popoverIf(handlers.popover, ref: OccRef(o)) { EventPopover(ref: OccRef(o), handlers: handlers) }
                }
                ForEach(shownTasks) { t in
                    TaskChip(t: t, open: { handlers.openTask(t.task) }).draggable(CalDrag.task(t.task))
                }
                if more > 0, fit > 0 {
                    Text("\(more) more").font(.caption2).foregroundStyle(.secondary).padding(.leading, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(compact ? 1 : 3)
        .clipped()
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .top)
        .background {
            if !compact {
                Color.clear.contentShape(.rect)
                    .calSweep(space: "calMonth") { a, b in sweep = .days(day(at: a), day(at: b)) } ended: {
                        guard let drawn = sweep else { return }
                        sweep = nil
                        handlers.create(drawn)
                    }
            }
        }
        .background((sweep ?? handlers.draft.wrappedValue).map { $0.allDay && $0.first <= d && d <= $0.last } == true
            ? calendarColor.opacity(0.18) : !inMonth || CalDay.isWeekend(d) ? Color.tertiaryFill.opacity(0.2) : Color.clear)
        .overlay(alignment: .leading) { Rectangle().fill(Color.separatorLine.opacity(0.6)).frame(width: 0.5) }
        .draftPopover(handlers, anchor: handlers.draft.wrappedValue.map { $0.allDay && $0.last == d } == true)
        .contentShape(.rect)
        .onTapGesture { onDay(d) }
        .accessibilityAction { onDay(d) }
        .dropDestination(for: String.self) { payloads, _ in
            payloads.first.map { model.drop($0, on: d, notice: handlers.notice) } ?? false
        }
        .accessibilityElement(children: compact ? .ignore : .contain)
        .accessibilityLabel(Text("\(CalFormat.dayHeader(d)), \(items.count) events, \(tasks.count) tasks"))
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: year

/// Twelve months, a day darker the more is on it (A2MacRok, A2IphoneRok). A month opens the month view; with room for
/// it, a day opens that day.
struct YearGridView: View {
    @Environment(AppModel.self) private var model
    let year: String
    var compact: Bool
    var onMonth: (String) -> Void
    var onDay: (String) -> Void

    var body: some View {
        let months = (0..<12).map { CalDay.addMonths(String(year.prefix(4)) + "-01-01", $0) }
        let first = months[0], end = CalDay.addMonths(first, 12)
        let days = (0..<daysBetween(first, end)).map { addDays(first, $0) }
        let busy = byDay(occurrences(model.cal, days: days), days: days).mapValues(\.count)
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: compact ? 10 : 24, alignment: .top), count: compact ? 3 : 4),
                      spacing: compact ? 14 : 24) {
                ForEach(months, id: \.self) { month($0, busy: busy) }
            }
            .padding(compact ? 10 : 20)
        }
    }

    private func month(_ m: String, busy: [String: Int]) -> some View {
        let today = CalDay.today()
        let grid = CalDay.monthGrid(m)
        let current = m.prefix(7) == today.prefix(7)
        return VStack(alignment: .leading, spacing: compact ? 2 : 6) {
            Button { onMonth(m) } label: {
                Text(CalFormat.monthName(m)).font(compact ? .footnote.weight(.bold) : .headline)
                    .foregroundStyle(current ? calendarColor : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(CalFormat.month(m)))
            Grid(horizontalSpacing: 0, verticalSpacing: compact ? 1 : 3) {
                if !compact {
                    GridRow {
                        ForEach(grid.prefix(7), id: \.self) {
                            Text(CalFormat.weekday($0).prefix(1).uppercased()).font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                        }
                    }
                    .accessibilityHidden(true)
                }
                ForEach(0..<6, id: \.self) { r in
                    GridRow {
                        ForEach(grid[(r * 7)..<(r * 7 + 7)], id: \.self) { d in
                            if d.prefix(7) != m.prefix(7) {
                                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                            } else {
                                let n = busy[d] ?? 0, isToday = d == today
                                Text(CalFormat.dayNumber(d))
                                    .font(compact ? .system(size: 9).monospacedDigit() : .caption.monospacedDigit())
                                    .fontWeight(isToday ? .bold : .regular)
                                    .foregroundStyle(isToday ? Color.white : .primary)
                                    .frame(width: compact ? 15 : 22, height: compact ? 15 : 22)
                                    .background(isToday ? calendarColor : calendarColor.opacity(n == 0 ? 0 : min(0.36, 0.08 + 0.07 * Double(n))), in: .circle)
                                    .frame(maxWidth: .infinity)
                                    .contentShape(.rect)
                                    .onTapGesture { if compact { onMonth(m) } else { onDay(d) } }
                                    .accessibilityHidden(compact)
                                    .accessibilityLabel(Text("\(CalFormat.dayHeader(d)), \(n) events"))
                                    .accessibilityAddTraits(.isButton)
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: mini month (sidebar)

struct MiniMonth: View {
    @Environment(AppModel.self) private var model
    @Binding var day: String
    @State private var month: String = CalDay.monthStart(CalDay.today())

    #if os(macOS)
    /// The whole month with its days of work marked (MacKalMesic): today filled, the week of the shown day tinted, a dot
    /// under a day with something on it.
    var body: some View {
        let days = CalDay.monthGrid(month)
        let busy = Set(byDay(occurrences(model.cal, days: days), days: days).filter { !$0.value.isEmpty }.keys)
        let week = Set(CalDay.week(day))
        let today = CalDay.today()
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 2) {
                let title = CalFormat.month(month)
                Text(verbatim: title.prefix(1).uppercased() + title.dropFirst()).font(.system(size: 12.5, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { month = CalDay.addMonths(month, -1) } label: { Image(systemName: "chevron.left").frame(width: 20, height: 18).contentShape(.rect) }
                    .accessibilityLabel(Text("Previous Month"))
                Button { month = CalDay.addMonths(month, 1) } label: { Image(systemName: "chevron.right").frame(width: 20, height: 18).contentShape(.rect) }
                    .accessibilityLabel(Text("Next Month"))
            }
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(.primary)
            .buttonStyle(.plain)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
                // ids of their own, else the first week's numbers share them with the names and are not drawn
                ForEach(0..<7, id: \.self) { i in
                    Text(CalFormat.weekday(days[i]).prefix(2)).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                }
                ForEach(days, id: \.self) { d in
                    let sel = d == day, isToday = d == today
                    Button { day = d; month = CalDay.monthStart(d) } label: {
                        Text(CalFormat.dayNumber(d)).font(.system(size: 11, weight: isToday ? .bold : .regular).monospacedDigit())
                            .foregroundStyle(isToday ? Color.white : d.prefix(7) == month.prefix(7) ? .primary : Color.secondary.opacity(0.7))
                            .frame(width: 22, height: 22)
                            .background(isToday ? calendarColor : sel ? Color.primary.opacity(0.14) : .clear, in: .circle)
                            .overlay(alignment: .bottom) {
                                Circle().fill(!busy.contains(d) ? Color.clear : isToday ? .white : .secondary).frame(width: 3, height: 3).padding(.bottom, 1)
                            }
                            .frame(maxWidth: .infinity)
                            .background(week.contains(d) ? Color.accentColor.opacity(0.10) : .clear)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(CalFormat.dayHeader(d)))
                    .accessibilityAddTraits(sel ? .isSelected : [])
                }
            }
        }
        .onChange(of: day) { month = CalDay.monthStart(day) }
        .onAppear { month = CalDay.monthStart(day) }
    }
    #else
    var body: some View {
        let days = CalDay.monthGrid(month)
        let busy = Set(byDay(occurrences(model.cal, days: days), days: days).filter { !$0.value.isEmpty }.keys)
        VStack(spacing: 6) {
            HStack {
                Text(CalFormat.month(month)).font(.headline)
                Spacer()
                Button { month = CalDay.addMonths(month, -1) } label: { Image(systemName: "chevron.left").frame(width: 32, height: 32) }
                    .accessibilityLabel(Text("Previous Month"))
                Button { month = CalDay.addMonths(month, 1) } label: { Image(systemName: "chevron.right").frame(width: 32, height: 32) }
                    .accessibilityLabel(Text("Next Month"))
            }
            .buttonStyle(.borderless)
            let cols = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
            LazyVGrid(columns: cols, spacing: 2) {
                ForEach(days.prefix(7), id: \.self) { Text(CalFormat.weekday($0).prefix(2)).font(.caption2).foregroundStyle(.secondary) }
                ForEach(days, id: \.self) { d in
                    let sel = d == day, today = d == CalDay.today()
                    Button { day = d } label: {
                        VStack(spacing: 1) {
                            Text(CalFormat.dayNumber(d)).font(.caption.monospacedDigit().weight(today ? .bold : .regular))
                                .foregroundStyle(sel ? Color.white : today ? calendarColor : d.prefix(7) == month.prefix(7) ? .primary : .secondary)
                                .frame(width: 26, height: 26)
                                .background(sel ? (today ? calendarColor : Color.primary) : .clear, in: .circle)
                            Circle().fill(busy.contains(d) ? Color.secondary : .clear).frame(width: 4, height: 4)
                        }
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(CalFormat.dayHeader(d)))
                    .accessibilityAddTraits(sel ? .isSelected : [])
                }
            }
        }
        .onChange(of: day) { month = CalDay.monthStart(day) }
        .onAppear { month = CalDay.monthStart(day) }
    }
    #endif
}
