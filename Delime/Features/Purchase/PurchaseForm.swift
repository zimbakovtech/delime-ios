import DelimeCore
import Foundation

/// What the purchase editor holds while typing (SPEC §5.4), and the rules that turn it into a
/// `Ledger.PurchaseDraft`: amount, rates, payers and the four split modes. Kept as a draft when the
/// sheet is swiped away.
struct PurchaseForm: Equatable {
    struct PayerLine: Equatable, Identifiable {
        var personID: UUID
        /// Ignored while there's one payer: they paid it all.
        var text = ""
        var id: UUID { personID }
    }

    /// The split as saved before editing, kept while the total and the people don't change, so
    /// editing an imported purchase's name never moves a cent.
    struct Original: Equatable {
        var amount: Money
        var splits: [Portion]
    }

    /// The trip the purchase belongs to.
    struct Context {
        var people: [UUID]
        var currency: String
        var rates: RateTable
    }

    var amountText = ""
    var currency: String
    /// The rate locked on an earlier save (canonical text), kept exactly unless the owner edits it.
    var lockedRate: String?
    /// What's typed in the rate field, in the direction it's shown (`rateIsInverted`); nil while untouched.
    var rateInput: String?
    /// "1 USD = ___ ден" for a currency without a typed rate; saved to Settings with the purchase.
    var homeRateTexts: [String: String] = [:]
    var name = ""
    var categoryID: UUID?
    /// The owner chose a category: suggestions stop replacing it.
    var categoryPicked = false
    var date = Date.now
    var note = ""
    var payers: [PayerLine]
    var splitMode: SplitMode = .equal
    /// Equal split: who shares it.
    var included: Set<UUID>
    var exactTexts: [UUID: String] = [:]
    var percentTexts: [UUID: String] = [:]
    var shareTexts: [UUID: String] = [:]
    var receiptFileNames: [String] = []
    var source: PurchaseSource = .manual
    var original: Original?

    init(currency: String, payer: UUID?, people: [UUID]) {
        self.currency = currency
        self.payers = payer.map { [PayerLine(personID: $0)] } ?? []
        self.included = Set(people)
    }

    // MARK: - Amount and rates

    var digits: Int { CurrencyInfo.digits(for: currency) }

    var amount: Money? {
        guard !amountText.isEmpty, let value = Decimal(string: amountText, locale: Locale(identifier: "en_US_POSIX")),
              let money = Money(decimal: value, currency: currency), money.minorUnits > 0 else { return nil }
        return money
    }

    /// Typed home rates on top of the saved ones.
    func rates(_ context: Context) -> RateTable {
        var table = context.rates
        for (code, text) in homeRateTexts {
            if let rate = CurrencyConverter.parseRate(text) { table.rates[code] = rate }
        }
        return table
    }

    /// Currencies that need "1 X = ___ <home>" before Save.
    func missingHomeRates(_ context: Context) -> [String] {
        guard currency != context.currency, lockedRate == nil, rateInput == nil else { return [] }
        return [currency, context.currency].filter { context.rates.homeRate(of: $0) == nil }
    }

    /// 1 unit of the purchase currency in trip currency; nil for the trip currency or when unknown.
    func rateToTrip(_ context: Context) -> Decimal? {
        guard currency != context.currency else { return nil }
        if let rateInput {
            guard let typed = CurrencyConverter.parseRate(rateInput) else { return nil }
            return rateIsInverted(context) ? (1 / typed).rounded(significantDigits: 10) : typed
        }
        return baseRate(context)
    }

    /// The rate before any typing: the locked one, else from the typed rates.
    func baseRate(_ context: Context) -> Decimal? {
        lockedRate.flatMap(CurrencyConverter.parseRate) ?? rates(context).rate(from: currency, to: context.currency)
    }

    /// Shown as "1 EUR = 61,5 ден" (trip currency first) when a purchase unit is worth less than a
    /// trip unit, so the number reads like the rate the owner typed.
    func rateIsInverted(_ context: Context) -> Bool {
        (baseRate(context) ?? 1) < 1
    }

    /// The rate in the shown direction, locale-formatted to 6 significant digits. No grouping: the
    /// field is edited, and `parseRate` reads a "," as the decimal point ("1,470.59" would be 1.47).
    func rateDisplay(_ context: Context, locale: Locale = .current) -> String {
        guard let rate = baseRate(context), rate > 0 else { return "" }
        let shown = rateIsInverted(context) ? 1 / rate : rate
        return shown.formatted(.number.precision(.significantDigits(1...6)).grouping(.never).locale(locale))
    }

    func tripAmount(_ context: Context) -> Money? {
        guard let amount else { return nil }
        guard currency != context.currency else { return amount }
        return rateToTrip(context).flatMap { CurrencyConverter.convert(amount, rate: $0, to: context.currency) }
    }

    // MARK: - Payers and split

