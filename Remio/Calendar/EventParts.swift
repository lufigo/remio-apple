import RemioCore
import SwiftUI

// What an event shows, the same in its popover, its detail and (the header) its editor (A2MacUdalost, A2IpadUdalost,
// A2IphoneUdalost): the title beside a bar of its colour, how to join and where, then the rest as rows with an icon.

/// The title with the colour's bar and when it is.
struct EventHeader: View {
    let o: Occ

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(o.tint).frame(width: 4).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(o.displayTitle).font(.title3.weight(.bold)).textSelection(.enabled)
                Text(CalFormat.when(o)).font(.subheadline).foregroundStyle(.secondary)
                if let tz = o.startTz, tz != TimeZone.current.identifier, !o.allDay {
                    Text("Time zone: \(tz)").font(.footnote).foregroundStyle(.secondary)
                }
                if o.ev.status == "tentative" { Label("Tentative", systemImage: "questionmark.circle").font(.footnote).foregroundStyle(.secondary) }
                if o.ev.status == "cancelled" { Label("Cancelled", systemImage: "xmark.circle").font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A row with its icon in a column of its own; something at the end (a button, a note) if there is any.
struct EventRow<Trailing: View>: View {
    let icon: String
    let title: String
    var sub: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: title).lineLimit(3)
                if let sub { Text(verbatim: sub).font(.footnote).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
            }
            Spacer(minLength: 4)
            trailing
        }
        .frame(minHeight: platformMac ? 26 : 36)
    }
}

extension EventRow where Trailing == EmptyView {
    init(icon: String, title: String, sub: String? = nil) { self.init(icon: icon, title: title, sub: sub) { EmptyView() } }
}

/// The video call with Join, the place with Maps and the event's own link.
struct EventLinkRows: View {
    let o: Occ

    static func any(_ o: Occ) -> Bool {
        !o.ev.busy && (safeWebURL(o.ev.conferenceUrl) != nil || safeWebURL(o.ev.url) != nil || o.ev.location?.isEmpty == false)
    }

    var body: some View {
        if let join = safeWebURL(o.ev.conferenceUrl) {
            EventRow(icon: "video", title: String(localized: "Video call"), sub: join.absoluteString.replacingOccurrences(of: "https://", with: "")) {
                Link("Join", destination: join).buttonStyle(.borderedProminent).controlSize(.small)
                    .accessibilityLabel(Text("Join Video Call"))
            }
        }
        if let place = o.ev.location, !place.isEmpty {
            EventRow(icon: "mappin.and.ellipse", title: place) {
                if let maps = mapsURL(place) { Link("Maps", destination: maps).buttonStyle(.borderless).accessibilityLabel(Text("Directions in Maps")) }
            }
        }
        if let web = safeWebURL(o.ev.url) {
            EventRow(icon: "link", title: web.host() ?? web.absoluteString) {
                Link("Open", destination: web).buttonStyle(.borderless)
            }
        }
    }
}

/// Calendar, alerts (not mine to set here), travel time, how it repeats, free and private.
struct EventInfoRows: View {
    @Environment(AppModel.self) private var model
    let o: Occ
    /// Off where the user sets their own alerts in rows of their own.
    var alerts = true

    var body: some View {
        // an invited guest sees the calendar of theirs in Show In
        if o.invite == nil {
            EventRow(icon: "calendar", title: o.cal.name) {
                if o.cal.shared { Text("shared").font(.footnote).foregroundStyle(.secondary) }
                CalDot(color: o.cal.tint)
            }
        }
        if !o.ev.busy && !model.cal.canEditOcc(o) && o.invite == nil {
            EventRow(icon: "eye", title: model.cal.calMap[o.master.calendarId]?.readOnly == true ? String(localized: "Read-only calendar") : String(localized: "View only"))
        }
        let list = model.cal.alarmsOf(o.master.id)
        if alerts, !list.isEmpty {
            EventRow(icon: "bell", title: list.map { $0.offsetMin.map { CalFormat.alarm($0, allDay: o.allDay) } ?? $0.at ?? "" }.joined(separator: ", "))
        }
        if let t = o.ev.travelMin, t > 0 { EventRow(icon: "car", title: String(localized: "Travel Time"), sub: CalFormat.duration(t)) }
        if let r = CalFormat.repeatLabel(o.master) { EventRow(icon: "repeat", title: r) }
        if o.ev.transparency == "free" { EventRow(icon: "circle.dashed", title: String(localized: "Free")) }
        if o.ev.isPrivate { EventRow(icon: "lock", title: String(localized: "Private")) }
    }
}

/// An event clicked on the Mac or tapped on the iPad: the whole of it at a glance, Edit and Delete under it. Show
/// Details opens the inspector, with invitations, attendees and tasks.
struct EventPopover: View {
    @Environment(AppModel.self) private var model
    let ref: OccRef
    let handlers: CalHandlers
    @State private var attendees: EventAttendees?

    var body: some View {
        if let o = model.cal.find(id: ref.id, rid: ref.rid) {
            let canEdit = model.cal.canEditOcc(o)
            VStack(alignment: .leading, spacing: 10) {
                EventHeader(o: o)
                ViewThatFits(in: .vertical) {
                    cards(o)
                    ScrollView { cards(o) }
                }
                HStack {
                    if canEdit {
                        Button("Edit", systemImage: "pencil") { handlers.popover.wrappedValue = nil; handlers.edit(o) }
                            .keyboardShortcut("e", modifiers: .command)
                    }
                    Spacer()
                    Button("Show Details") { handlers.popover.wrappedValue = nil; handlers.details(o) }
                        .keyboardShortcut(.defaultAction)
                    if canEdit, model.cal.isMember(o) {
                        Button(role: .destructive) { handlers.popover.wrappedValue = nil; model.deleteOcc(o) } label: { Image(systemName: "trash") }
                            .accessibilityLabel(Text("Delete Event"))
                    }
                }
                .buttonStyle(.bordered)
            }
            .font(.callout)
            .padding(14)
            .frame(width: 330, alignment: .leading)
            .frame(maxHeight: 520)
            .presentationCompactAdaptation(.popover)
            .task(id: o.master.id) {
                guard !o.ev.busy, model.cal.isMember(o) || o.invite != nil else { return }
                do throws(APIError) { attendees = try await model.attendees(of: o) } catch { attendees = nil }
            }
        }
    }

    private func cards(_ o: Occ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if EventLinkRows.any(o) { card { EventLinkRows(o: o) } }
            if let list = attendees?.attendees, !list.isEmpty {
                card {
                    Text("Attendees · \(list.count)").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(list) { a in
                        HStack {
                            Text(verbatim: a.displayName).lineLimit(1)
                            Spacer()
                            ResponseLabel(response: CalResponse.of(a.response)).font(.footnote)
                        }
                        .frame(minHeight: 22)
                    }
                }
            }
            card { EventInfoRows(o: o) }
            if !o.ev.notes.isEmpty, !o.ev.busy {
                card { EventRow(icon: "text.alignleft", title: o.ev.notes) }
            }
        }
    }

    private func card(@ViewBuilder _ rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) { rows() }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 10))
    }
}

/// An attendee's answer: a word and a shape, not colour alone (D-103).
struct ResponseLabel: View {
    let response: CalResponse

    var body: some View {
        switch response {
        case .accepted: Label("Accepted", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .tentative: Label("Maybe", systemImage: "questionmark.circle").foregroundStyle(.secondary)
        case .declined: Label("Declined", systemImage: "xmark.circle").foregroundStyle(.secondary)
        case .needsAction: Label("No answer", systemImage: "clock").foregroundStyle(.secondary)
        }
    }
}
