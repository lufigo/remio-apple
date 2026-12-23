import RemioCore
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// Drawing a new event by dragging, as on the web: the pointer drags at once on the Mac and on iPad, a finger holds
// first. The Mac then asks for the title in a popover at the drawn event, iPhone and iPad open the editor.

/// A new event drawn in a view and not saved yet.
struct CalDraft: Equatable {
    var first: String
    /// The last day it covers.
    var last: String
    /// Minutes of the first and the last day (up to 1440); nil for an all-day event.
    var start: Int?
    var end: Int?
    /// Typed in the Mac's popover before the whole editor was opened.
    var location = ""
    var video = ""

    static func days(_ a: String, _ b: String) -> CalDraft { CalDraft(first: min(a, b), last: max(a, b)) }

    var allDay: Bool { start == nil }
    /// Times as the record stores them; an all-day end is exclusive.
    var walls: (start: String, end: String) {
        guard let start, let end else { return (first, addDays(last, 1)) }
        return (Self.wall(first, start), Self.wall(last, end))
    }

    private static func wall(_ day: String, _ minute: Int) -> String {
        let d = minute >= 1440 ? addDays(day, 1) : day, m = minute % 1440
        return d + String(format: "T%02d:%02d", m / 60, m % 60)
    }

    var label: String {
        if allDay { return first == last ? CalFormat.dayHeader(first) : "\(CalFormat.shortDay(first)) – \(CalFormat.shortDay(last))" }
        let a = instantOf(walls.start, nil), b = instantOf(walls.end, nil)
        if first == last { return "\(CalFormat.dayHeader(first)), \(CalFormat.time(a)) – \(CalFormat.time(b))" }
        return "\(CalFormat.shortDay(first)) \(CalFormat.time(a)) – \(CalFormat.shortDay(last)) \(CalFormat.time(b))"
    }
}

extension View {
    /// A drag over an empty place, in the coordinates of `space`: where it began and where it is. `ended` once it is let go.
    @ViewBuilder func calSweep(space: String, changed: @escaping (CGPoint, CGPoint) -> Void, ended: @escaping () -> Void) -> some View {
        #if os(macOS)
        gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named(space))
            .onChanged { changed($0.startLocation, $0.location) }
            .onEnded { _ in ended() })
        #else
        gesture(SweepGesture(space: space, pointer: false, changed: changed, ended: ended))
            .gesture(SweepGesture(space: space, pointer: true, changed: changed, ended: ended))
        #endif
    }

    /// The Mac's popover of a drawn event, on the block or cell that `anchor` picks.
    @ViewBuilder func draftPopover(_ handlers: CalHandlers, anchor: Bool) -> some View {
        #if os(macOS)
        popover(isPresented: Binding(get: { anchor && handlers.draft.wrappedValue != nil },
                                     set: { if !$0, anchor { handlers.draft.wrappedValue = nil } }), arrowEdge: .trailing) {
            if let d = handlers.draft.wrappedValue { QuickEventPopover(draft: d, handlers: handlers) }
        }
        #else
        self
        #endif
    }
}

#if os(iOS)
/// A long press and then a drag, which leaves scrolling alone; with a mouse or trackpad the drag starts at once.
private struct SweepGesture: UIGestureRecognizerRepresentable {
    let space: String
    let pointer: Bool
    let changed: (CGPoint, CGPoint) -> Void
    let ended: () -> Void

    final class Coordinator { var start = CGPoint.zero }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIGestureRecognizer {
        let touch = NSNumber(value: (pointer ? UITouch.TouchType.indirectPointer : .direct).rawValue)
        if pointer {
            let g = UIPanGestureRecognizer()
            g.allowedTouchTypes = [touch]
            return g
        }
        let g = UILongPressGestureRecognizer()
        g.minimumPressDuration = 0.35
        g.allowedTouchTypes = [touch]
        return g
    }

    func handleUIGestureRecognizerAction(_ g: UIGestureRecognizer, context: Context) {
        let p = context.converter.location(in: .named(space))
        switch g.state {
        case .began:
            // a pan begins a few points after the press: count from where it went down
            let t = (g as? UIPanGestureRecognizer)?.translation(in: g.view) ?? .zero
            context.coordinator.start = CGPoint(x: p.x - t.x, y: p.y - t.y)
            if !pointer { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
            changed(context.coordinator.start, p)
        case .changed: changed(context.coordinator.start, p)
        case .ended: ended()
        case .cancelled, .failed: ended()
        default: break
        }
    }
}
#endif

/// Title, time, calendar and Add at the drawn event (A2MacNova); More Options opens the whole editor.
struct QuickEventPopover: View {
    #if os(macOS)
    @Environment(AppModel.self) private var model
    let draft: CalDraft
    let handlers: CalHandlers
    @State private var title = ""
    @State private var calendarId = ""
    @State private var placing = false
    @FocusState private var focused: Bool

