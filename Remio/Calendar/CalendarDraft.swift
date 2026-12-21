import RemioCore
import SwiftUI
#if os(iOS)
import UIKit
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

/// Title, calendar and Add, at the drawn event (WebKalNova); More Options opens the whole editor.
struct QuickEventPopover: View {
    @Environment(AppModel.self) private var model
    let draft: CalDraft
    let handlers: CalHandlers
    @State private var title = ""
    @State private var calendarId = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("New Event", text: $title)
                .textFieldStyle(.plain).font(.headline)
                .focused($focused)
                .onSubmit { add() }
            Text(draft.label).font(.callout).foregroundStyle(.secondary)
            Picker("Calendar", selection: $calendarId) {
                ForEach(model.cal.writable) { c in
                    HStack { CalDot(color: c.tint); Text(c.name) }.tag(c.id)
                }
            }
            HStack {
                Button("More Options") { handlers.draft.wrappedValue = nil; handlers.more(draft, title, calendarId) }
                Spacer()
                Button("Add") { add() }.keyboardShortcut(.defaultAction).disabled(calendarId.isEmpty)
            }
        }
        .padding(14)
        .frame(width: 300)
        .onAppear {
            calendarId = model.cal.calendar(preferred: model.me?.prefs?.defaultCalendarId)?.id ?? ""
            focused = true
        }
    }

    private func add() {
        guard !calendarId.isEmpty else { return }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines), w = draft.walls
        let id = model.createEvent(calendarId: calendarId, fields: newEventFields(title: name, start: w.start, end: w.end, allDay: draft.allDay))
        handlers.draft.wrappedValue = nil
        // without a title the event opens, so it can be named (as on the web)
        if name.isEmpty { model.awaitedEvent = id; model.eventToOpen = EventTarget(id: id, rid: nil) }
    }
}
