import Foundation

// The rules of the global search (D-111), the same as the web's `GlobalSearch.svelte` and `highlight.ts`.

/// Every word of the query begins some word of the text, ignoring case and accents.
public enum WordMatch {
    /// Lower case without diacritics, one character out per character in, so that positions carry over to the
    /// original; nil when a character would change length.
    static func fold(_ s: String) -> [Character]? {
        var out: [Character] = []
        out.reserveCapacity(s.count)
        for ch in s {
            let f = String(ch).decomposedStringWithCanonicalMapping.unicodeScalars.filter { $0.properties.generalCategory != .nonspacingMark }
            let low = String(String.UnicodeScalarView(f)).lowercased()
            guard low.count == 1 else { return nil }
            out.append(low.first!)
        }
        return out
    }

    private static func isWordChar(_ c: Character) -> Bool { c.isLetter || c.isNumber }

    static func words(_ query: String) -> [[Character]] {
        (fold(query) ?? Array(query.lowercased())).split { !isWordChar($0) }.map(Array.init)
    }

    /// The character ranges where query words start words of the text; empty when some word starts none.
    private static func spans(_ text: [Character], _ words: [[Character]]) -> [Range<Int>] {
        var out: [Range<Int>] = []
        for w in words {
            var found = false
            if w.count <= text.count {
                for i in 0...(text.count - w.count) where (i == 0 || !isWordChar(text[i - 1])) && text[i..<(i + w.count)].elementsEqual(w) {
                    out.append(i..<(i + w.count)); found = true
                }
            }
            if !found { return [] }
        }
        return out
    }

    public static func matches(_ text: String, _ query: String) -> Bool {
        guard let f = fold(text) else { return text.lowercased().contains(query.trimmingCharacters(in: .whitespaces).lowercased()) }
        let w = words(query)
        return w.isEmpty || !spans(f, w).isEmpty
    }

    /// The parts of the text to mark, as character offsets, in order and not overlapping.
    public static func highlights(_ text: String, _ query: String) -> [Range<Int>] {
        guard let f = fold(text) else { return [] }
        var out: [Range<Int>] = []
        for r in spans(f, words(query)).sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = out.last, r.lowerBound <= last.upperBound { out[out.count - 1] = last.lowerBound..<max(last.upperBound, r.upperBound) }
            else { out.append(r) }
        }
        return out
    }
}

/// Where the search was opened from: the list on screen, the collection shown, or the calendar.
public enum SearchPlace: Hashable, Sendable {
    case list(String), collection(String), calendar
}

/// The kinds of result, as headed groups.
public enum SearchKind: Hashable, Sendable { case event, note, task }

/// Which groups show and in what order: in the calendar events come first, elsewhere last; a scope narrowed to the
/// place shows only its own kind.
public func searchGroupOrder(place: SearchPlace?, narrowed: Bool) -> [SearchKind] {
    if narrowed {
        switch place {
        case .list: return [.task]
        case .collection: return [.note]
        case .calendar: return [.event]
        case nil: break
        }
    }
    return place == .calendar ? [.event, .note, .task] : [.note, .task, .event]
}

public let searchTaskLimit = 6, searchEventLimit = 6, searchNoteLimit = 8

extension Library {
    /// Tasks whose title or notes match, not completed first, within one list when given.
    public func globalSearch(_ query: String, listId: String? = nil, limit: Int = searchTaskLimit) -> [TaskItem] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        let hits = allTasks.filter { (listId == nil || $0.listId == listId) && (WordMatch.matches($0.title, query) || WordMatch.matches($0.notes, query)) }
            .sorted { ($0.isDone ? 1 : 0, $0.title.lowercased(), $0.id) < ($1.isDone ? 1 : 0, $1.title.lowercased(), $1.id) }
        return Array(hits.prefix(limit))
    }
}

/// The last searches that led somewhere, newest first; kept on the device for each account.
public enum RecentSearches {
    public static let limit = 5

    public static func adding(_ query: String, to list: [String]) -> [String] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return list }
        return Array(([q] + list.filter { $0 != q }).prefix(limit))
    }

    public static func removing(_ query: String, from list: [String]) -> [String] { list.filter { $0 != query } }
}

/// "Create event" from a search: an hour from the next full hour today, like "New event" on the web.
public func searchEventTimes(now: Date = Date(), zone: TimeZone = .current) -> (start: String, end: String) {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = zone
    let hour = min(23, cal.component(.hour, from: now) + 1)
    let start = "\(localDate(now, zone))T\(String(format: "%02d", hour)):00"
    return (start, shiftWall(start, 60))
}

extension CalData {
    /// The calendar chosen in the settings when the user may write to it, else the usual default.
    public func calendar(preferred id: String?) -> CalendarT? {
        id.flatMap { calMap[$0] }.flatMap { !$0.hidden && canEdit($0.id) ? $0 : nil } ?? defaultCalendar
    }
}
