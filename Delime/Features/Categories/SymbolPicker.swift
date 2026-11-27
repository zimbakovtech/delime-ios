import SwiftUI

/// A curated, grouped grid of SF Symbols for a category, searchable by name and keywords,
/// drawn in the category's color. Picking one returns to the editor.
struct SymbolPicker: View {
    @Binding var selection: String
    let colorIndex: Int
    @State private var search = ""
    @ScaledMetric(relativeTo: .title2) private var tile: CGFloat = 52
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let groups = Self.groups(matching: search)
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: tile), spacing: Spacing.s)],
                alignment: .leading, spacing: Spacing.s
            ) {
                ForEach(groups) { group in
                    Section {
                        ForEach(group.choices, id: \.symbol, content: cell)
                    } header: {
                        Text(group.title)
                            .font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, Spacing.l)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
            .padding([.horizontal, .bottom], Spacing.l)
        }
        .background(Color(.systemGroupedBackground))
        .overlay {
            if groups.isEmpty { ContentUnavailableView.search(text: search) }
        }
        .searchable(text: $search, prompt: Text("Search symbols"))
        .navigationTitle("Symbol")
        .toolbarTitleDisplayMode(.inline)
    }

    private func cell(_ choice: SymbolChoice) -> some View {
        let selected = choice.symbol == selection
        return Button {
            selection = choice.symbol
            dismiss()
        } label: {
            Image(systemName: choice.symbol)
                .font(.title2)
                .foregroundStyle(CategoryPalette.fill(colorIndex))
                .frame(maxWidth: .infinity, minHeight: tile)
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: Radius.control, style: .continuous))
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                            .strokeBorder(Color.brand, lineWidth: 3)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(choice.name))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A curated symbol with a name for VoiceOver and words people search for ("gym", "rent").
struct SymbolChoice {
    let symbol: String
    let name: LocalizedStringResource
    let keywords: LocalizedStringResource

    init(_ symbol: String, _ name: LocalizedStringResource, _ keywords: LocalizedStringResource) {
        self.symbol = symbol
        self.name = name
        self.keywords = keywords
    }

    /// Lowercased words without accents, so "cafe" finds "café".
    var searchWords: [Substring] {
        "\(String(localized: name)) \(String(localized: keywords))"
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split { !$0.isLetter && !$0.isNumber }
    }
}

struct SymbolGroup: Identifiable {
    let title: LocalizedStringResource
    let choices: [SymbolChoice]
    var id: String { title.key }
    var symbols: [String] { choices.map(\.symbol) }
}

