import Foundation

/// A trip member as the settlement code sees them.
public struct PersonRef: Hashable, Sendable {
    public var id: UUID
    public var name: String

    public init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }
}

/// One person's amount in trip currency.
public struct Share: Hashable, Sendable {
    public var personID: UUID
    public var amountMinor: Int64

    public init(personID: UUID, amountMinor: Int64) {
        self.personID = personID
        self.amountMinor = amountMinor
    }
}

/// One purchase in trip currency: who paid and who shares it. Order is kept (payers, then splits),
/// as the direct plan depends on it.
public struct CostShares: Hashable, Sendable {
    public var payers: [Share]
    public var splits: [Share]

    public init(payers: [Share], splits: [Share]) {
        self.payers = payers
        self.splits = splits
    }

    /// A purchase's payers and split (in its own currency) allocated to its trip-currency total by
    /// largest remainder, so both sides sum exactly to `tripAmountMinor`.
    public init(payers: [Portion], splits: [Portion], tripAmountMinor: Int64) {
        func shares(_ portions: [Portion]) -> [Share] {
            zip(portions, SplitMath.reallocate(portions, to: tripAmountMinor)).map {
                Share(personID: $0.personID, amountMinor: $1)
            }
        }
        self.init(payers: shares(payers), splits: shares(splits))
    }
}

/// A recorded payment ("Mark as paid") in trip currency.
public struct RecordedPayment: Hashable, Sendable {
    public var from: UUID
    public var to: UUID
    public var amountMinor: Int64

    public init(from: UUID, to: UUID, amountMinor: Int64) {
        self.from = from
        self.to = to
        self.amountMinor = amountMinor
    }
}

/// A person's totals in trip currency. `net` > 0: others owe them ("gets back"); < 0: they owe.
public struct Balance: Hashable, Sendable {
    public var personID: UUID
    public var paid: Int64
    public var share: Int64
    /// Paid out in recorded payments minus received in recorded payments.
    public var settled: Int64

    public init(personID: UUID, paid: Int64, share: Int64, settled: Int64 = 0) {
        self.personID = personID
        self.paid = paid
        self.share = share
        self.settled = settled
    }

    public var net: Int64 { paid - share + settled }
}

/// One payment in a plan: `from` pays `to`.
public struct Transfer: Hashable, Sendable {
    public var from: UUID
    public var to: UUID
    public var amountMinor: Int64

    public init(from: UUID, to: UUID, amountMinor: Int64) {
        self.from = from
        self.to = to
        self.amountMinor = amountMinor
    }
}

/// Balances and settle-up plans, ported exactly from the Flutter app's `SettlementService`.
public enum SettlementService {
    /// Every person in `people` order (even with no activity), with recorded payments folded in.
    public static func balances(people: [UUID], costs: [CostShares], payments: [RecordedPayment] = []) -> [Balance] {
        var paid: [UUID: Int64] = [:], share: [UUID: Int64] = [:], settled: [UUID: Int64] = [:]
        for cost in costs {
            for payer in cost.payers { paid[payer.personID, default: 0] += payer.amountMinor }
            for split in cost.splits { share[split.personID, default: 0] += split.amountMinor }
        }
        for payment in payments {
            settled[payment.from, default: 0] += payment.amountMinor
            settled[payment.to, default: 0] -= payment.amountMinor
        }
        return people.map { Balance(personID: $0, paid: paid[$0] ?? 0, share: share[$0] ?? 0, settled: settled[$0] ?? 0) }
    }

    /// The amount still to settle: the sum of positive balances.
    public static func toSettle(_ balances: [Balance]) -> Int64 {
        balances.reduce(0) { $0 + max($1.net, 0) }
    }

    /// The plan the Settle up screen shows. People are ordered as the Android app loaded them
    /// (`NameOrder`), which decides ties.
    public static func plan(people: [PersonRef], costs: [CostShares], payments: [RecordedPayment], simplify: Bool) -> [Transfer] {
        let order = NameOrder.sorted(people).map(\.id)
        if simplify {
            return simplifiedPlan(balances(people: order, costs: costs, payments: payments))
        }
        return directPlan(order: order, costs: costs, payments: payments)
    }

