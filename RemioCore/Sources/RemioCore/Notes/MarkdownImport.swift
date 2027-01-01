import Foundation

/// A Markdown text as the import sees it: the YAML header apart from the rest (the same rules as the server's
/// `parseFrontMatter`) and the file's name as its first heading (D-122).
public enum MarkdownText {
    /// The names of the header's filled-in properties in their order, and the text under it.
    public static func split(_ source: String) -> (properties: [String], body: String) {
        let text = (source.hasPrefix("\u{FEFF}") ? String(source.dropFirst()) : source).replacingOccurrences(of: "\r\n", with: "\n")
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false)[...]
        func rule(_ l: Substring) -> Bool { l.hasPrefix("---") && l.dropFirst(3).allSatisfy { $0 == " " || $0 == "\t" } }
        // at least one line between the rules, as on the server
        guard let first = lines.first, rule(first), let end = lines.dropFirst(2).firstIndex(where: rule) else { return ([], text) }
        var names: [String] = [], filled: Set<String> = [], open: String?
        func add(_ key: String, _ has: Bool) { if !names.contains(key) { names.append(key) }; if has { filled.insert(key) } else { filled.remove(key) } }
        for line in lines[(lines.startIndex + 1)..<end] {
            if let first = line.first, first == " " || first == "\t" {
                if let key = open, line.trimmingCharacters(in: .whitespaces).hasPrefix("- ") { filled.insert(key) }
                continue
            }
            guard let first = line.first, first != "#", first != ":", let colon = line.indices.first(where: { i in
                guard line[i] == ":" else { return false }
                let next = line.index(after: i)
                return next == line.endIndex || line[next] == " " || line[next] == "\t"
            }) else { continue }
            var key = line[..<colon].trimmingCharacters(in: .whitespaces)
            if key.count > 1, key.hasPrefix("\""), key.hasSuffix("\"") { key = String(key.dropFirst().dropLast()) }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            open = value.isEmpty ? key : nil
            let inside = value.hasPrefix("[") && value.hasSuffix("]") ? value.dropFirst().dropLast().trimmingCharacters(in: .whitespaces) : value
            add(key, !inside.isEmpty && value != "null" && value != "~")
        }
        lines = lines[(end + 1)...]
        return (names.filter(filled.contains), lines.joined(separator: "\n"))
    }

    /// The text with `title` as its first heading, unless it already begins with it.
    public static func titled(_ body: String, _ title: String) -> String {
        let start = body.split(separator: "\n", omittingEmptySubsequences: true).first { !$0.allSatisfy(\.isWhitespace) } ?? ""
        var line = start.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("#") {
            line = String(line.drop { $0 == "#" }).trimmingCharacters(in: .whitespaces)
            while line.hasSuffix("#") { line.removeLast() }
        }
        if plain(line).compare(title, options: [.caseInsensitive]) == .orderedSame { return body }
        return "# " + title.map { "\\`*_[]<>#~".contains($0) ? "\\\($0)" : String($0) }.joined() + "\n\n" + body
    }

    /// A line without emphasis, code marks and escapes.
    private static func plain(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "").trimmingCharacters(in: CharacterSet(charactersIn: " \t*_`"))
    }
}

/// One file, folder or ZIP chosen for an import, read into memory.
public struct MarkdownSource: Identifiable, Sendable {
    public enum Kind: Sendable { case file, folder, zip }
    public enum Failure: Error, Equatable { case unreadable, damaged, tooLarge, noNotes }
    public struct Skipped: Hashable, Sendable {
        public enum Why: Sendable { case tooLarge, empty }
        public let name: String
        public let why: Why
    }

    public static let maxNotes = 2000
    public static let maxNote = 2 * 1024 * 1024
    public static let maxUnpacked = 200 * 1024 * 1024
    /// What one request may carry.
    public static let maxUpload = 64 * 1024 * 1024