    func payerPortions(total: Money) -> [Portion]? {
        if payers.count == 1 { return [Portion(personID: payers[0].personID, amountMinor: total.minorUnits)] }
        guard !payers.isEmpty else { return nil }
        var portions: [Portion] = []
        for line in payers {
            guard let minor = minor(line.text) else { return nil }
            portions.append(Portion(personID: line.personID, amountMinor: minor))
        }
        return portions
    }

    /// The split in the people's order. nil when a typed value can't be read.
    func splitPortions(total: Money, context: Context) -> [Portion]? {
        switch splitMode {
        case .equal:
            let people = context.people.filter(included.contains)
            if let original, original.amount == total, Set(original.splits.map(\.personID)) == Set(people),
               SplitMath.isEqualSplit(original.splits.map(\.amountMinor), total: total.minorUnits) {
                return original.splits
            }
            return zip(people, SplitMath.equal(total.minorUnits, count: people.count)).map { Portion(personID: $0, amountMinor: $1) }
        case .exact:
            var portions: [Portion] = []
            for id in context.people {
                guard let text = exactTexts[id], !text.isEmpty else { continue }
                guard let value = minor(text) else { return nil }
                if value > 0 { portions.append(Portion(personID: id, amountMinor: value)) }
            }
            return portions
        case .percent:
            // Every typed value must read; a 0 leaves that person out, as in Shares (DECISIONS #39).
            guard context.people.allSatisfy({ (percentTexts[$0] ?? "").isEmpty || basisPoints(percentTexts[$0]) != nil }) else { return nil }
            let weights = context.people.compactMap { id in basisPoints(percentTexts[id]).map { (id, $0) } }.filter { $0.1 > 0 }
            return zip(weights, SplitMath.byPercent(total.minorUnits, basisPoints: weights.map(\.1))).map {
                Portion(personID: $0.0, amountMinor: $1, weight: $0.1)
            }
        case .shares:
            var weights: [(UUID, Int64)] = []
            for id in context.people {
                guard let text = shareTexts[id], !text.isEmpty else { continue }
                guard let value = Int64(text), value >= 0 else { return nil }
                if value > 0 { weights.append((id, value)) }
            }
            return zip(weights, SplitMath.byShares(total.minorUnits, shares: weights.map(\.1))).map {
                Portion(personID: $0.0, amountMinor: $1, weight: $0.1)
            }
        }
    }

    /// Percent text ("33.33") in basis points; nil when unreadable or more than 2 decimals.
    func basisPoints(_ text: String?) -> Int64? {
        guard let text, !text.isEmpty else { return nil }
        let normalized = text.replacingOccurrences(of: ",", with: ".")
        guard normalized.wholeMatch(of: /[0-9]{1,3}(\.[0-9]{1,2})?/) != nil,
              let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return (value * 100).roundedToInt64
    }

    /// Typed amount in the purchase currency's minor units.
    func minor(_ text: String) -> Int64? {
        let normalized = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard !normalized.isEmpty, normalized.wholeMatch(of: /[0-9]*(\.[0-9]*)?/) != nil,
              let value = Decimal(string: normalized == "." ? "0" : normalized, locale: Locale(identifier: "en_US_POSIX")),
              let money = Money(decimal: value, currency: currency), money.decimalValue == value else { return nil }
        return money.minorUnits
    }

    // MARK: - Checks

    enum Problem: Equatable {
        case noPeople
        case noAmount
        case missingRate(String)
        case noPayer
        case payersLeft(Money), payersOver(Money), payersUnreadable
        case nobodyInSplit
        case splitLeft(Money), splitOver(Money), splitUnreadable
        case percentTotal(basisPoints: Int64)
    }

    /// The first thing keeping Save disabled, or nil when it can save.
    func problem(_ context: Context) -> Problem? {
        guard !context.people.isEmpty else { return .noPeople }
        guard let amount else { return .noAmount }
        if let code = missingHomeRates(context).first(where: { homeRateTexts[$0].flatMap(CurrencyConverter.parseRate) == nil }) {
            return .missingRate(code)
        }
        if currency != context.currency, tripAmount(context) == nil { return .missingRate(currency) }
        guard !payers.isEmpty else { return .noPayer }
        guard let paid = payerPortions(total: amount) else { return .payersUnreadable }
        let paidSum = paid.reduce(0) { $0 + $1.amountMinor }
        if paidSum < amount.minorUnits { return .payersLeft(Money(minorUnits: amount.minorUnits - paidSum, currency: currency)) }
        if paidSum > amount.minorUnits { return .payersOver(Money(minorUnits: paidSum - amount.minorUnits, currency: currency)) }
        if splitMode == .percent {
            let total = context.people.compactMap { basisPoints(percentTexts[$0]) }.reduce(0, +)
            if total != 10_000 { return .percentTotal(basisPoints: total) }
        }
        guard let split = splitPortions(total: amount, context: context) else { return .splitUnreadable }
        guard !split.isEmpty else { return .nobodyInSplit }
        let shared = split.reduce(0) { $0 + $1.amountMinor }
        if shared < amount.minorUnits { return .splitLeft(Money(minorUnits: amount.minorUnits - shared, currency: currency)) }
        if shared > amount.minorUnits { return .splitOver(Money(minorUnits: shared - amount.minorUnits, currency: currency)) }
        return nil
    }