    private var calendar: CalendarT? { model.cal.calMap[calendarId] }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            EKTitle(title: $title, color: calendar?.tint ?? EK.accent, focused: $focused)
                .onSubmit { add() }
                .padding(.bottom, 4)
            EKGroup {
                EKRow {
                    Image(systemName: "clock").foregroundStyle(EK.muted).accessibilityHidden(true)
                    Text(verbatim: draft.allDay ? draft.label : days)
                    Spacer(minLength: 8)
                    if !draft.allDay {
                        EKChip(date: time(start: true), time: true, label: "Starts")
                        EKChip(date: time(start: false), time: true, label: "Ends")
                    }
                }
                EKValueRow(label: "Calendar") {
                    EKPopUp(value: calendar?.name ?? "", dot: calendar?.tint, label: "Calendar") {
                        Picker("Calendar", selection: $calendarId) {
                            ForEach(model.cal.writable) { c in Text(c.name).tag(c.id) }
                        }
                        .pickerStyle(.inline).labelsHidden()
                    }
                }
                if placing {
                    EKFieldRow(label: "Location", text: field(\.location), prompt: "Add Location")
                    EKFieldRow(label: "Video Call", text: field(\.video), prompt: "Paste Link")
                } else {
                    Button { placing = true } label: { EKRow { EKActionLabel(icon: "mappin", title: "Add Location or Video Call") } }
                        .buttonStyle(.plain)
                }
            }
            HStack {
                Button("More Options") {
                    let d = handlers.draft.wrappedValue ?? draft
                    handlers.draft.wrappedValue = nil
                    handlers.more(d, title, calendarId)
                }
                .buttonStyle(EKButtonStyle())
                Spacer()
                Button("Add") { add() }.buttonStyle(EKButtonStyle(primary: true)).keyboardShortcut(.defaultAction).disabled(calendarId.isEmpty)
            }
            .padding(.top, 4)
        }
        .font(.system(size: NSFont.systemFontSize))
        .foregroundStyle(EK.ink)
        .padding(14)
        .frame(width: 310)
        .background(EK.ground)
        .onAppear {
            calendarId = model.cal.calendar(preferred: model.me?.prefs?.defaultCalendarId)?.id ?? ""
            placing = !draft.location.isEmpty || !draft.video.isEmpty
            focused = true
        }
    }

    private var days: String {
        draft.first == draft.last ? CalFormat.shortDay(draft.first) : "\(CalFormat.shortDay(draft.first)) – \(CalFormat.shortDay(draft.last))"
    }

    private func field(_ key: WritableKeyPath<CalDraft, String>) -> Binding<String> {
        Binding { handlers.draft.wrappedValue?[keyPath: key] ?? draft[keyPath: key] } set: { handlers.draft.wrappedValue?[keyPath: key] = $0 }
    }

    /// The drawn start or end as a time of its day; a change moves the block in the grid.
    private func time(start: Bool) -> Binding<Date> {
        let day = start ? draft.first : draft.last
        return Binding {
            CalDay.date(day).addingTimeInterval(TimeInterval(((start ? draft.start : draft.end) ?? 0) * 60))
        } set: { new in
            let c = Calendar.current.dateComponents([.hour, .minute], from: new)
            let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            var d = draft
            if start {
                d.start = m
                // the end stays after the start
                if d.first == d.last, (d.end ?? 0) <= m { d.end = min(1440, m + 60) }
            } else {
                d.end = d.first == d.last ? max(m, (d.start ?? 0) + 5) : m
            }
            handlers.draft.wrappedValue = d
        }
    }

    private func add() {
        guard !calendarId.isEmpty else { return }
        let d = handlers.draft.wrappedValue ?? draft
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines), w = d.walls
        var fields = newEventFields(title: name, start: w.start, end: w.end, allDay: d.allDay)
        for (key, value) in [("location", d.location), ("conference_url", d.video)] {
            let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !v.isEmpty { fields[key] = .string(key == "conference_url" && !v.contains("://") ? "https://" + v : v) }
        }
        let id = model.createEvent(calendarId: calendarId, fields: fields)
        handlers.draft.wrappedValue = nil
        // without a title the event opens, so it can be named (as on the web)
        if name.isEmpty { model.awaitedEvent = id; model.eventToOpen = EventTarget(id: id, rid: nil) }
    }
    #else
    let draft: CalDraft
    let handlers: CalHandlers
    var body: some View { EmptyView() }
    #endif
}
