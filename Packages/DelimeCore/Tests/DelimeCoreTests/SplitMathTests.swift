import Foundation
import Testing
@testable import DelimeCore

private func sum(_ values: [Int64]) -> Int64 { values.reduce(0, +) }

/// Ported from the Flutter app's `test/utils/split_test.dart` and the `splitEqually` cases of `money_test.dart`.
@Suite struct SplitMathTests {
    // MARK: allocateByWeights

    @Test func distributesProportionallyAndSumsToTheTotal() {
        #expect(SplitMath.allocate(1000, weights: [1, 1]) == [500, 500])
        #expect(SplitMath.allocate(1000, weights: [3, 1]) == [750, 250])
    }

    @Test func handsLeftoverUnitsToTheLargestRemainders() {
        #expect(SplitMath.allocate(1000, weights: [1, 1, 1]) == [334, 333, 333])
        #expect(sum(SplitMath.allocate(100, weights: [1, 1, 1])) == 100)
    }

    @Test func equalWeightsMatchTheEqualSplit() {
        #expect(SplitMath.allocate(7, weights: [1, 1, 1]) == [3, 2, 2])
    }

    @Test func allZeroForNonPositiveTotalWeight() {
        #expect(SplitMath.allocate(1000, weights: [0, 0]) == [0, 0])
    }

    @Test func emptyWeightsYieldEmpty() {
        #expect(SplitMath.allocate(1000, weights: []).isEmpty)
    }

    @Test func weightedSharesAlwaysReconcile() {
        for total: Int64 in [0, 1, 7, 99, 100, 101, 1000, 1234, 99999] {
            for weights: [Int64] in [[1], [1, 1], [1, 2], [2, 3, 5], [1, 1, 1, 1, 1, 1, 1], [5, 1, 1]] {
                let parts = SplitMath.allocate(total, weights: weights)
                #expect(parts.count == weights.count)
                #expect(sum(parts) == total, "total=\(total) weights=\(weights)")
                #expect(parts.allSatisfy { $0 >= 0 })
            }
        }
    }

    @Test func tiesGoToTheEarlierPerson() {
        // Equal remainders: the leftover units go to the earliest people.
        #expect(SplitMath.allocate(101, weights: [1, 1, 1]) == [34, 34, 33])
        #expect(SplitMath.allocate(2, weights: [1, 1, 1]) == [1, 1, 0])
    }

    @Test func hugeTotalsDontOverflow() {
        let parts = SplitMath.allocate(900_000_000_000_000, weights: [300_000_000_000_000, 600_000_000_000_000])
        #expect(parts == [300_000_000_000_000, 600_000_000_000_000])
    }

    // MARK: byShares

    @Test func sharesNonDivisibleTotalReconcilesExactly() {
        let parts = SplitMath.byShares(1000, shares: [1, 1, 1])
        #expect(sum(parts) == 1000)
        #expect(parts == [334, 333, 333])
    }

    @Test func sharesOfDifferentSizesSplitProportionally() {
        #expect(SplitMath.byShares(600, shares: [1, 2, 3]) == [100, 200, 300])
    }

    // MARK: byPercent (basis points)

    @Test func evenThirdsReconcileToTheCent() {
        #expect(sum(SplitMath.byPercent(1000, basisPoints: [3333, 3333, 3334])) == 1000)
    }

    @Test func fiftyFiftyOfAnOddTotalGivesTheLeftoverToTheFirst() {
        #expect(SplitMath.byPercent(101, basisPoints: [5000, 5000]) == [51, 50])
    }

    @Test func unevenPercentagesReconcileExactly() {
        #expect(SplitMath.byPercent(1000, basisPoints: [1000, 2000, 7000]) == [100, 200, 700])
    }

    // MARK: equal (Money.splitEqually)

    @Test func equalLeftoverFromTheTop() {
        #expect(SplitMath.equal(1000, count: 3) == [334, 333, 333])
        #expect(SplitMath.equal(7, count: 3) == [3, 2, 2])
        #expect(SplitMath.equal(5, count: 2) == [3, 2])
        #expect(sum(SplitMath.equal(9999, count: 7)) == 9999)
    }

