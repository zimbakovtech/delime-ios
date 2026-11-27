import Foundation

/// A name and an amount in a purchase's currency, as a CSV row writes it (`Ana=22.50`).
public struct NamedAmount: Hashable, Sendable {
    public var name: String
    public var amountMinor: Int64

    public init(name: String, amountMinor: Int64) {
        self.name = name
        self.amountMinor = amountMinor
    }
}

public struct ImportedPurchase: Hashable, Sendable {
    public var date: Date
    public var name: String
    public var category: String
    /// In the row's currency.
    public var amount: Money
    /// 1 unit of `amount.currency` in trip currency; nil for the trip currency.
    public var rate: Decimal?
    public var tripAmountMinor: Int64
    public var payers: [NamedAmount]
    public var splits: [NamedAmount]
    /// Equal when the split is exactly the equal split among those people (any order), else exact.
    public var splitMode: SplitMode
    public var note: String

    public init(date: Date, name: String, category: String, amount: Money, rate: Decimal?, tripAmountMinor: Int64,
                payers: [NamedAmount], splits: [NamedAmount], splitMode: SplitMode, note: String) {
        self.date = date
        self.name = name
        self.category = category
        self.amount = amount
        self.rate = rate
        self.tripAmountMinor = tripAmountMinor
        self.payers = payers
        self.splits = splits
        self.splitMode = splitMode
        self.note = note
    }
}

public struct ImportedPayment: Hashable, Sendable {
    public var date: Date
    /// In the row's currency.
    public var amount: Money
    public var rate: Decimal?
    public var tripAmountMinor: Int64
    public var from: String
    public var to: String
    public var note: String

    public init(date: Date, amount: Money, rate: Decimal?, tripAmountMinor: Int64, from: String, to: String, note: String) {
        self.date = date
        self.amount = amount
        self.rate = rate
        self.tripAmountMinor = tripAmountMinor
        self.from = from
        self.to = to
        self.note = note
    }
}

public enum ResolvedEntry: Hashable, Sendable {
    case purchase(ImportedPurchase)
    case payment(ImportedPayment)

    public var date: Date {
        switch self {
        case .purchase(let p): p.date
        case .payment(let p): p.date
        }
    }

    public var tripAmountMinor: Int64 {
        switch self {
        case .purchase(let p): p.tripAmountMinor
        case .payment(let p): p.tripAmountMinor
        }
    }

    /// Every name the row mentions, in order.
    public var names: [String] {
        switch self {
        case .purchase(let p): (p.payers + p.splits).map(\.name)
        case .payment(let p): [p.from, p.to]
        }
    }
}

/// Why a row can't be imported as it is (KICKOFF §3.6).
public enum FixReason: Hashable, Sendable {
    case missingTrip
    case unknownKind(String)
    case unreadableDate
    case unreadableCurrency
    case unreadableAmount
    /// More fraction digits than the currency has, such as an MKD amount with deni.
    case tooManyDigits(currency: String)
    case unreadableRate
    case missingRate(currency: String)
    case unreadablePayers
    case unreadableSplit
    /// Payers sum minus amount, in the row's currency.
    case payersDontAddUp(difference: Money)
    case splitDoesntAddUp(difference: Money)
    /// A settlement needs exactly one payer and one receiver, two different people.
    case settlementPeople
}

/// Turns one purchase or settlement row into what Delime saves, or says why it can't.
public enum ImportResolver {
    public struct Context: Sendable {
        public var tripCurrency: String
        /// Whether the file's `rate` cells are "per this trip's currency" (false when a file adds to
        /// an existing trip in another currency).
        public var fileRatesApply: Bool
        public var rates: RateTable
        public var timeZone: TimeZone

        public init(tripCurrency: String, fileRatesApply: Bool = true, rates: RateTable, timeZone: TimeZone = .current) {
            self.tripCurrency = tripCurrency.uppercased()
            self.fileRatesApply = fileRatesApply
            self.rates = rates
            self.timeZone = timeZone
        }
    }

