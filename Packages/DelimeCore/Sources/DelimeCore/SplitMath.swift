import Foundation

/// How a purchase is divided among people.
public enum SplitMode: String, Codable, Sendable, CaseIterable {
    case equal, exact, percent, shares
}

/// One person's part of a purchase, in the purchase's currency: what they paid, or their share.
/// `weight` keeps what was typed for Percent (basis points, 10 000 = 100%) and Shares.
public struct Portion: Codable, Hashable, Sendable {
    public var personID: UUID
    public var amountMinor: Int64
    public var weight: Int64?

    public init(personID: UUID, amountMinor: Int64, weight: Int64? = nil) {
        self.personID = personID
        self.amountMinor = amountMinor
        self.weight = weight
    }
}

/// Split math ported exactly from the Flutter app (`lib/utils/split.dart`, `Money.splitEqually`).
/// Every result sums exactly to the total.
public enum SplitMath {
    /// Equal split: leftover minor units go one per person from the top (10.00 ÷ 3 → 3.34, 3.33, 3.33).
    /// Empty for a non-positive count.
    public static func equal(_ total: Int64, count: Int) -> [Int64] {
        guard count > 0 else { return [] }
        let n = Int64(count)
        let base = total / n
        let remainder = total % n
        return (0..<n).map { base + ($0 < remainder ? 1 : 0) }
    }

    /// Distributes `total` in proportion to `weights`. Leftover units go to the largest fractional
    /// remainders, ties to the lower index. All zero when the weights don't sum above zero; empty
    /// for no weights. Weights must not be negative. Equal weights reproduce `equal`.
    public static func allocate(_ total: Int64, weights: [Int64]) -> [Int64] {
        guard !weights.isEmpty else { return [] }
        let totalWeight = weights.reduce(0, +)
        guard totalWeight > 0 else { return Array(repeating: 0, count: weights.count) }

        var parts: [Int64] = []
        var remainders: [Int64] = []
        for weight in weights {
            // Full width: a converted total times an amount can exceed Int64.
            let product = total.multipliedFullWidth(by: weight)
            let (quotient, remainder) = totalWeight.dividingFullWidth(product)
            parts.append(quotient)
            remainders.append(remainder)
        }
        let leftover = total - parts.reduce(0, +)
        let order = weights.indices.sorted { remainders[$0] != remainders[$1] ? remainders[$0] > remainders[$1] : $0 < $1 }
        for k in 0..<min(Int(max(leftover, 0)), order.count) {
            parts[order[k]] += 1
        }
        return parts
    }

    /// Split by whole-number weights.
    public static func byShares(_ total: Int64, shares: [Int64]) -> [Int64] {
        allocate(total, weights: shares)
    }

    /// Split by percentages in basis points (10 000 = 100%).
    public static func byPercent(_ total: Int64, basisPoints: [Int64]) -> [Int64] {
        allocate(total, weights: basisPoints)
    }

    /// True when `amounts` are exactly the equal split of `total` among that many people, in any order.
    public static func isEqualSplit(_ amounts: [Int64], total: Int64) -> Bool {
        guard !amounts.isEmpty, amounts.reduce(0, +) == total else { return false }
        return amounts.sorted(by: >) == equal(total, count: amounts.count)
    }

    /// `portions` re-expressed in another total by largest remainder: each portion's trip-currency
    /// value from a purchase's converted total. Identity when the totals are equal.
    public static func reallocate(_ portions: [Portion], to total: Int64) -> [Int64] {
        allocate(total, weights: portions.map { max($0.amountMinor, 0) })
    }
}
