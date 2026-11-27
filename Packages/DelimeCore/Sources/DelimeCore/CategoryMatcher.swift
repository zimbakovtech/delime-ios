import Foundation

/// Category suggestions from a purchase name (SPEC §5.6), before the on-device model:
/// the owner's own history first, then the built-in word list.
public enum CategoryMatcher {
    /// Lowercase, Cyrillic written in Latin (Macedonian table), diacritics removed, and the digraphs
    /// Macedonians write either way folded (ch/č → c, sh/š → s, zh/ž → z, kj/ќ → k, gj/ѓ → g), so
    /// "кафе" = "kafe" and "вечера" = "večera" = "vecera". Non-letters become single spaces.
    public static func normalize(_ text: String) -> String {
        var latin = ""
        for character in text.lowercased() {
            if let mapped = cyrillic[character] { latin += mapped } else { latin.append(character) }
        }
        latin = latin.replacingOccurrences(of: "đ", with: "dj")
        var folded = latin.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        for (digraph, letter) in [("ch", "c"), ("sh", "s"), ("zh", "z"), ("kj", "k"), ("gj", "g")] {
            folded = folded.replacingOccurrences(of: digraph, with: letter)
        }
        let words = folded.split { !$0.isLetter && !$0.isNumber }
        return words.joined(separator: " ")
    }

    /// The most used category among past purchases with the same normalized name in the last 365
    /// days (ties: the most recent), counting only categories in `active`.
    public static func fromHistory<ID: Hashable>(
        _ name: String, history: [(name: String, category: ID, date: Date)], active: Set<ID>, now: Date = .now
    ) -> ID? {
        let key = normalize(name)
        guard !key.isEmpty else { return nil }
        let since = now.addingTimeInterval(-365 * 86_400)
        var counts: [ID: (count: Int, latest: Date)] = [:]
        for item in history where item.date >= since && active.contains(item.category) && normalize(item.name) == key {
            let current = counts[item.category] ?? (0, .distantPast)
            counts[item.category] = (current.count + 1, max(current.latest, item.date))
        }
        return counts.max { a, b in a.value.count != b.value.count ? a.value.count < b.value.count : a.value.latest < b.value.latest }?.key
    }

    /// The word list's category for the first listed word or phrase (up to three words, "rent a car") in the name.
    public static func fromWordList(_ name: String) -> BuiltInCategory? {
        let words = normalize(name).split(separator: " ").map(String.init)
        for index in words.indices {
            for length in [3, 2, 1] where index + length <= words.count {
                if let category = wordIndex[words[index..<index + length].joined(separator: " ")] { return category }
            }
        }
        return nil
    }

    /// Every word in the list, normalized, with its category.
    public static let wordIndex: [String: BuiltInCategory] = {
        var index: [String: BuiltInCategory] = [:]
        for line in wordList.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, let category = BuiltInCategory(rawValue: parts[0].trimmingCharacters(in: .whitespaces)) else { continue }
            for term in parts[1].split(separator: ",") {
                let key = normalize(String(term))
                if !key.isEmpty, index[key] == nil { index[key] = category }
            }
        }
        return index
    }()

    /// English and Macedonian, Latin and Cyrillic. One category per line, terms comma-separated.
    static let wordList = """
    food: dinner, lunch, breakfast, brunch, restaurant, pizza, burger, sandwich, gyros, souvlaki, food, meal, snack, \
    bakery, dessert, ice cream, taverna, grill, \
    vecera, rucek, pojadok, restoran, pica, hrana, burek, sendvic, pekara, kifla, palacinki, sladoled, skara, kebapi, \
    вечера, ручек, појадок, ресторан, пица, храна, бурек, сендвич, пекара, кифла, палачинки, сладолед, скара, кебапи
    drinks: coffee, cafe, beer, beers, wine, drinks, drink, bar, cocktail, cocktails, tea, juice, water, \
    kafe, kafence, pivo, piva, vino, pijalok, pijaloci, caj, sok, voda, koktel, rakija, \
    кафе, кафенце, пиво, пива, вино, пијалок, пијалоци, чај, сок, вода, коктел, ракија, бар
    transport: gas, fuel, petrol, diesel, taxi, uber, bus, train, flight, plane, ferry, parking, toll, tolls, \
    metro, tram, car rental, rent a car, \
    gorivo, benzin, dizel, taksi, avtobus, voz, avion, trajekt, patarina, naplatna, \
    гориво, бензин, дизел, такси, автобус, воз, авион, трајект, паркинг, патарина, наплатна
    accommodation: hotel, hostel, apartment, airbnb, booking, room, accommodation, villa, camping, motel, \
    apartman, smestuvanje, soba, sobi, kamp, vila, nokevanje, \
    хотел, хостел, апартман, сместување, соба, соби, камп, вила, ноќевање
    groceries: groceries, supermarket, market, grocery, bread, milk, fruit, vegetables, \
    marketi, namirnici, leb, mleko, ovosje, zelencuk, pazar, vero, tinex, ramstore, lidl, billa, \
    маркет, маркети, супермаркет, намирници, леб, млеко, овошје, зеленчук, пазар, веро, тинекс
    activities: museum, tour, tickets, ticket, cinema, concert, beach, sunbeds, boat, kayak, diving, hike, skipass, \
    entrance, excursion, \
    muzej, tura, bileti, bilet, kino, koncert, plaza, lezalki, camec, brod, izlet, vlez, vleznica, skijanje, \
    музеј, тура, билети, билет, кино, концерт, плажа, лежалки, чамец, брод, излет, влез, влезница, скијање
    shopping: souvenirs, souvenir, clothes, shoes, gift, gifts, \
    suveniri, suvenir, obleka, cevli, podarok, podaroci, \
    сувенири, сувенир, облека, чевли, подарок, подароци
    """

    /// Macedonian Cyrillic in Latin, plus the Serbian and Russian letters friends might type.
    static let cyrillic: [Character: String] = [
        "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "ѓ": "g", "е": "e", "ж": "z", "з": "z", "ѕ": "dz",
        "и": "i", "ј": "j", "к": "k", "л": "l", "љ": "lj", "м": "m", "н": "n", "њ": "nj", "о": "o", "п": "p",
        "р": "r", "с": "s", "т": "t", "ќ": "k", "у": "u", "ф": "f", "х": "h", "ц": "c", "ч": "c", "џ": "dz",
        "ш": "s", "ђ": "dj", "ћ": "c", "й": "j", "ы": "y", "э": "e", "ю": "ju", "я": "ja", "ё": "e", "ь": "", "ъ": "",
    ]
}