extension SymbolPicker {
    static let groups: [SymbolGroup] = [
        SymbolGroup(title: "Food & drink", choices: [
            SymbolChoice("cart.fill", "Groceries", "supermarket food market"),
            SymbolChoice("basket.fill", "Market", "basket groceries produce"),
            SymbolChoice("fork.knife", "Restaurant", "eating out food dinner lunch meal"),
            SymbolChoice("cup.and.saucer.fill", "Coffee", "café cup saucer espresso"),
            SymbolChoice("mug.fill", "Tea", "mug hot drink coffee"),
            SymbolChoice("takeoutbag.and.cup.and.straw.fill", "Takeaway", "fast food delivery takeout"),
            SymbolChoice("wineglass.fill", "Drinks", "wine bar alcohol beer"),
            SymbolChoice("birthday.cake.fill", "Bakery", "cake dessert sweets birthday"),
            SymbolChoice("carrot.fill", "Vegetables", "produce fruit greens"),
            SymbolChoice("waterbottle.fill", "Water", "bottle drinks"),
            SymbolChoice("popcorn.fill", "Snacks", "popcorn treats cinema"),
        ]),
        SymbolGroup(title: "Transport", choices: [
            SymbolChoice("tram.fill", "Public transport", "tram bus metro transit"),
            SymbolChoice("bus.fill", "Bus", "coach transit"),
            SymbolChoice("car.fill", "Car", "vehicle auto drive"),
            SymbolChoice("fuelpump.fill", "Fuel", "gas petrol diesel station"),
            SymbolChoice("bolt.car.fill", "Electric car", "ev charging"),
            SymbolChoice("parkingsign.circle.fill", "Parking", "garage"),
            SymbolChoice("bicycle", "Bike", "bicycle cycling"),
            SymbolChoice("scooter", "Scooter", "kick electric"),
            SymbolChoice("ferry.fill", "Ferry", "boat"),
            SymbolChoice("airplane", "Flights", "airplane plane travel"),
            SymbolChoice("car.side.fill", "Car rental", "rent hire"),
            SymbolChoice("train.side.front.car", "Train", "rail railway"),
        ]),
        SymbolGroup(title: "Home & bills", choices: [
            SymbolChoice("house.fill", "Home", "house rent mortgage"),
            SymbolChoice("building.2.fill", "Apartment", "flat rent building"),
            SymbolChoice("key.fill", "Rent", "key landlord lease deposit"),
            SymbolChoice("bolt.fill", "Electricity", "power bills utilities energy"),
            SymbolChoice("drop.fill", "Water bill", "utilities"),
            SymbolChoice("flame.fill", "Heating", "gas fire"),
            SymbolChoice("wifi", "Internet", "wifi broadband"),
            SymbolChoice("phone.fill", "Phone", "mobile plan"),
            SymbolChoice("repeat", "Subscriptions", "recurring monthly"),
            SymbolChoice("wrench.and.screwdriver.fill", "Repairs", "maintenance tools"),
        ]),
        SymbolGroup(title: "Shopping", choices: [
            SymbolChoice("bag.fill", "Shopping", "bag store"),
            SymbolChoice("handbag.fill", "Accessories", "handbag purse"),
            SymbolChoice("tshirt.fill", "Clothes", "clothing shirt fashion"),
            SymbolChoice("shoe.fill", "Shoes", "sneakers footwear"),
            SymbolChoice("gift.fill", "Gifts", "present birthday"),
            SymbolChoice("sofa.fill", "Furniture", "sofa couch"),
            SymbolChoice("iphone", "Devices", "iphone smartphone electronics"),
            SymbolChoice("laptopcomputer", "Computer", "laptop electronics"),
            SymbolChoice("headphones", "Audio", "headphones music"),
            SymbolChoice("eyeglasses", "Glasses", "optician eyewear"),
        ]),
        SymbolGroup(title: "Health & care", choices: [
            SymbolChoice("cross.case.fill", "Health", "medical doctor"),
            SymbolChoice("pills.fill", "Pharmacy", "medicine pills"),
            SymbolChoice("heart.fill", "Heart", "health love charity"),
            SymbolChoice("stethoscope", "Doctor", "medical checkup"),
            SymbolChoice("bandage.fill", "First aid", "bandage injury"),
            SymbolChoice("cross.vial.fill", "Lab tests", "blood test"),
            SymbolChoice("figure.run", "Sport", "running exercise fitness"),
            SymbolChoice("dumbbell.fill", "Gym", "fitness workout weights"),
            SymbolChoice("scissors", "Haircut", "barber hairdresser salon"),
            SymbolChoice("comb.fill", "Personal care", "comb beauty hair grooming"),
        ]),
        SymbolGroup(title: "Trips & fun", choices: [
            SymbolChoice("suitcase.fill", "Travel", "suitcase luggage trip"),
            SymbolChoice("bed.double.fill", "Accommodation", "hotel stay bed apartment"),
            SymbolChoice("beach.umbrella.fill", "Beach", "sunbeds holiday summer"),
            SymbolChoice("figure.hiking", "Activities", "hiking tours walking"),
            SymbolChoice("sailboat.fill", "Boat", "sailing trip"),
            SymbolChoice("figure.pool.swim", "Swimming", "pool water park"),
            SymbolChoice("tent.fill", "Camping", "tent campsite"),
            SymbolChoice("mountain.2.fill", "Outdoors", "mountain hiking ski"),
            SymbolChoice("camera.fill", "Photography", "camera photo"),
            SymbolChoice("ticket.fill", "Tickets", "events concert museum entrance"),
            SymbolChoice("building.columns.fill", "Museum", "sights culture"),
            SymbolChoice("party.popper.fill", "Party", "event celebration club"),
            SymbolChoice("music.note", "Music", "concert"),
            SymbolChoice("gamecontroller.fill", "Games", "gaming"),
        ]),
        SymbolGroup(title: "Money", choices: [
            SymbolChoice("banknote.fill", "Cash", "money"),
            SymbolChoice("creditcard.fill", "Card", "credit debit payment fees"),
            SymbolChoice("briefcase.fill", "Work", "job business"),
            SymbolChoice("doc.text.fill", "Documents", "visa paperwork fees"),
        ]),
        SymbolGroup(title: "Other", choices: [
            SymbolChoice("tag.fill", "Tag", "label custom"),
            SymbolChoice("square.grid.2x2.fill", "Other", "misc grid"),
            SymbolChoice("star.fill", "Favorites", "star special"),
            SymbolChoice("pawprint.fill", "Pets", "dog cat vet animals"),
            SymbolChoice("graduationcap.fill", "Education", "school university tuition courses"),
            SymbolChoice("book.fill", "Books", "reading study"),
            SymbolChoice("figure.2.and.child.holdinghands", "Family", "kids children"),
            SymbolChoice("person.2.fill", "Friends", "people social"),
            SymbolChoice("leaf.fill", "Garden", "plants nature"),
            SymbolChoice("globe.europe.africa.fill", "World", "abroad international"),
            SymbolChoice("shippingbox.fill", "Deliveries", "package shipping post"),
        ]),
    ]

    /// Groups with symbols whose name or keywords hold every query word. Whole words win, so
    /// "car" shows the car and not the card; prefixes cover a word still being typed ("caf").
    static func groups(matching query: String) -> [SymbolGroup] {
        let words = query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split { !$0.isLetter && !$0.isNumber }
        guard !words.isEmpty else { return groups }
        let exact = groups(with: words) { $0 == $1 }
        return exact.isEmpty ? groups(with: words) { $0.hasPrefix($1) } : exact
    }

    private static func groups(with words: [Substring], _ matches: (Substring, Substring) -> Bool) -> [SymbolGroup] {
        groups.compactMap { group in
            let choices = group.choices.filter { choice in
                let candidates = choice.searchWords
                return words.allSatisfy { word in candidates.contains { matches($0, word) } }
            }
            return choices.isEmpty ? nil : SymbolGroup(title: group.title, choices: choices)
        }
    }
}

#if DEBUG
#Preview {
    @Previewable @State var symbol = "cup.and.saucer.fill"
    NavigationStack { SymbolPicker(selection: $symbol, colorIndex: 11) }
}
#endif
