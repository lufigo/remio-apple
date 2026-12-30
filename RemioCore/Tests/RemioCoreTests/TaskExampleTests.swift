import Testing
@testable import RemioCore

@Suite struct TaskExampleTests {
    @Test(arguments: ["cs", "en"]) func smartEntryUnderstandsEveryOne(_ language: String) {
        let t = TaskExample.texts(language)
        for task in t.tasks {
            for when in t.when {
                let line = TaskExample.line(task, when)
                let p = SmartEntry.parse(line, today: Day("2026-11-28")!)
                #expect(p.title == task.title, "\(line)")
                #expect(p.remindDate != nil, "\(line)")
                #expect(!p.tags.isEmpty == task.rest.contains("#"), "\(line)")
                #expect((p.priority != nil) == task.rest.contains("!"), "\(line)")
                #expect((p.repeatRule != nil) == (task.rest.contains("každ") || task.rest.contains("every")), "\(line)")
            }
        }
    }

    /// The iPhone line shows only short examples; there must still be enough of them.
    @Test(arguments: ["cs", "en"]) func shortExamples(_ language: String) {
        let lines = TaskExample.lines(language, maxLength: 30)
        #expect(lines.count >= 8)
        #expect(lines.joined().count >= 30)
        #expect((0..<100).allSatisfy { _ in TaskExample.next(language: language, maxLength: 30).count <= 30 })
    }

    @Test func neverRepeatsTheTaskRightAway() {
        var previous = ""
        for _ in 0..<200 {
            let next = TaskExample.next(after: previous, language: "cs")
            let title = TaskExample.cs.tasks.first { next.hasPrefix($0.title) }!.title
            #expect(!previous.hasPrefix(title))
            previous = next
        }
    }
}
