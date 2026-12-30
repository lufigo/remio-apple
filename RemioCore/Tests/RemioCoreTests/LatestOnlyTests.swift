import Testing
@testable import RemioCore

@MainActor
struct LatestOnlyTests {
    /// Completing and reopening a task re-plans twice: the plan without the task must not finish after the one with it.
    @Test func theNewestValueWinsOverASlowerOlderRun() async {
        var applied: [String] = []
        var active = 0, most = 0
        var open: CheckedContinuation<Void, Never>?
        let q = LatestOnly<String> { v in
            active += 1; most = max(most, active)
            if v == "completed" { await withCheckedContinuation { open = $0 } }
            applied.append(v)
            active -= 1
        }
        let first = Task { await q.submit("completed") }
        while open == nil { await Task.yield() }
        let second = Task { await q.submit("between") }
        let third = Task { await q.submit("reopened") }
        for _ in 0..<20 { await Task.yield() }
        #expect(applied.isEmpty)
        open?.resume()
        await first.value; await second.value; await third.value
        #expect(applied == ["completed", "reopened"])
        #expect(most == 1)
        await q.submit("later")
        #expect(applied.last == "later")
    }

    @Test func cancelDropsWhatWaits() async {
        var applied: [Int] = []
        var open: CheckedContinuation<Void, Never>?
        let q = LatestOnly<Int> { v in
            if v == 1 { await withCheckedContinuation { open = $0 } }
            applied.append(v)
        }
        let first = Task { await q.submit(1) }
        while open == nil { await Task.yield() }
        let second = Task { await q.submit(2) }
        for _ in 0..<20 { await Task.yield() }
        let cancel = Task { await q.cancel() }
        for _ in 0..<20 { await Task.yield() }
        open?.resume()
        await cancel.value; await first.value; await second.value
        #expect(applied == [1])
    }
}