    @Test func equalDividesEvenlyWhenPossible() {
        #expect(SplitMath.equal(100, count: 4) == [25, 25, 25, 25])
    }

    @Test func equalPartsAlwaysSumBack() {
        for total: Int64 in [0, 1, 99, 100, 1000, 9999] {
            for n in [1, 2, 3, 4, 7] {
                let parts = SplitMath.equal(total, count: n)
                #expect(parts.count == n)
                #expect(sum(parts) == total, "total=\(total) n=\(n)")
            }
        }
    }

    @Test func equalZeroTotalAndBadCounts() {
        #expect(SplitMath.equal(0, count: 3) == [0, 0, 0])
        #expect(SplitMath.equal(100, count: 0).isEmpty)
        #expect(SplitMath.equal(100, count: -1).isEmpty)
    }

    @Test func wholeDenarsSplitEqually() {
        #expect(SplitMath.equal(1000, count: 3) == [334, 333, 333]) // 1000 ден ÷ 3
        #expect(SplitMath.equal(1230, count: 2) == [615, 615])
    }

    // MARK: equal-split inference (import)

    @Test func recognizesAnEqualSplitInAnyOrder() {
        #expect(SplitMath.isEqualSplit([333, 334, 333], total: 1000))
        #expect(SplitMath.isEqualSplit([2250, 2250, 2250, 2250], total: 9000))
        #expect(!SplitMath.isEqualSplit([335, 333, 332], total: 1000))
        #expect(!SplitMath.isEqualSplit([500, 400], total: 1000))
        #expect(!SplitMath.isEqualSplit([], total: 0))
    }
}

/// Converted totals allocated to people by largest remainder, so trip balances always sum to zero.
@Suite struct ConversionAllocationTests {
    let ana = UUID(), marko = UUID(), eva = UUID()

    @Test func sameCurrencyIsTheIdentity() {
        let portions = [Portion(personID: ana, amountMinor: 334), Portion(personID: marko, amountMinor: 333), Portion(personID: eva, amountMinor: 333)]
        #expect(SplitMath.reallocate(portions, to: 1000) == [334, 333, 333])
    }

    @Test func mkdIntoEURSumsExactly() {
        // 1000 ден split 334/333/333, converted at 0.01626016260 → €16.26.
        let total = CurrencyConverter.convert(Money(minorUnits: 1000, currency: "MKD"), rate: Decimal(string: "0.01626016260")!, to: "EUR")!
        #expect(total.minorUnits == 1626)
        let parts = SplitMath.reallocate([
            Portion(personID: ana, amountMinor: 334), Portion(personID: marko, amountMinor: 333), Portion(personID: eva, amountMinor: 333),
        ], to: total.minorUnits)
        #expect(parts == [543, 542, 541])
        #expect(parts.reduce(0, +) == 1626)
    }

    @Test func jpyAndKWDAndMKDTripsBalanceToZero() {
        let people = [ana, marko, eva]
        for (currency, trip, rate) in [("EUR", "JPY", "161.37"), ("EUR", "KWD", "0.3297"), ("USD", "MKD", "57.3"), ("JPY", "EUR", "0.00619")] {
            var costs: [CostShares] = []
            for total: Int64 in [1, 99, 1000, 12345, 777_777] {
                let money = Money(minorUnits: total, currency: currency)
                let tripTotal = CurrencyConverter.convert(money, rate: Decimal(string: rate)!, to: trip)!.minorUnits
                let splits = zip(people, SplitMath.equal(total, count: 3)).map { Portion(personID: $0, amountMinor: $1) }
                let payers = [Portion(personID: ana, amountMinor: total - 1), Portion(personID: eva, amountMinor: 1)]
                let cost = CostShares(payers: payers, splits: splits, tripAmountMinor: tripTotal)
                #expect(cost.payers.reduce(0) { $0 + $1.amountMinor } == tripTotal)
                #expect(cost.splits.reduce(0) { $0 + $1.amountMinor } == tripTotal)
                costs.append(cost)
            }
            let balances = SettlementService.balances(people: people, costs: costs)
            #expect(balances.reduce(0) { $0 + $1.net } == 0, "\(currency) → \(trip)")
        }
    }
}
