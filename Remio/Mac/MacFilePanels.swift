#if os(macOS)
import AppKit
import UniformTypeIdentifiers

/// Save and open panels for exports and imports of notes (the Mac has no share sheet for files to save).
@MainActor
enum MacFilePanels {
    /// Asks where to save a file made in a temporary folder and copies it there.
    static func save(_ file: URL) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = file.lastPathComponent
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let target = panel.url else { return }
        try? FileManager.default.removeItem(at: target)
        try? FileManager.default.copyItem(at: file, to: target)
    }

    /// Markdown files, folders of them and ZIPs, any number; empty when cancelled.
    static func openMarkdown() -> [URL] {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.zip] + ["md", "markdown"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.prompt = String(localized: "Choose")
        return panel.runModal() == .OK ? panel.urls : []
    }
}
#endif
