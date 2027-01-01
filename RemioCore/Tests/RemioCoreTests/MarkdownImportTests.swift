import Foundation
@testable import RemioCore
import Testing
import YrsBridge

@Suite("Markdown import (D-122)") struct MarkdownImportTests {
    private func note(_ id: String, _ title: String) -> NoteNode { NoteNode(id: id, collectionId: "c", parentId: nil, kind: .note, title: title, position: id) }

    private func temp(_ files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "md-\(UUID().uuidString)", directoryHint: .isDirectory)
        for (path, text) in files {
            let f = root.appending(path: path)
            try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: f)
        }
        return root
    }

    private func unpack(_ d: Data) throws -> [String: String] {
        Dictionary(uniqueKeysWithValues: try ZipArchive.read(d, limit: 1 << 30).map { ($0.path, String(decoding: $0.data, as: UTF8.self)) })
    }

    @Test func zipRoundTripAndForeignArchive() throws {
        let entries = [ZipArchive.Entry(path: "Složka/Poznámka.md", data: Data(String(repeating: "ahoj ", count: 5000).utf8)),
                       .init(path: "x.bin", data: Data([1, 2, 3])), .init(path: "empty.md", data: Data())]
        let packed = ZipArchive.pack(entries)
        #expect(packed.count < 2000)
        #expect(try ZipArchive.read(packed, limit: 1 << 20) == entries)
        #expect(throws: ZipArchive.Failure.tooLarge) { try ZipArchive.read(packed, limit: 100) }
        for n in [0, 10, packed.count / 2, packed.count - 1] { #expect(throws: (any Error).self) { try ZipArchive.read(packed.prefix(n), limit: 1 << 20) } }
        #expect(ZipArchive.crc32(Data("123456789".utf8)) == 0xCBF4_3926)
        #if os(macOS)
        // the system's own tool reads what we write, and we read what it writes
        let dir = try temp(["in/a.md": "text a", "in/b/c.md": String(repeating: "b", count: 3000)])
        func run(_ tool: String, _ args: [String], in cwd: URL) throws -> Int32 {
            let p = Process()
            p.executableURL = URL(filePath: tool); p.arguments = args; p.currentDirectoryURL = cwd
            p.standardOutput = FileHandle.nullDevice
            try p.run(); p.waitUntilExit()
            return p.terminationStatus
        }
        try packed.write(to: dir.appending(path: "ours.zip"))
        #expect(try run("/usr/bin/unzip", ["-t", "ours.zip"], in: dir) == 0)
        #expect(try run("/usr/bin/zip", ["-r", "../theirs.zip", "."], in: dir.appending(path: "in")) == 0)
        let theirs = try MarkdownSource.read(dir.appending(path: "theirs.zip"))
        #expect(theirs.notes.map(\.path).sorted() == ["a.md", "b/c.md"])
        #endif
    }

    @Test func header() {
        let r = MarkdownText.split("---\nStav: nový\nŠtítky:\n  - a\n  - b\nPrázdná:\n\"Můj klíč\": 1\n# poznámka\nNic: null\nSeznam: []\n---\n# Text\n")
        #expect(r.properties == ["Stav", "Štítky", "Můj klíč"])
        #expect(r.body == "# Text\n")
        #expect(MarkdownText.split("text\n---\na: 1\n---\n").properties.isEmpty)
        #expect(MarkdownText.split("---\nbez konce\n").body == "---\nbez konce\n")
        #expect(MarkdownText.split("\u{FEFF}---\r\na: 1\r\n---\r\ntext").body == "text")
    }

    @Test func titleBecomesTheFirstHeading() {
        #expect(MarkdownText.titled("text", "Plán") == "# Plán\n\ntext")
        #expect(MarkdownText.titled("\n## plán ##\ntext", "Plán") == "\n## plán ##\ntext")
        #expect(MarkdownText.titled("**Plán**\n", "Plán") == "**Plán**\n")
        #expect(MarkdownText.titled("# Jiný\n", "a_b*c") == "# a\\_b\\*c\n\n# Jiný\n")
        #expect(MarkdownText.titled("# a\\_b\n", "a_b") == "# a\\_b\n")
    }

    @Test func readsFilesAndFolders() throws {
        let dir = try temp(["Archiv/a.md": "---\nStav: x\n---\n![](img/o%20br.png)", "Archiv/sub/b.md": "b", "Archiv/sub/deep/c.markdown": "c", "Archiv/prázdná.md": "",
                            "Archiv/img/o br.png": "png", "Archiv/video.mov": "nikde", "Archiv/.obsidian/x.md": "skrytá", "jen.txt": "x", "Nic/x.txt": "x"])
        let s = try MarkdownSource.read(dir.appending(path: "Archiv"))
        #expect(s.notes.map(\.path) == ["Archiv/a.md", "Archiv/sub/b.md", "Archiv/sub/deep/c.markdown"])
        #expect(s.files.map(\.path) == ["Archiv/img/o br.png"])
        #expect(s.subfolders == 2)
        #expect(s.properties == ["Stav"])
        #expect(s.skipped == [.init(name: "prázdná.md", why: .empty)])
        #expect(throws: MarkdownSource.Failure.noNotes) { try MarkdownSource.read(dir.appending(path: "Nic")) }
        #expect(throws: MarkdownSource.Failure.noNotes) { try MarkdownSource.read(dir.appending(path: "jen.txt")) }
        #expect(throws: MarkdownSource.Failure.unreadable) { try MarkdownSource.read(dir.appending(path: "chybí.md")) }
    }

    @Test func planFindsConflictsAndPacks() throws {
        let dir = try temp(["1/Plán.md": "---\nStav: x\n---\nnový", "2/plán.md": "druhý", "Cíl.md": "---\n\ntext"])
        let sources = try ["1/Plán.md", "2/plán.md", "Cíl.md"].map { try MarkdownSource.read(dir.appending(path: $0)) }
        let plan = MarkdownImportPlan(sources, existing: [note("n1", "PLÁN"), note("n2", "Jiná"), note("n3", "cíl")])
        #expect(plan.notes.map(\.path) == ["Plán.md", "plán 2.md", "Cíl.md"])
        #expect(plan.conflicts.map(\.noteId) == ["n1", "n3"])
        let choices: [String: MarkdownImportPlan.Choice] = ["Plán.md": .replace, "Cíl.md": .skip]
        #expect(plan.count(choices) == 2)
        let with = try unpack(plan.archive(metadata: true, choices: choices))
        #expect(with == [".remio-import.json": #"{"replace":{"Plán.md":"n1"}}"#, "Plán.md": "---\nStav: x\n---\n# Plán\n\nnový", "plán 2.md": "# plán 2\n\ndruhý"])
        let without = try unpack(plan.archive(metadata: false, choices: [:]))
        #expect(without["Plán.md"] == "# Plán\n\nnový")
        #expect(without[".remio-import.json"] == nil)
    }

    @Test func insertsServerBlocks() throws {
        let doc = YrsDoc()
        let e = NoteEdits(doc: doc)
        e.ensureBlock()
        _ = e.replace(0, 0, with: "Nadpis")
        let json = #"[{"type":"paragraph","content":[{"type":"text","text":"tučně","marks":[{"type":"bold"}]},{"type":"text","text":" ne"}]},{"type":"taskList","content":[{"type":"taskItem","attrs":{"checked":true},"content":[{"type":"paragraph","content":[{"type":"text","text":"hotovo"}]}]}]}]"#
        let blocks = try JSONDecoder().decode([JSONValue].self, from: Data(json.utf8))
        let caret = try #require(e.insertBlocks(blocks, at: 3))
        let flow = e.flow()
        #expect(flow.paras.map(\.text) == ["Nadpis", "tučně ne", "hotovo"])
        #expect(flow.paras[1].marks(at: 2)["bold"] != nil)
        #expect(flow.paras[1].marks(at: 8)["bold"] == nil)
        #expect(caret == NoteCaret(path: flow.paras[2].path, offset: 6))
    }

    @Test func insertReplacesAnEmptyFirstLine() throws {
        let e = NoteEdits(doc: YrsDoc())
        e.ensureBlock() // a new note starts with an empty heading or paragraph
        let blocks = try JSONDecoder().decode([JSONValue].self, from: Data(#"[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"Plán"}]}]"#.utf8))
        for _ in 0..<2 {
            _ = try #require(e.insertBlocks(blocks, at: 0))
            #expect(e.flow().paras.map(\.text).contains("") == false)
            _ = e.replace(0, 4, with: "") // now an empty heading
            #expect(e.flow().paras.first?.block == .heading(1))
            _ = try #require(e.insertBlocks(blocks, at: 0))
            #expect(e.flow().paras.map(\.text).contains("") == false)
        }
    }

    @MainActor @Test func storeUndoes() async throws {
        let fake = FakeNotes(NotesTreeData()), store = NotesStore(service: fake)
        #expect(await store.undoImport(NoteImportResult(notes: 1, folders: 0, files: 0, created: ["a"], replaced: ["v"]), in: "c"))
        #expect(fake.calls.contains(#"undo import ["a"] ["v"]"#))
        let t = try JSONDecoder().decode(NotesTreeData.self, from: Data(#"{"import_undo":true}"#.utf8))
        #expect(t.importUndo)
        #expect(try JSONDecoder().decode(NotesTreeData.self, from: Data("{}".utf8)).importUndo == false)
    }
}