    public let id = UUID()
    public let name: String
    public let kind: Kind
    public let notes: [ZipArchive.Entry]
    /// Files the notes use (images, attachments).
    public let files: [ZipArchive.Entry]
    public let skipped: [Skipped]
    /// Names of the properties in the notes' headers, each once.
    public let properties: [String]
    /// Folders inside the chosen one (not counting it).
    public let subfolders: Int

    init(name: String, kind: Kind, notes: [ZipArchive.Entry], files: [ZipArchive.Entry], skipped: [Skipped]) {
        self.name = name; self.kind = kind; self.notes = notes; self.files = files; self.skipped = skipped
        var seen: Set<String> = [], names: [String] = []
        for n in notes { for p in MarkdownText.split(String(decoding: n.data, as: UTF8.self)).properties where seen.insert(p.lowercased()).inserted { names.append(p) } }
        properties = names
        var dirs: Set<Substring> = []
        for n in notes {
            var d = n.path[...]
            while let slash = d.lastIndex(of: "/") { d = d[..<slash]; dirs.insert(d) }
        }
        subfolders = max(0, dirs.count - (kind == .folder ? 1 : 0))
    }

    static func isMarkdown(_ path: String) -> Bool { ["md", "markdown"].contains((path as NSString).pathExtension.lowercased()) }

    /// Whether an import takes it, by its name alone (a drag can be judged before anything is read).
    public static func accepts(_ url: URL) -> Bool {
        url.hasDirectoryPath || isMarkdown(url.lastPathComponent) || url.pathExtension.lowercased() == "zip"
    }

    /// Reads a chosen file, folder or archive; slow, so not on the main thread.
    public static func read(_ url: URL) throws(Failure) -> MarkdownSource {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = url.lastPathComponent.precomposedStringWithCanonicalMapping
        let info = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        if info?.isDirectory == true { return try folder(url, name) }
        guard let size = info?.fileSize else { throw .unreadable }
        if url.pathExtension.lowercased() == "zip" {
            guard size <= maxUpload else { throw .tooLarge }
            guard let data = try? Data(contentsOf: url) else { throw .unreadable }
            return try zip(data, name)
        }
        guard isMarkdown(name) else { throw .noNotes }
        if size == 0 { return MarkdownSource(name: name, kind: .file, notes: [], files: [], skipped: [Skipped(name: name, why: .empty)]) }
        if size > maxNote { return MarkdownSource(name: name, kind: .file, notes: [], files: [], skipped: [Skipped(name: name, why: .tooLarge)]) }
        guard let data = try? Data(contentsOf: url) else { throw .unreadable }
        return MarkdownSource(name: name, kind: .file, notes: [.init(path: name, data: data)], files: [], skipped: [])
    }

    private static func hidden(_ path: String) -> Bool {
        path.split(separator: "/").contains { $0.hasPrefix(".") || $0 == "__MACOSX" }
    }

    /// A note's file, or why it stays out.
    private static func sort(_ path: String, _ size: Int, into skipped: inout [Skipped]) -> Bool {
        let name = (path as NSString).lastPathComponent
        if size == 0 { skipped.append(Skipped(name: name, why: .empty)); return false }
        if size > maxNote { skipped.append(Skipped(name: name, why: .tooLarge)); return false }
        return true
    }

    private static func zip(_ data: Data, _ name: String) throws(Failure) -> MarkdownSource {
        var skipped: [Skipped] = [], count = 0
        let entries: [ZipArchive.Entry]
        do {
            entries = try ZipArchive.read(data, limit: maxUnpacked) { path, size in
                if hidden(path) || path.hasPrefix("/") || path.split(separator: "/").contains("..") { return false }
                count += 1
                return isMarkdown(path) ? sort(path, size, into: &skipped) : true
            }
        } catch ZipArchive.Failure.tooLarge { throw .tooLarge } catch { throw .damaged }
        guard count <= maxNotes * 5 else { throw .tooLarge }
        let all = entries.map { ZipArchive.Entry(path: $0.path.precomposedStringWithCanonicalMapping, data: $0.data) }
        let notes = all.filter { isMarkdown($0.path) }
        if notes.isEmpty, skipped.isEmpty { throw .noNotes }
        return MarkdownSource(name: name, kind: .zip, notes: notes, files: all.filter { !isMarkdown($0.path) }, skipped: skipped)
    }

