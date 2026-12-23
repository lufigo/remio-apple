#if os(macOS)
import AppKit
import SwiftUI

/// The Tabler icon a list was given on the web or on Android (D-067), drawn from the bundled outline set as a
/// template image, so it takes the colour around it.
@MainActor
enum TablerIcons {
    private static let bodies: [String: String] = {
        guard let url = Bundle.main.url(forResource: "tabler-outline", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let all = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return all
    }()
    private static var cache: [String: NSImage] = [:]

    /// Every icon for the picker, the often used ones first (MacSeznam).
    static let ordered: [String] = {
        let common = ["list", "user", "inbox", "briefcase", "shopping-cart", "movie", "home", "heart", "star", "book", "plane",
                      "car", "tool", "paw", "gift", "school", "music", "camera", "coffee", "pizza", "barbell", "pill", "plant",
                      "bulb", "device-laptop", "phone", "mail", "cash", "calendar", "flag", "bell", "umbrella"]
        let first = common.filter { bodies[$0] != nil }
        return first + bodies.keys.filter { !first.contains($0) }.sorted()
    }()

    static func image(_ name: String) -> NSImage? {
        if let hit = cache[name] { return hit }
        guard let body = bodies[name] else { return nil }
        let svg = #"<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="black" stroke-width="2.25" stroke-linecap="round" stroke-linejoin="round">"#
            + body + "</svg>"
        guard let image = NSImage(data: Data(svg.utf8)) else { return nil }
        image.isTemplate = true
        cache[name] = image
        return image
    }
}
#endif