    public static func resolve(_ line: CSVLine, in context: Context) -> Result<ResolvedEntry, FixReason> {
        guard !line.trip.trimmingCharacters(in: .whitespaces).isEmpty else { return .failure(.missingTrip) }
        let kind = line.normalizedKind
        guard kind == "purchase" || kind == "settlement" else { return .failure(.unknownKind(line.kind)) }
        guard let date = DelimeCSV.date(line.date, timeZone: context.timeZone) else { return .failure(.unreadableDate) }
        let currency = line.currency.uppercased()
        guard CurrencyInfo.isKnown(currency) else { return .failure(.unreadableCurrency) }
        let amount: Money
        switch DelimeCSV.amount(line.amount, currency: currency) {
        case .money(let money) where money.minorUnits > 0: amount = money
        case .tooManyDigits: return .failure(.tooManyDigits(currency: currency))
        default: return .failure(.unreadableAmount)
        }

        // Rate and the trip-currency amount.
        var rate: Decimal?
        let tripAmount: Int64
        if currency == context.tripCurrency {
            tripAmount = amount.minorUnits
        } else {
            if !line.rate.isEmpty && context.fileRatesApply {
                guard let typed = CurrencyConverter.parseRate(line.rate) else { return .failure(.unreadableRate) }
                rate = typed
            } else {
                guard let derived = context.rates.rate(from: currency, to: context.tripCurrency) else {
                    return .failure(.missingRate(currency: currency))
                }
                rate = derived
            }
            guard let rate, let converted = CurrencyConverter.convert(amount, rate: rate, to: context.tripCurrency) else {
                return .failure(.unreadableRate)
            }
            tripAmount = converted.minorUnits
        }

        if kind == "settlement" {
            let from = portionNames(line.paidBy), to = portionNames(line.split)
            guard from.count == 1, to.count == 1, DelimeCSV.key(from[0]) != DelimeCSV.key(to[0]) else {
                return .failure(.settlementPeople)
            }
            // An amount written on the one payer or receiver must be the whole amount.
            for text in [line.paidBy, line.split] {
                if case .some(let parsed) = portions(text, total: amount), parsed.first?.amountMinor != amount.minorUnits {
                    return .failure(.settlementPeople)
                }
            }
            return .success(.payment(ImportedPayment(
                date: date, amount: amount, rate: rate, tripAmountMinor: tripAmount,
                from: from[0], to: to[0], note: line.note
            )))
        }

        guard let payers = portions(line.paidBy, total: amount) else { return .failure(.unreadablePayers) }
        let paid = payers.reduce(0) { $0 + $1.amountMinor }
        guard paid == amount.minorUnits else {
            return .failure(.payersDontAddUp(difference: Money(minorUnits: paid - amount.minorUnits, currency: currency)))
        }
        guard let splits = portions(line.split, total: amount) else { return .failure(.unreadableSplit) }
        let shared = splits.reduce(0) { $0 + $1.amountMinor }
        guard shared == amount.minorUnits else {
            return .failure(.splitDoesntAddUp(difference: Money(minorUnits: shared - amount.minorUnits, currency: currency)))
        }
        let category = line.category.isEmpty ? BuiltInCategory.other.name : line.category
        return .success(.purchase(ImportedPurchase(
            date: date, name: line.name, category: category, amount: amount, rate: rate, tripAmountMinor: tripAmount,
            payers: payers, splits: splits,
            splitMode: SplitMath.isEqualSplit(splits.map(\.amountMinor), total: amount.minorUnits) ? .equal : .exact,
            note: line.note
        )))
    }

    /// `Name=amount; Name=amount`, or names alone (`Ana; Marko; Eva`), which share `total` equally from
    /// the top. nil when unreadable: an empty list, mixed forms, a bad amount, an empty or repeated name.
    public static func portions(_ text: String, total: Money) -> [NamedAmount]? {
        let parts = text.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !parts.isEmpty else { return nil }
        let pairs = parts.map { part -> (name: String, amount: String?) in
            guard let equals = part.firstIndex(of: "=") else { return (part, nil) }
            return (part[..<equals].trimmingCharacters(in: .whitespaces), part[part.index(after: equals)...].trimmingCharacters(in: .whitespaces))
        }
        guard pairs.allSatisfy({ !$0.name.isEmpty }),
              Set(pairs.map { DelimeCSV.key($0.name) }).count == pairs.count else { return nil }
        if pairs.allSatisfy({ $0.amount == nil }) {
            return zip(pairs, SplitMath.equal(total.minorUnits, count: pairs.count)).map { NamedAmount(name: $0.name, amountMinor: $1) }
        }
        var result: [NamedAmount] = []
        for pair in pairs {
            guard let text = pair.amount else { return nil }
            // A part may be zero ("Ivan=0.00"); "above zero" applies to the row's amount.
            guard text.wholeMatch(of: /[0-9]+(\.[0-9]+)?/) != nil,
                  case .money(let money) = DelimeCSV.amount(text, currency: total.currency) else { return nil }
            result.append(NamedAmount(name: pair.name, amountMinor: money.minorUnits))
        }
        return result
    }

    /// The names in a `paid_by` or `split` cell, even when its amounts can't be read.
    public static func portionNames(_ text: String) -> [String] {
        text.split(separator: ";").compactMap { part in
            let name = (part.firstIndex(of: "=").map { part[..<$0] } ?? part).trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : name
        }
    }
}
