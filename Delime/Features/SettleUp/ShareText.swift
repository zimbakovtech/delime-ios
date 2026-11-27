import DelimeCore
import Foundation

/// Plain text for the group chat: the trip's plan and balances from Settle up, and one person's
/// breakdown from their screen. Shared only when the owner taps Share (SPEC §5.5).
enum ShareText {
    /// The trip, what was spent, who pays whom, then each person's balance and its parts.
    @MainActor static func settleUp(_ trip: Trip, locale: Locale = .current) -> String {
        let currency = trip.currencyCode
        func money(_ minor: Int64) -> String { MoneyText.string(Money(minorUnits: minor, currency: currency), locale: locale) }
        func name(_ id: UUID) -> String { trip.person(id)?.name ?? "" }

        var lines = [trip.name, String(localized: "\(money(trip.totalMinor)) spent"), ""]
        let plan = trip.plan
        if plan.isEmpty {
            lines.append(String(localized: "Everyone is settled"))
        } else {
            lines.append(String(localized: "Who pays whom"))
            lines += plan.map { String(localized: "\(name($0.from)) pays \(name($0.to)) \(money($0.amountMinor))") }
        }
        lines += ["", String(localized: "Balances")]
        for (person, balance) in zip(trip.sortedPeople, trip.balances) {
            let net = BalanceWords.net(balance.net, currency: currency, locale: locale)
            lines.append("\(person.name) \(net) (\(BalanceWords.details(balance, currency: currency, locale: locale).lowercasedFirst))")
        }
        return lines.joined(separator: "\n")
    }

    /// One person's balance, then every purchase they paid, their share of each one they're in, and
    /// their payments: the answer to "why do I owe this?".
    @MainActor static func person(_ person: Person, in trip: Trip, locale: Locale = .current) -> String {
        let currency = trip.currencyCode
        func money(_ minor: Int64) -> String { MoneyText.string(Money(minorUnits: minor, currency: currency), locale: locale) }
        func line(_ part: PersonPart) -> String {
            "\(part.purchase.displayName) · \(part.purchase.date.formatted(.dateTime.day().month(.abbreviated).locale(locale))) · \(money(part.amountMinor))"
        }

        let balance = trip.balance(of: person.id)
        let parts = trip.parts(of: person.id)
        var lines = ["\(person.name) · \(trip.name)",
                     BalanceWords.net(balance.net, currency: currency, locale: locale).uppercasedFirst,
                     BalanceWords.details(balance, currency: currency, locale: locale)]
        if !parts.paid.isEmpty {
            lines += ["", String(localized: "Paid \(money(balance.paid))")] + parts.paid.map(line)
        }
        if !parts.shares.isEmpty {
            lines += ["", String(localized: "Share \(money(balance.share))")] + parts.shares.map(line)
        }
        let payments = trip.payments(of: person.id)
        if !payments.isEmpty {
            lines += ["", String(localized: "Payments")]
            lines += payments.map { "\(String(localized: "\($0.from?.name ?? "") paid \($0.to?.name ?? "")")) · \(money($0.amountMinor))" }
        }
        return lines.joined(separator: "\n")
    }
}

/// A purchase and one person's trip-currency part of it (what they paid, or their share).
struct PersonPart: Identifiable {
    let purchase: Purchase
    let amountMinor: Int64
    var id: UUID { purchase.id }
}

extension Trip {
    func balance(of personID: UUID) -> Balance {
        balances.first { $0.personID == personID } ?? Balance(personID: personID, paid: 0, share: 0)
    }

    /// What the person paid and their share of each purchase, in trip currency, newest first.
    /// The parts add up to the balance's paid and share.
    func parts(of personID: UUID) -> (paid: [PersonPart], shares: [PersonPart]) {
        var paid: [PersonPart] = [], shares: [PersonPart] = []
        for purchase in purchases.sorted(by: { ($0.date, $0.createdAt) > ($1.date, $1.createdAt) }) {
            let costs = purchase.costShares
            let paidMinor = costs.payers.filter { $0.personID == personID }.reduce(0) { $0 + $1.amountMinor }
            let shareMinor = costs.splits.filter { $0.personID == personID }.reduce(0) { $0 + $1.amountMinor }
            if paidMinor != 0 { paid.append(PersonPart(purchase: purchase, amountMinor: paidMinor)) }
            if shareMinor != 0 { shares.append(PersonPart(purchase: purchase, amountMinor: shareMinor)) }
        }
        return (paid, shares)
    }

    /// Payments the person made or received, newest first.
    func payments(of personID: UUID) -> [Payment] {
        payments.filter { $0.from?.id == personID || $0.to?.id == personID }
            .sorted { ($0.date, $0.createdAt) > ($1.date, $1.createdAt) }
    }
}

extension String {
    var uppercasedFirst: String { prefix(1).uppercased() + dropFirst() }
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
