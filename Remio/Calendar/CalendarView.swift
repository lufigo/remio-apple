import RemioCore
import SwiftUI
import UniformTypeIdentifiers

/// The calendar module (D-089, D-099). iPhone: agenda, day and month in one stack, the event pushed over it
/// (IphoneKalAgenda, IphoneKalDen). iPad and Mac: the mini month and calendars beside week, day, month or agenda, the
/// event in an inspector (IpadKalTyden, MacKalTyden).
struct CalendarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @SceneStorage("cal.tab") private var tab = CalTab.week
    @State private var day = CalDay.today()
    @State private var selection: OccRef?
    @State private var newEvent: NewEvent?
    /// Drawn by dragging and waiting in the Mac's popover.
    @State private var draft: CalDraft?
    @State private var calendars = false
    @State private var page = CalPage.calendar
    @State private var calendarSheet: CalendarSheet?
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var query = ""
    @FocusState private var searching: Bool
    /// The Mac's popover of a clicked event (MacKalPopover).
    @State private var popover: OccRef?
    /// Being edited: in the inspector on the Mac, in a sheet on the iPad.
    @State private var editing: OccRef?
    @State private var editSheet: Occ?
    @State private var notice: String?
    @State private var noticeTask: Task<Void, Never>?
    @State private var picking = false
    @State private var icsFile: IcsFile?
    @State private var dropTargeted = false

    struct NewEvent: Identifiable {
        let id = UUID()
        let day: String
        let minute: Int?
        var draft: CalDraft?
        var title = ""
        var calendarId: String?
    }

    private var compact: Bool { sizeClass == .compact }
    private var shownTab: CalTab { tab }

    var body: some View {
        Group {
            if compact { stack } else { split }
        }
        .overlay(alignment: .bottom) { UndoBar() }
        .overlay(alignment: .top) { noticeView }
        .sheet(item: $newEvent) { n in
            EventEditView(mode: n.draft.map { .draft($0, title: n.title, calendarId: n.calendarId) } ?? .new(day: n.day, minute: n.minute, calendarId: nil))
        }
        .sheet(item: $editSheet) { o in EventEditView(mode: .edit(o)) }
        .onChange(of: selection) { if editing != selection { editing = nil } }
        .sheet(item: $icsFile) { f in ImportIcsView(file: f).macSheet(width: 480, height: 560) }
        .fileImporter(isPresented: $picking, allowedContentTypes: IcsFile.types) { result in
            guard case .success(let url) = result else { return }
            open(url)
        }
        .onChange(of: model.cal.events.count) {
            openRequested()
            // a deleted or moved event closes its detail
            if let s = selection, model.cal.find(id: s.id, rid: s.rid) == nil { selection = nil }
            if let p = popover, model.cal.find(id: p.id, rid: p.rid) == nil { popover = nil }
        }
        .onChange(of: model.eventToOpen) { openRequested() }
        .onChange(of: model.calendarNotice) { _, text in
            if let text { model.calendarNotice = nil; show(text) }
        }
        .onChange(of: day) { draft = nil; selectInDay() }
        .onChange(of: tab) { old, _ in
            draft = nil
            if platformMac && old == .day { selection = nil }
            selectInDay()
        }
        .onChange(of: model.cal.events.isEmpty) { selectInDay() }
        .onAppear { selectInDay(); openRequested() }
        // the view chosen in the settings, here or on the web (D-089)
        .onChange(of: model.me?.prefs?.calendarView, initial: true) { _, view in
            guard let view, view != model.appliedCalendarView, let chosen = CalTab(rawValue: view) else { return }
            model.appliedCalendarView = view
            tab = chosen
        }
        .focusedSceneValue(\.calActions, actions)
        .focusedSceneValue(\.searchPlace, .calendar)
        // a change of a series from dragging or the keyboard waits for this (D-103: the narrowest first)
        .confirmationDialog("This is a repeating event.", isPresented: Binding(get: { model.seriesAsk != nil }, set: { if !$0 { model.answerSeries(nil) } }),
                            titleVisibility: .visible, presenting: model.seriesAsk) { a in
            if a.delete {
                Button("Delete This Event Only", role: .destructive) { model.answerSeries(.this) }
                Button("Delete All Future Events", role: .destructive) { model.answerSeries(.following) }
                Button("Delete All Events", role: .destructive) { model.answerSeries(.all) }
            } else {
                Button("Save for This Event Only") { model.answerSeries(.this) }
                Button("Save for Future Events") { model.answerSeries(.following) }
                Button("Save for All Events") { model.answerSeries(.all) }
            }
            Button("Cancel", role: .cancel) { model.answerSeries(nil) }
        }
    }

    // MARK: what the views do

    private var handlers: CalHandlers {
        CalHandlers(
            pick: { o in
                // an invitation is answered in the full detail; on the iPhone there is only that
                if compact || (platformMac && shownTab == .day) || (!platformMac && o.invite != nil) { selection = OccRef(o) } else { popover = OccRef(o) }
            },
            details: { o in popover = nil; editing = nil; selection = OccRef(o) },
            edit: { o in
                popover = nil
                if platformMac { selection = OccRef(o); editing = OccRef(o) } else { editSheet = o }
            },
            openTask: { t in model.module = .tasks; model.taskToOpen = t.id },
            notice: { show($0) },
            selected: selection,
            popover: $popover,
            draft: $draft,
            create: { d in
                guard model.cal.defaultCalendar != nil else { show(String(localized: "You can’t change events in this calendar.")); return }
                #if os(macOS)
                popover = nil
                draft = d
                #else
                newEvent = NewEvent(day: d.first, minute: d.start, draft: d)
                #endif
            },
            more: { d, title, calendarId in
                newEvent = NewEvent(day: d.first, minute: d.start, draft: d, title: title, calendarId: calendarId)
            })
    }

    private var actions: CalActions {
        CalActions(
            newEvent: model.cal.defaultCalendar == nil ? nil : { newEvent = NewEvent(day: day, minute: nil) },
            today: { day = CalDay.today() },
            step: { step(by: $0) },
            show: { t in tab = t },
            tab: shownTab,
            importIcs: { picking = true },
            find: {
                #if os(macOS)
                searching = true
                #else
                model.search = SearchRequest(place: .calendar)
                #endif
            })
    }

    /// A short message at the top that goes by itself: a refused move, a file that is not a calendar.
    @ViewBuilder private var noticeView: some View {
        if let notice {
            Label(notice, systemImage: "exclamationmark.circle")
                .font(.callout)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(.regularMaterial, in: .capsule)
                .padding(.top, 8)
                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                .accessibilityAddTraits(.isStaticText)
        }
    }

    private func show(_ text: String) {
        noticeTask?.cancel()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { notice = text }
        AccessibilityNotification.Announcement(text).post()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeIn(duration: 0.2)) { notice = nil }
        }
    }

    /// A reminder tapped or a search result: the occurrence's day and its detail. A series without a recurrence
    /// opens its next occurrence from today.
    private func openRequested() {
        guard let target = model.eventToOpen else { return }
        if target.id == model.awaitedEvent {
            if !model.cal.events.contains(where: { $0.id == target.id }) { return }
            model.awaitedEvent = nil
        }
        model.eventToOpen = nil
        query = ""
        page = .calendar
        calendars = false
        var o = target.rid == nil ? nil : model.cal.find(id: target.id, rid: target.rid)
        if o == nil {
            let today = CalDay.today()
            let ahead = occurrences(model.cal, days: (0..<366).map { addDays(today, $0) }).filter { $0.master.id == target.id }
            o = ahead.first ?? model.cal.find(id: target.id, rid: nil)
        }
        guard let o else { show(String(localized: "The event is no longer in the calendar.")); return }
        day = daysOf(o).0
        if tab == .agenda && compact { tab = .day }
        popover = nil
        selection = OccRef(o)
    }

    /// The Mac's day view opens with the next event of the day in the panel (A2MacDen).
    private func selectInDay() {
        guard platformMac, shownTab == .day else { return }
        let all = occurrences(model.cal, days: [day])
        let timed = all.filter { !$0.allDay }.sorted { $0.startAt < $1.startAt }
        selection = (timed.first { $0.endAt > Date() } ?? timed.first ?? all.first).map(OccRef.init)
    }

    private func open(_ url: URL) {
        guard let f = IcsFile.read(url) else { show(String(localized: "The file could not be read.")); return }
        icsFile = f
    }

    // MARK: iPhone

    private var stack: some View {
        NavigationStack {
            searchOr(content)
                .safeAreaInset(edge: .top, spacing: 0) {
                    Picker("View", selection: $tab) {
                        ForEach(CalTab.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal).padding(.vertical, 8)
                    .background(.bar)
                }
                .appSwitcher(title: nil)
                .navigationTitle(Text(title))
                .titleMode(.inline)
                .toolbar { toolbar }
                .navigationDestination(item: $selection) { EventDetailView(ref: $0) }
                .sheet(isPresented: $calendars) {
                    NavigationStack {
                        List { CalendarsList(sheet: $calendarSheet); InvitationsSection(); SchedulingSection(); TaskLayerSection() }
                            .groupedList()
                            .environment(\.defaultMinListRowHeight, touchTarget)
                            .calendarSheets($calendarSheet)
                            .navigationTitle(Text("Calendars"))
                            .titleMode(.inline)
                            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { calendars = false } } }
                    }
                    .presentationDetents([.medium, .large])
                }
        }
    }

    // MARK: iPad and Mac

    private var split: some View {
        NavigationSplitView(columnVisibility: $columns) {
            List {
                CalPageRows(page: $page)
                Section { MiniMonth(day: Binding(get: { day }, set: { day = $0; page = .calendar })).padding(.vertical, 4) }
                CalendarsList(sheet: $calendarSheet)
                InvitationsSection(current: selection?.id)
                TaskLayerSection()
            }
            .calendarSheets($calendarSheet)
            .appSwitcher(title: nil)
            #if os(iOS)
            .environment(\.defaultMinListRowHeight, touchTarget)
            .toolbar {
                // at the trailing end, where Tasks and Notes have it
                if #available(iOS 26, *) { ToolbarSpacer(.flexible, placement: .bottomBar) }
                ToolbarItem(placement: .bottomBar) { SettingsButton() }
            }
            #endif
            #if os(macOS)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                SyncStatusLabel(state: model.syncState, pending: model.summary.pending).font(.system(size: 11.5))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(.bar) // the list scrolls under it
            }
            #endif
            .navigationSplitViewColumnWidth(min: 240, ideal: 280, max: 340)
        } detail: {
            switch page {
            case .calendar: calendarDetail
            case .bookings:
                NavigationStack {
                    BookingsView { id in page = .calendar; model.eventToOpen = EventTarget(id: id, rid: nil) }
                }
            case .freeTime: NavigationStack { FreeTimeView() }
            }
        }
    }

    private var calendarDetail: some View {
            searchOr(content)
                .dropDestination(for: URL.self) { urls, _ in
                    guard let url = urls.first(where: { $0.pathExtension.lowercased() == "ics" }) else { return false }
                    open(url)
                    return true
                } isTargeted: { dropTargeted = $0 }
                .overlay {
                    if dropTargeted {
                        RoundedRectangle(cornerRadius: 12).strokeBorder(calendarColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                            .overlay { Label("Drop to Import Events", systemImage: "square.and.arrow.down").padding(12).background(.regularMaterial, in: .capsule) }
                            .padding(8).allowsHitTesting(false)
                    }
                }
                .navigationTitle(Text(title))
                .toolbar { toolbar }
                #if os(macOS)
                // the heading is drawn by the toolbar, the month bold and the year light (A2Mac*)
                .toolbar(removing: .title)
                .searchable(text: $query, placement: .toolbar, prompt: Text("Search Events"))
                .searchFocused($searching)
                #endif
                .inspector(isPresented: Binding(get: { selection != nil }, set: { if !$0 { selection = nil } })) {
                    if let s = selection {
                        NavigationStack {
                            if editing == s, let o = model.cal.find(id: s.id, rid: s.rid) {
                                EventEditView(mode: .edit(o)) { editing = nil }
                            } else {
                                EventDetailView(ref: s, onClose: { selection = nil }, onEdit: platformMac ? { editing = s } : nil, heading: shownTab != .day)
                            }
                        }
                        .id(editing)
                        .inspectorColumnWidth(min: 300, ideal: 340, max: 420)
                    }
                }
    }

    // MARK: shared

    @ViewBuilder private var content: some View {
        if model.cal.calendars.isEmpty {
            ContentUnavailableView("No Calendars", systemImage: "calendar",
                                   description: Text("Calendars appear here after the first sync."))
        } else {
            switch shownTab {
            case .agenda:
                CalAgendaView(day: day, handlers: handlers)
            case .day:
                VStack(spacing: 0) {
                    if compact { weekStrip }
                    TimeGridView(days: [day], handlers: handlers, onNew: { newEvent = NewEvent(day: $0, minute: $1) }, compact: compact)
                        .gesture(swipe { step(by: $0) })
                }
            case .week:
                TimeGridView(days: CalDay.week(day), handlers: handlers, onNew: { newEvent = NewEvent(day: $0, minute: $1) },
                             onDay: { day = $0; tab = .day }, compact: compact)
                    .gesture(swipe { step(by: $0) })
            case .month:
                MonthGridView(month: day, handlers: handlers, onDay: { d in
                    // a click or tap on a day offers a new event there; the Mac keeps `day` (a change would drop the draft)
                    if !platformMac { day = d }
                    handlers.create(.days(d, d))
                }, compact: compact)
                .gesture(swipe { step(by: $0) })
            case .year:
                YearGridView(year: day, compact: compact, onMonth: { day = $0; tab = .month }, onDay: { day = $0; tab = .day })
                    .gesture(swipe { step(by: $0) })
            }
        }
    }

    /// The search results in place of the view while there is a query (D-095): upcoming first. The ZStack stays the same
    /// view while what is inside changes: with the switch right under the toolbar, SwiftUI rebuilt the whole toolbar on
    /// every change of view and the app stood still for about 150 ms.
    private func searchOr(_ view: some View) -> some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        return ZStack {
            if q.isEmpty {
                view.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                CalSearchResults(query: q) { hit in model.eventToOpen = EventTarget(id: hit.id, rid: nil) }
            }
        }
    }

    /// iPhone's week above the day (IphoneKalDen): a tap picks the day.
    private var weekStrip: some View {
        HStack(spacing: 0) {
            ForEach(CalDay.week(day), id: \.self) { d in
                let sel = d == day, today = d == CalDay.today()
                Button { day = d } label: {
                    VStack(spacing: 2) {
                        Text(CalFormat.weekday(d)).font(.caption2).foregroundStyle(.secondary)
                        Text(CalFormat.dayNumber(d)).font(.callout.weight(sel || today ? .semibold : .regular).monospacedDigit())
                            .foregroundStyle(sel ? Color.white : today ? calendarColor : .primary)
                            .frame(width: 32, height: 32)
                            .background(sel ? (today ? calendarColor : Color.primary) : .clear, in: .circle)
                    }
                    .frame(maxWidth: .infinity, minHeight: touchTarget)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(CalFormat.dayHeader(d)))
                .accessibilityAddTraits(sel ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8).padding(.bottom, 4)
    }

    private var title: String {
        switch shownTab {
        case .agenda, .month: CalFormat.month(day)
        case .day: compact ? CalFormat.month(day) : CalFormat.dayHeader(day)
        case .week: CalFormat.month(CalDay.week(day)[0])
        case .year: CalFormat.year(day)
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        #if os(macOS)
        // the month is a plain heading, without the glass macOS 26 puts under toolbar items
        if #available(macOS 26, *) {
            ToolbarItem(placement: .navigation) { macHeading }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .navigation) { macHeading }
        }
        #endif
        if !compact {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $tab) {
                    ForEach(CalTab.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            ToolbarItem(placement: .trailingBar) {
                ControlGroup {
                    Button { step(by: -1) } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel(Text("Previous"))
                    Button("Today") { day = CalDay.today() }
                    Button { step(by: 1) } label: { Image(systemName: "chevron.right") }
                        .accessibilityLabel(Text("Next"))
                }
                .controlGroupStyle(.navigation)
            }
            if #available(iOS 26, macOS 26, *) { ToolbarSpacer(.fixed, placement: .trailingBar) }
        } else {
            // iPhone: Today, the calendars and search along the bottom (A2IphoneDen)
            ToolbarItem(placement: .bottom) {
                Button("Today") { day = CalDay.today() }
            }
            if #available(iOS 26, macOS 26, *) { ToolbarSpacer(.flexible, placement: .bottom) }
            ToolbarItem(placement: .bottom) {
                Button { calendars = true } label: { Image(systemName: "calendar") }.accessibilityLabel(Text("Calendars"))
            }
            if #available(iOS 26, macOS 26, *) { ToolbarSpacer(.flexible, placement: .bottom) }
        }
        #if os(iOS)
        ToolbarItem(placement: compact ? .bottom : .trailingBar) { SearchButton(place: .calendar) }
        if compact { ToolbarItem(placement: .trailingBar) { SettingsButton() } }
        #endif
        ToolbarItem(placement: .trailingBar) {
            Button { newEvent = NewEvent(day: day, minute: nil) } label: { Image(systemName: "plus") }
                .accessibilityLabel(Text("New Event"))
                .disabled(model.cal.defaultCalendar == nil)
        }
        // on the Mac the import is in the menu bar
        #if os(iOS)
        ToolbarItem(placement: .trailingBar) {
            Menu {
                Button("Import a .ics File…", systemImage: "square.and.arrow.down") { picking = true }
            } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel(Text("More"))
        }
        #endif
    }

    #if os(macOS)
    private var macHeading: some View {
        let strong: String, light: String
        switch shownTab {
        case .day:
            // "Wednesday 23. December": the month in the light part
            let d = CalDay.date(day)
            let month = d.formatted(.dateTime.day().month(.wide)).split(separator: " ").last.map(String.init) ?? ""
            strong = CalFormat.dayHeader(day).replacingOccurrences(of: month, with: "").trimmingCharacters(in: .whitespaces)
            light = month
        case .year:
            strong = CalFormat.year(day); light = ""
        default:
            let first = shownTab == .week ? CalDay.week(day)[0] : day
            strong = CalFormat.monthName(first); light = CalFormat.year(first)
        }
        let head = strong.prefix(1).uppercased() + strong.dropFirst()
        return (Text(verbatim: head).fontWeight(.bold) + Text(verbatim: light.isEmpty ? "" : " " + light).foregroundStyle(.secondary))
            .font(.system(size: 17))
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 6)
            .accessibilityAddTraits(.isHeader)
    }
    #endif

    /// Back or ahead by one unit of the view: a day, a week or a month (without animation from the keyboard, D-102).
    private func step(by n: Int) {
        switch shownTab {
        case .agenda, .day: day = addDays(day, n)
        case .week: day = addDays(day, 7 * n)
        case .month: day = CalDay.addMonths(day, n)
        case .year: day = CalDay.addMonths(day, 12 * n)
        }
    }

    /// A horizontal swipe pages the view; vertical scrolling stays with the grid.
    private func swipe(_ go: @escaping (Int) -> Void) -> some Gesture {
        DragGesture(minimumDistance: 30).onEnded { v in
            // on the Mac a drag draws an event; the arrows and ⌘← ⌘→ page
            guard !platformMac else { return }
            guard abs(v.translation.width) > 80, abs(v.translation.width) > abs(v.translation.height) * 2 else { return }
            if reduceMotion { go(v.translation.width < 0 ? 1 : -1) } else {
                withAnimation(.spring(duration: 0.3, bounce: 0.1)) { go(v.translation.width < 0 ? 1 : -1) }
            }
        }
    }
}