    private static func folder(_ url: URL, _ name: String) throws(Failure) -> MarkdownSource {
        var skipped: [Skipped] = [], notes: [ZipArchive.Entry] = [], others: [(path: String, url: URL, size: Int)] = [], total = 0, seen = 0
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        guard let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { throw .unreadable }
        let depth = url.standardizedFileURL.pathComponents.count
        for case let f as URL in walk {
            seen += 1
            guard seen <= 100_000 else { throw .tooLarge } // someone dropped their home folder
            guard let v = try? f.resourceValues(forKeys: Set(keys)), v.isRegularFile == true, let size = v.fileSize else { continue }
            let path = ([name] + f.standardizedFileURL.pathComponents.dropFirst(depth)).joined(separator: "/").precomposedStringWithCanonicalMapping
            guard isMarkdown(path) else { others.append((path, f, size)); continue }
            guard sort(path, size, into: &skipped) else { continue }
            total += size
            guard total <= maxUnpacked, notes.count < maxNotes else { throw .tooLarge }
            guard let data = try? Data(contentsOf: f) else { throw .unreadable }
            notes.append(.init(path: path, data: data))
        }
        if notes.isEmpty, skipped.isEmpty { throw .noNotes }
        // only the files some note speaks of: a folder of notes may sit beside gigabytes of something else
        var files: [ZipArchive.Entry] = []
        if !others.isEmpty {
            let text = notes.map { String(decoding: $0.data, as: UTF8.self) }.joined(separator: "\n").precomposedStringWithCanonicalMapping
            for o in others where o.size > 0 {
                let base = (o.path as NSString).lastPathComponent
                let coded = base.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? base
                guard text.contains(base) || text.contains(coded) else { continue }
                total += o.size
                guard total <= maxUnpacked else { throw .tooLarge }
                guard let data = try? Data(contentsOf: o.url) else { continue }
                files.append(.init(path: o.path, data: data))
            }
        }
        notes.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        return MarkdownSource(name: name, kind: .folder, notes: notes, files: files, skipped: skipped)
    }
}

/// What an import sends: the chosen sources under paths that do not collide, and the notes of the target place they
/// share a name with.
public struct MarkdownImportPlan: Sendable {
    public enum Choice: Sendable { case keepBoth, replace, skip }
    public struct Conflict: Hashable, Sendable {
        public let path: String
        public let title: String
        /// The note already there.
        public let noteId: String
    }

    public private(set) var notes: [ZipArchive.Entry] = []
    private var files: [ZipArchive.Entry] = []
    public private(set) var conflicts: [Conflict] = []

    /// `existing` are the notes lying directly in the target place.
    public init(_ sources: [MarkdownSource], existing: [NoteNode]) {
        var used: Set<String> = []
        for s in sources {
            for e in s.notes { notes.append(.init(path: Self.free(e.path, &used), data: e.data)) }
            for e in s.files where used.insert(e.path.lowercased()).inserted { files.append(e) }
        }
        var byTitle = Dictionary(existing.filter(\.isNote).map { (Self.key($0.title), $0.id) }, uniquingKeysWith: { a, _ in a })
        for n in notes where !n.path.contains("/") {
            let title = Self.title(n.path)
            if let id = byTitle.removeValue(forKey: Self.key(title)) { conflicts.append(Conflict(path: n.path, title: title, noteId: id)) }
        }
    }

