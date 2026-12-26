import RemioCore
import SwiftUI

/// The calendars (IphoneKalKalendare, the iPad and Mac sidebar): a tick shows or hides one for this user, the owner
/// edits and deletes (to the trash, with Undo, D-042).
struct CalendarsList: View {
    @Environment(AppModel.self) private var model
    /// Shown by `calendarSheets` on the List this section is in.
    @Binding var sheet: CalendarSheet?

    var body: some View {
        Section {
            ForEach(model.cal.calendars) { c in
                HStack(spacing: platformMac ? 6 : 12) {
                    Button { model.setHidden(c, !c.hidden) } label: {
                        // a square tick on the Mac (A2Mac*), round on touch
                        Image(systemName: platformMac ? (c.hidden ? "square" : "checkmark.square.fill") : (c.hidden ? "circle" : "checkmark.circle.fill"))
                            .font(platformMac ? .system(size: 15) : .title3).foregroundStyle(c.tint)
                            .frame(minWidth: touchTarget, minHeight: touchTarget)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(c.name))
                    .accessibilityValue(Text(c.hidden ? "Hidden" : "Shown"))
                    .accessibilityHint(Text("Shows or hides the calendar"))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(c.name).lineLimit(1)
                        if c.shared || c.role != .owner {
                            Text(roleText(c)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if let e = c.syncError {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                            .accessibilityLabel(Text("Sync failed: \(calSourceMessage(e))"))
                            .help(Text("Sync failed"))
                    }
                    if let k = CalKind(c.kind) {
                        Image(systemName: k.symbol).foregroundStyle(.secondary).accessibilityLabel(Text(k.label)).help(Text(k.label))
                    }
                    if c.shared { Image(systemName: "person.2").foregroundStyle(.secondary).accessibilityLabel(Text("Shared")) }
                }
                .denseRow()
                .contextMenu {
                    Button(c.role == .owner ? "Sharing and Settings…" : "Calendar Settings…", systemImage: c.role == .owner ? "person.badge.plus" : "gearshape") { sheet = .sharing(c) }
                    if c.role == .owner {
                        Button("Delete Calendar", systemImage: "trash", role: .destructive) { model.deleteCalendar(c) }
                    }
                }
                .swipeActions(edge: .trailing) {
                    if c.role == .owner {
                        Button("Delete", systemImage: "trash", role: .destructive) { model.deleteCalendar(c) }
                    }
                    Button(c.role == .owner ? "Share" : "Settings", systemImage: c.role == .owner ? "person.badge.plus" : "gearshape") { sheet = .sharing(c) }.tint(.blue)
                }
            }
            Button { sheet = .add } label: {
                Label("Add Calendar", systemImage: "plus").frame(maxWidth: .infinity, minHeight: touchTarget, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .denseRow()
        } header: {
            Text("Calendars")
        }
    }

    private func roleText(_ c: CalendarT) -> LocalizedStringResource {
        switch c.role {
        case .owner: "Shared by you"
        case .write: "Can edit"
        case .read: "View only"
        case .busy: "Busy times only"
        }
    }
}

/// The sheets of the calendars list.
enum CalendarSheet: Identifiable {
    case add, sharing(CalendarT)
    var id: String {
        switch self {
        case .add: "add"
        case .sharing(let c): "share \(c.id)"
        }
    }
}

extension View {
    func calendarSheets(_ sheet: Binding<CalendarSheet?>) -> some View { modifier(CalendarSheets(sheet: sheet)) }
}

private struct CalendarSheets: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var sheet: CalendarSheet?

    func body(content: Content) -> some View {
        content.sheet(item: $sheet) { s in
            switch s {
            case .add:
                AddCalendarView { id in
                    // the new calendar's settings: where it comes from, how often it refreshes
                    Task { try? await Task.sleep(for: .milliseconds(400)); if let c = model.cal.calMap[id] { sheet = .sharing(c) } }
                }
            case .sharing(let c): CalendarShareView(calendarId: c.id)
            }
        }
    }
}

/// Where a calendar's events come from, when not from remio itself (D-093, D-104).
enum CalKind {
    case subscription, holidays, caldav
    init?(_ kind: String) {
        switch kind {
        case "subscription": self = .subscription
        case "holidays": self = .holidays
        case "caldav": self = .caldav
        default: return nil
        }
    }
    var symbol: String {
        switch self {
        case .subscription: "dot.radiowaves.up.forward"
        case .holidays: "globe"
        case .caldav: "server.rack"
        }
    }
    var label: LocalizedStringResource {
        switch self {
        case .subscription: "Subscribed address"
        case .holidays: "Holidays"
        case .caldav: "CalDAV account"
        }
    }
}

/// Invitations still waiting for an answer (D-091), soonest first; one opens the event, where the answer is.
struct InvitationsSection: View {
    @Environment(AppModel.self) private var model
    /// The event open beside the calendar: the Mac's sidebar marks its invitation.
    var current: String?

    var body: some View {
        let pending = model.cal.pendingInvites
        if !pending.isEmpty {
            Section("Invitations") {
                ForEach(pending, id: \.invite.id) { p in
                    Button { model.eventToOpen = EventTarget(id: p.invite.eventId, rid: nil) } label: {
                        VStack(alignment: .leading, spacing: platformMac ? 0 : 2) {
                            Text(p.event.title.isEmpty ? String(localized: "New Event") : p.event.title)
                                .fontWeight(platformMac ? .medium : nil).foregroundStyle(.primary).lineLimit(1)
                            Text(when(p.event)).font(platformMac ? .system(size: 11) : .caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: touchTarget, alignment: .leading)
                        #if os(macOS)
                        .padding(.vertical, 4)
                        .background {
                            // reaches past the text, so that it stays in line with the calendars above
                            if p.invite.eventId == current {
                                RoundedRectangle(cornerRadius: 7).fill(Color(.sRGB, red: 118 / 255, green: 118 / 255, blue: 128 / 255, opacity: 0.2))
                                    .padding(.horizontal, -8)
                            }
                        }
                        #endif
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .denseRow()
                    .accessibilityHint(Text("Opens the event to answer"))
                    .accessibilityAddTraits(platformMac && p.invite.eventId == current ? .isSelected : [])
                }
            }
        }
    }

    private func when(_ e: EventT) -> String {
        guard !e.start.isEmpty else { return "" }
        if isAllDay(e.start) { return CalFormat.dayHeader(e.start) }
        return "\(CalFormat.dayHeader(String(e.start.prefix(10)))), \(CalFormat.time(instantOf(e.start, e.startTz)))"
    }
}