    /// "Simplify debts" on: repeatedly match the biggest debtor with the biggest creditor, pay the
    /// smaller of the two, drop whoever reaches zero. Each round re-sorts by amount, keeping the
    /// current order for ties (Dart's insertion sort is stable below 33 elements).
    public static func simplifiedPlan(_ balances: [Balance]) -> [Transfer] {
        struct Node { let id: UUID; var amount: Int64 }
        var creditors = balances.filter { $0.net > 0 }.map { Node(id: $0.personID, amount: $0.net) }
        var debtors = balances.filter { $0.net < 0 }.map { Node(id: $0.personID, amount: -$0.net) }
        func stableSortDescending(_ nodes: inout [Node]) {
            nodes = nodes.enumerated()
                .sorted { $0.element.amount != $1.element.amount ? $0.element.amount > $1.element.amount : $0.offset < $1.offset }
                .map(\.element)
        }

        var transfers: [Transfer] = []
        while !creditors.isEmpty && !debtors.isEmpty {
            stableSortDescending(&creditors)
            stableSortDescending(&debtors)
            let amount = min(creditors[0].amount, debtors[0].amount)
            transfers.append(Transfer(from: debtors[0].id, to: creditors[0].id, amountMinor: amount))
            creditors[0].amount -= amount
            debtors[0].amount -= amount
            if creditors[0].amount == 0 { creditors.removeFirst() }
            if debtors[0].amount == 0 { debtors.removeFirst() }
        }
        return transfers
    }

    /// "Simplify debts" off: per purchase, the greedy plan on that purchase's own nets gives
    /// debtor → creditor edges; edges are summed per ordered pair, a recorded payment A → B adds
    /// B → A, and each unordered pair is netted (never routed through a third person). Largest first.
    public static func directPlan(order: [UUID], costs: [CostShares], payments: [RecordedPayment] = []) -> [Transfer] {
        var directed: [UUID: [UUID: Int64]] = [:]
        func add(_ from: UUID, _ to: UUID, _ amount: Int64) {
            guard amount != 0 else { return }
            directed[from, default: [:]][to, default: 0] += amount
        }

        for cost in costs {
            // Each person's net within this purchase, in first-appearance order (payers, then splits).
            var ids: [UUID] = []
            var net: [UUID: Int64] = [:]
            for payer in cost.payers {
                if net[payer.personID] == nil { ids.append(payer.personID) }
                net[payer.personID, default: 0] += payer.amountMinor
            }
            for split in cost.splits {
                if net[split.personID] == nil { ids.append(split.personID) }
                net[split.personID, default: 0] -= split.amountMinor
            }
            let perPurchase = ids.map { id in
                let value = net[id] ?? 0
                return Balance(personID: id, paid: max(value, 0), share: max(-value, 0))
            }
            for transfer in simplifiedPlan(perPurchase) { add(transfer.from, transfer.to, transfer.amountMinor) }
        }
        for payment in payments { add(payment.to, payment.from, payment.amountMinor) }

        // Pairs in people order; anyone not in `order` (shouldn't happen) comes after, by id text.
        var involved = Set(directed.keys)
        for targets in directed.values { involved.formUnion(targets.keys) }
        let known = order.filter(involved.contains)
        let ids = known + involved.subtracting(known).sorted { $0.uuidString < $1.uuidString }

        var result: [Transfer] = []
        for i in ids.indices {
            for j in ids.indices where j > i {
                let x = ids[i], y = ids[j]
                let value = (directed[x]?[y] ?? 0) - (directed[y]?[x] ?? 0)
                if value > 0 { result.append(Transfer(from: x, to: y, amountMinor: value)) }
                if value < 0 { result.append(Transfer(from: y, to: x, amountMinor: -value)) }
            }
        }
        return result.enumerated()
            .sorted { $0.element.amountMinor != $1.element.amountMinor ? $0.element.amountMinor > $1.element.amountMinor : $0.offset < $1.offset }
            .map(\.element)
    }
}

/// The order the Android app loaded people in: SQLite `ORDER BY name COLLATE NOCASE` (ASCII letters
/// folded, then UTF-8 bytes, a shorter prefix first), then by id.
public enum NameOrder {
    public static func sorted(_ people: [PersonRef]) -> [PersonRef] {
        people.sorted { a, b in
            let order = compare(a.name, b.name)
            return order != 0 ? order < 0 : a.id.uuidString < b.id.uuidString
        }
    }

    /// SQLite's NOCASE collation: negative, zero or positive.
    public static func compare(_ a: String, _ b: String) -> Int {
        let x = Array(a.utf8), y = Array(b.utf8)
        for (p, q) in zip(x, y) {
            let fp = (65...90).contains(p) ? p + 32 : p
            let fq = (65...90).contains(q) ? q + 32 : q
            if fp != fq { return Int(fp) - Int(fq) }
        }
        return x.count - y.count
    }
}