    public static func title(_ path: String) -> String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }

    private static func key(_ title: String) -> String { title.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespaces).lowercased() }

    /// The path, or the first "name 2.md" nobody has yet.
    private static func free(_ path: String, _ used: inout Set<String>) -> String {
        if used.insert(path.lowercased()).inserted { return path }
        let ext = (path as NSString).pathExtension, base = (path as NSString).deletingPathExtension
        for i in 2... {
            let p = "\(base) \(i).\(ext)"
            if used.insert(p.lowercased()).inserted { return p }
        }
        return path
    }

    /// How many notes go out with these answers.
    public func count(_ choices: [String: Choice]) -> Int { notes.count { choices[$0.path] != .skip } }

    /// The archive for the server. Without `metadata` the YAML headers stay out; a file's name becomes its first heading.
    /// `.remio-import.json` names the notes to replace; a server that does not know it skips the dotfile.
    public func archive(metadata: Bool, choices: [String: Choice]) throws -> Data {
        var out: [ZipArchive.Entry] = [], replace: [String: String] = [:]
        for c in conflicts where choices[c.path] == .replace { replace[c.path] = c.noteId }
        if !replace.isEmpty { out.append(.init(path: ".remio-import.json", data: try JSONEncoder().encode(["replace": replace]))) }
        for n in notes where choices[n.path] != .skip {
            let text = String(decoding: n.data, as: UTF8.self)
            let (_, body) = MarkdownText.split(text)
            let titled = MarkdownText.titled(body, Self.title(n.path))
            let clean = text.replacingOccurrences(of: "\r\n", with: "\n")
            let header = metadata && clean.hasSuffix(body) ? String(clean.dropLast(body.count)) : ""
            // without its own header a text beginning with a rule must not read as one
            let guardLine = header.isEmpty && titled.hasPrefix("---") ? "\n" : ""
            out.append(.init(path: n.path, data: Data((header + guardLine + titled).utf8)))
        }
        return ZipArchive.pack(out + files)
    }
}

extension NoteEdits {
    /// Puts blocks the server made of Markdown (ProseMirror JSON) after the paragraph at `location`; an empty line
    /// there is replaced. Returns the caret after the last one.
    @discardableResult
    public func insertBlocks(_ blocks: [JSONValue], at location: Int) -> NoteCaret? {
        ensureBlock()
        let nodes = blocks.compactMap(Self.node)
        guard !nodes.isEmpty else { return nil }
        do {
            let caret = try caret(at: location)
            guard let p = flow().paras.first(where: { $0.path == caret.path }) else { throw Refused() }
            // whole blocks go between the top blocks: a list or a cell would not hold all of them
            let top = p.path[0]
            let text = if case .heading = p.block { true } else { p.block == .paragraph }
            let empty = p.path.count == 1 && text && p.length == 0 && p.marker == nil
            for (i, n) in nodes.enumerated() { try insertNode([], top + 1 + i, n) }
            if empty { try doc.removeChildren(fragment: Self.frag, path: [], index: UInt32(top), len: 1) }
            let last = top + nodes.count - (empty ? 1 : 0)
            guard let end = flow().paras.last(where: { $0.path[0] == last }) else { return nil }
            return NoteCaret(path: end.path, offset: end.length)
        } catch {
            return nil
        }
    }

    private static func node(_ v: JSONValue) -> XNode? {
        guard case .object(let o) = v, let type = o["type"]?.string else { return nil }
        let attrs: [String: JSONValue] = if case .object(let a)? = o["attrs"] { a.filter { $0.value != .null } } else { [:] }
        let content: [JSONValue] = if case .array(let a)? = o["content"] { a } else { [] }
        var kids: [XNode] = [], runs: [XRun] = []
        func flush() { if !runs.isEmpty { kids.append(.text(XText(runs: runs, path: []))); runs = [] } }
        for c in content {
            guard case .object(let t) = c else { continue }
            if t["type"]?.string == "text" {
                var marks: [String: JSONValue] = [:]
                if case .array(let ms)? = t["marks"] {
                    for case .object(let m) in ms { if let name = m["type"]?.string { marks[name] = m["attrs"] ?? .object([:]) } }
                }
                runs.append(XRun(text: t["text"]?.string ?? "", marks: marks))
            } else if let n = node(c) { flush(); kids.append(n) }
        }
        flush()
        return .el(XEl(tag: type, attrs: attrs, children: kids, path: []))
    }
}
