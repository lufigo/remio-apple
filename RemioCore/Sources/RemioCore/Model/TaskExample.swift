/// Examples for the new task line: a random task with a random time, every one understood by the smart entry. Same texts as web/src/lib/examples.ts.
public enum TaskExample {
    struct Texts: Sendable {
        let tasks: [(title: String, rest: String)]
        let when: [String]
    }

    static let cs = Texts(tasks: [
        ("Zavolat zubaři", "#zdraví"),
        ("Koupit dárek mámě", "#rodina"),
        ("Zaplatit nájem", "každý měsíc #domácnost"),
        ("Zalít kytky", "každé 3 dny"),
        ("Objednat auto do servisu", "!!"),
        ("Vrátit knihy do knihovny", ""),
        ("Vyzvednout balík", "!"),
        ("Poslat fakturu", "každý měsíc #práce"),
        ("Umýt okna", "#domácnost"),
        ("Zarezervovat stůl na večeři", ""),
        ("Prodloužit pojištění", "každý rok !!"),
        ("Připravit prezentaci", "#práce !!!"),
        ("Vyměnit filtr na vodu", "každé 2 měsíce"),
        ("Zabalit na dovolenou", "#cesty"),
        ("Naplánovat výlet", "#rodina"),
        ("Zálohovat fotky", "každý týden"),
    ], when: ["zítra v 9", "zítra v 17:30", "pozítří v 10", "v pondělí v 8:30", "v úterý", "ve čtvrtek v 14", "v pátek v 16", "za 3 dny", "za 2 týdny"])

    static let en = Texts(tasks: [
        ("Call the dentist", "#health"),
        ("Buy a present for mum", "#family"),
        ("Pay the rent", "every month #home"),
        ("Water the plants", "every 3 days"),
        ("Book a car service", "!!"),
        ("Return the library books", ""),
        ("Pick up the parcel", "!"),
        ("Send the invoice", "every month #work"),
        ("Clean the windows", "#home"),
        ("Reserve a table for dinner", ""),
        ("Renew the insurance", "every year !!"),
        ("Prepare the presentation", "#work !!!"),
        ("Change the water filter", "every 2 months"),
        ("Pack for the holiday", "#travel"),
        ("Plan a trip", "#family"),
        ("Back up photos", "every week"),
    ], when: ["tomorrow at 9am", "tomorrow at 5:30pm", "on Monday at 8:30am", "on Tuesday", "on Thursday at 2pm", "on Friday at 4pm", "in 3 days", "in 2 weeks"])

    static func texts(_ language: String?) -> Texts { language?.hasPrefix("cs") == true ? cs : en }

    static func line(_ task: (title: String, rest: String), _ when: String) -> String {
        [task.title, when, task.rest].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Every example that fits in `maxLength` characters, grouped by task; one too long goes without its tag, repeat and priority.
    static func lines(_ language: String?, maxLength: Int = .max) -> [[String]] {
        let t = texts(language)
        return t.tasks.map { task in
            t.when.map { when in
                let full = line(task, when)
                return full.count <= maxLength ? full : line((task.title, ""), when)
            }.filter { $0.count <= maxLength }
        }.filter { !$0.isEmpty }
    }

    /// A new example, about another task than the previous one. A narrow field asks for a short one with `maxLength`.
    public static func next(after previous: String = "", language: String?, maxLength: Int = .max) -> String {
        let tasks = lines(language, maxLength: maxLength)
        return (tasks.filter { !$0.contains(previous) }.randomElement() ?? tasks.first)?.randomElement() ?? ""
    }
}
