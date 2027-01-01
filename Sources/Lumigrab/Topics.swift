import Foundation

/// What people look for most, in groups, so that nobody has to think of a word first: what happens, how to live, what to learn, what to enjoy.
struct Topic: Identifiable, Hashable {
    let id: String
    let icon: String
    /// What is a week old isn't wanted at the top.
    var daily = false

    struct Part: Identifiable, Hashable {
        let id: String
        /// What is searched for, in the order of `TopicWords.languages`.
        let words: [String]

        /// The group itself rather than something in it.
        private var isWhole: Bool { Topic.all.contains { $0.id == id } }

        static func == (a: Part, b: Part) -> Bool { a.id == b.id }
        func hash(into h: inout Hasher) { h.combine(id) }

        /// The country's own part is called like the country, in the language of the app.
        var name: String {
            if id == "country" { return Country.name(in: Localizer.shared.code) }
            return isWhole ? L("topic." + id) : L("tp." + id)
        }

        /// The same in all languages, the user's own first. The videos of a topic are in any language, not only in the one of the app.
        var searches: [String] { searches(in: Localizer.shared.code) }

        func searches(in code: String) -> [String] {
            let own = String(code.prefix { $0 != "-" })
            let region = id == "country" ? Country.region(of: code) : nil
            var all = zip(TopicWords.languages, words).sorted { a, _ in a.0 == own }.map { lang, w in
                region.map { w.replacingOccurrences(of: "{}", with: Country.plain($0, in: lang)) } ?? w
            }
            if !TopicWords.languages.contains(own) {
                // The app speaks it, but there are no words for it here: the name of the part will do, once it is translated.
                let key = id == "country" ? "topic.news" : (isWhole ? "topic." : "tp.") + id
                if let w = Localizer.shared.own(key) { all.insert(region.map { w + " " + Country.plain($0, in: code) } ?? w, at: 0) }
            }
            var there: Set<String> = []
            return all.filter { there.insert($0.lowercased()).inserted }
        }
    }

    private static let icons = ["news": "newspaper", "life": "leaf", "science": "atom", "sport": "figure.run", "music": "music.note", "film": "film", "games": "gamecontroller"]

    static let all = TopicWords.groups.map { g in Topic(id: g.id, icon: icons[g.id] ?? "sparkles", daily: g.id == "news") }

    /// The group itself, and what belongs to it.
    var parts: [Part] { TopicWords.groups.first { $0.id == id }?.parts.map { Part(id: $0.id, words: $0.words) } ?? [] }
    var name: String { L("topic." + id) }
}

/// Every language has its country: its news are the ones somebody who reads that language wants first.
enum Country {
    /// Russian — Russia, Turkish — Turkey. A language that several countries speak belongs to the one this Mac is set to, if that is one of them.
    static func region(of code: String, here: String? = Locale.current.region?.identifier) -> String {
        let full = Locale.Language(identifier: Locale.Language(identifier: code).maximalIdentifier)
        if let here, code != "pt-PT", code != "es" {
            let there = Locale.Language(identifier: Locale.Language(identifier: "und-" + here).maximalIdentifier)
            if there.languageCode == full.languageCode, there.script == full.script { return here }
        }
        // "es-419" is Spanish of a whole continent.
        if let r = full.region?.identifier, r.allSatisfy(\.isLetter) { return r }
        return code.hasPrefix("es") ? "MX" : "US"
    }

    static func name(in code: String) -> String {
        let n = plain(region(of: code), in: code)
        // The app writes Uzbek with one letter for each sound.
        return code == "uz" ? [("O'", "Ö"), ("o'", "ö"), ("G'", "Ğ"), ("g'", "ğ"), ("Sh", "Ş"), ("sh", "ş"), ("Ch", "Ç"), ("ch", "ç")].reduce(n) { $0.replacingOccurrences(of: $1.0, with: $1.1) } : n
    }

    /// As people type it into a search.
    static func plain(_ region: String, in code: String) -> String {
        (Locale(identifier: code).localizedString(forRegionCode: region) ?? region).replacingOccurrences(of: "ʻ", with: "'").replacingOccurrences(of: "ʼ", with: "'")
    }
}