    func draft(_ context: Context) -> Ledger.PurchaseDraft? {
        guard problem(context) == nil, let amount, let payers = payerPortions(total: amount),
              let splits = splitPortions(total: amount, context: context) else { return nil }
        var draft = Ledger.PurchaseDraft(amount: amount)
        draft.name = name
        draft.rateToTrip = rateToTrip(context)
        draft.date = date
        draft.note = note
        draft.splitMode = splitMode
        draft.payers = payers
        draft.splits = splits
        draft.categoryID = categoryID
        draft.source = source
        draft.receiptFileNames = receiptFileNames
        return draft
    }

    // MARK: - Editing

    /// A scan fills what it read; the owner confirms or fixes it before Save (SPEC §5.6).
    mutating func apply(_ scan: ReceiptScan) {
        if let total = scan.total {
            amountText = total.plainString
            currency = total.currency
            lockedRate = nil
            rateInput = nil
        }
        if let date = scan.date { self.date = date }
        if name.trimmed.isEmpty, let merchant = scan.merchant { name = merchant }
        receiptFileNames.append(scan.photoFileName)
        if original == nil { source = .scanned }
    }

    /// Switching modes starts from the current split, so nothing has to be typed twice.
    mutating func switchMode(to mode: SplitMode, context: Context) {
        let current = amount.flatMap { splitPortions(total: $0, context: context) } ?? []
        switch mode {
        case .equal:
            if !current.isEmpty { included = Set(current.map(\.personID)) }
        case .exact:
            exactTexts = Dictionary(uniqueKeysWithValues: current.map { ($0.personID, Self.editable(Money(minorUnits: $0.amountMinor, currency: currency))) })
        case .percent:
            let people = current.isEmpty ? context.people : current.map(\.personID)
            let parts = SplitMath.equal(10_000, count: people.count)
            percentTexts = Dictionary(uniqueKeysWithValues: zip(people, parts).map { ($0, Self.percentText($1)) })
        case .shares:
            let people = current.isEmpty ? context.people : current.map(\.personID)
            shareTexts = Dictionary(uniqueKeysWithValues: people.map { ($0, "1") })
        }
        splitMode = mode
    }

    static func percentText(_ basisPoints: Int64) -> String {
        editable(Money(minorUnits: basisPoints, currency: "EUR").plainString.replacingOccurrences(of: ".00", with: ""))
    }

    /// Text for a field, in the device's decimal separator ("12,50"); parsing takes "." or ",".
    static func editable(_ plain: String, locale: Locale = .current) -> String {
        plain.replacingOccurrences(of: ".", with: locale.decimalSeparator ?? ".")
    }

    static func editable(_ money: Money) -> String { editable(money.plainString) }

    /// The form for an existing purchase: its locked rate, payers and split as saved.
    init(_ purchase: Purchase) {
        let splits = purchase.splits
        self.init(currency: purchase.currencyCode, payer: nil, people: Set(splits.map(\.personID)).map { $0 })
        amountText = purchase.amount.plainString
        lockedRate = purchase.rateToTrip
        name = purchase.name
        categoryID = purchase.category?.id
        categoryPicked = true
        date = purchase.date
        note = purchase.note
        source = purchase.source
        payers = purchase.payers.map { PayerLine(personID: $0.personID, text: Self.editable(Money(minorUnits: $0.amountMinor, currency: purchase.currencyCode))) }
        splitMode = purchase.splitMode
        switch purchase.splitMode {
        case .equal: break
        case .exact:
            exactTexts = Dictionary(uniqueKeysWithValues: splits.map { ($0.personID, Self.editable(Money(minorUnits: $0.amountMinor, currency: purchase.currencyCode))) })
        case .percent:
            percentTexts = Dictionary(uniqueKeysWithValues: splits.map { ($0.personID, Self.percentText($0.weight ?? 0)) })
        case .shares:
            shareTexts = Dictionary(uniqueKeysWithValues: splits.map { ($0.personID, String($0.weight ?? 1)) })
        }
        receiptFileNames = purchase.receipts.sorted { $0.createdAt < $1.createdAt }.map(\.fileName)
        original = Original(amount: purchase.amount, splits: splits)
    }
}

extension Decimal {
    var roundedToInt64: Int64? {
        var value = self, result = Decimal()
        NSDecimalRound(&result, &value, 0, .plain)
        return NSDecimalNumber(decimal: result).int64Value
    }
}
