import Foundation
import Testing
@testable import RemioCore

@Suite struct SmartEntryTokensTests {
    private let today = Day("2026-12-12")!

    private func parts(_ line: String) -> [String] {
        SmartEntry.parse(line, today: today).tokens.map { (line as NSString).substring(with: $0.range) }
    }

    @Test func tokensPointAtTheTypedText() {
        #expect(parts("Dobít O2 zítra v 12 každý rok #live !!") == ["zítra", "v 12", "každý rok", "#live", "!!"])
        #expect(parts("Koupit dárek v pátek #vánoce") == ["v pátek", "#vánoce"])
        #expect(parts("nothing here").isEmpty)
    }

    /// A date that is not one stays in the title and is not highlighted.
    @Test func refusedMatchIsNoToken() {
        let p = SmartEntry.parse("Zaplatit 31.2. zítra", today: today)
        #expect(p.title == "Zaplatit 31.2.")
        #expect(p.tokens.count == 1)
    }
}
