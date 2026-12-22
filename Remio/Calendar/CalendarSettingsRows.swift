import RemioCore
import SwiftUI

/// The calendar's preferences, the same two as in the web settings: the view it opens in and the calendar of a new event.
struct CalendarSettingsRows: View {
    @Environment(AppModel.self) private var model
    let me: Me
    /// What to do when the server did not take the change.
    var failed: () -> Void

    private var writable: [CalendarT] { model.cal.calendars.filter { model.cal.canEdit($0.id) } }

    var body: some View {
        let prefs = (model.me ?? me).prefs
        Picker("Default View", selection: Binding { prefs?.calendarView ?? CalTab.week.rawValue } set: { v in
            save { try await model.updateMe(calendarView: v) }
        }) {
            ForEach(CalTab.allCases) { Text($0.title).tag($0.rawValue) }
        }
        Picker("Default calendar for new events", selection: Binding {
            writable.first { $0.id == prefs?.defaultCalendarId }?.id ?? ""
        } set: { id in
            save { try await model.updateMe(defaultCalendarId: .some(id.isEmpty ? nil : id)) }
        }) {
            Text("First writable one").tag("")
            ForEach(writable) { Text(verbatim: $0.name).tag($0.id) }
        }
    }

    private func save(_ work: @escaping () async throws -> Void) {
        Task { do { try await work() } catch { failed() } }
    }
}
