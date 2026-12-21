import Foundation
import Testing
@testable import RemioCore

struct GlobalSearchTests {
    @Test func everyWordStartsSomeWordOfTheText() {
        #expect(WordMatch.matches("Plán vydání 0.2", "plan vyd"))
        #expect(!WordMatch.matches("Plán vydání", "dání")) // the middle of a word does not count
        #expect(!WordMatch.matches("Plán vydání", "plan xyz"))
        #expect(WordMatch.matches("Koupit kávu", "KAV"))
        #expect(WordMatch.matches("e-mail Petrovi", "mail"))
        #expect(WordMatch.matches("cokoli", " "))
    }

    @Test func marksTheMatchedLetters() {
        #expect(WordMatch.highlights("Plán vydání 0.2", "plan vyd") == [0..<4, 5..<8])
        #expect(WordMatch.highlights("Káva a kakao", "ka") == [0..<2, 7..<9])
        #expect(WordMatch.highlights("nic", "").isEmpty)
        // the longer of two words over the same letters wins
        #expect(WordMatch.highlights("vydání", "vy vyd") == [0..<3])
    }

    @Test func tasksNotCompletedFirstAtMostSixWithinTheList() {
        func rec(_ entity: String, _ id: String, _ list: String, _ fields: [String: JSONValue]) -> Rec {
            Rec(entity: entity, id: id, listId: list, fields: fields.mapValues { Field(v: $0, hlc: "1.0000.x") }, deleted: nil)
        }
        func task(_ id: String, list: String = "L", title: String, notes: String = "", done: Bool = false) -> Rec {
            rec("task", id, list, ["title": .string(title), "notes": .string(notes), "position": .string(id),
                                   "completed_at": done ? .string("2026-12-20T10:00:00Z") : .null])
        }
        let records = ["L", "M"].map { rec("list", $0, $0, ["name": .string($0), "position": .string($0)]) }
            + [task("done", title: "Káva A", done: true)] + (1...7).map { task("o\($0)", title: "Káva \($0)") }
            + [task("n", list: "M", title: "Nákup", notes: "a kávu")]
        let lib = Library(records: records, today: "2026-12-21")
        #expect(lib.globalSearch("kav").map(\.id) == ["o1", "o2", "o3", "o4", "o5", "o6"])
        #expect(lib.globalSearch("kav", listId: "M").map(\.id) == ["n"])
        #expect(lib.globalSearch("kav", limit: 20).last?.id == "done")
        #expect(lib.globalSearch("  ").isEmpty)
    }

    @Test func groupsFollowThePlace() {
        #expect(searchGroupOrder(place: nil, narrowed: false) == [.note, .task, .event])
        #expect(searchGroupOrder(place: .list("L"), narrowed: false) == [.note, .task, .event])
        #expect(searchGroupOrder(place: .calendar, narrowed: false) == [.event, .note, .task])
        #expect(searchGroupOrder(place: .calendar, narrowed: true) == [.event])
        #expect(searchGroupOrder(place: .list("L"), narrowed: true) == [.task])
        #expect(searchGroupOrder(place: .collection("C"), narrowed: true) == [.note])
    }

    @Test func recentSearchesKeepFiveNewestWithoutRepeats() {
        var r: [String] = []
        for q in ["a", "b", "c", "d", "e", "f", " c "] { r = RecentSearches.adding(q, to: r) }
        #expect(r == ["c", "f", "e", "d", "b"])
        #expect(RecentSearches.adding("  ", to: r) == r)
        #expect(RecentSearches.removing("f", from: r) == ["c", "e", "d", "b"])
    }

    @Test func aNewEventStartsAtTheNextFullHour() {
        let zone = TimeZone(identifier: "Europe/Prague")!
        let at = ISO8601DateFormatter().date(from: "2026-12-21T13:20:00Z")! // 14:20 in Prague
        #expect(searchEventTimes(now: at, zone: zone) == ("2026-12-21T15:00", "2026-12-21T16:00"))
        let late = ISO8601DateFormatter().date(from: "2026-12-21T22:30:00Z")! // 23:30
        #expect(searchEventTimes(now: late, zone: zone) == ("2026-12-21T23:00", "2026-12-22T00:00"))
    }
}
