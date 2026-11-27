import DelimeCore
import Foundation
import Testing
@testable import Delime

@MainActor @Suite struct PurchaseFormTests {
    let ana = UUID(), marko = UUID(), eva = UUID()
    var context: PurchaseForm.Context {
        PurchaseForm.Context(people: [ana, marko, eva], currency: "EUR",
                             rates: RateTable(home: "MKD", rates: ["EUR": Decimal(string: "61.5")!]))
    }

    func form(_ amount: String) -> PurchaseForm {
        var form = PurchaseForm(currency: "EUR", payer: ana, people: [ana, marko, eva])
        form.amountText = amount
        return form
    }

    @Test func theTypicalPurchaseNeedsOnlyTheAmount() throws {
        let draft = try #require(form("10").draft(context))
        #expect(draft.amount == eur(1000))
        #expect(draft.payers == [Portion(personID: ana, amountMinor: 1000)])
        #expect(draft.splits.map(\.amountMinor) == [334, 333, 333])
        #expect(draft.splitMode == .equal)
        #expect(draft.rateToTrip == nil)
    }

    @Test func aZeroPercentLeavesThatPersonOut() throws {
        var percent = form("10")
        percent.switchMode(to: .percent, context: context)
        percent.percentTexts = [ana: "50", marko: "50", eva: "0"]
        #expect(try #require(percent.draft(context)).splits.map(\.amountMinor) == [500, 500])
    }

    @Test func aRateAboveOneThousandHasNoGroupingToMisread() throws {
        var form = PurchaseForm(currency: "EUR", payer: ana, people: [ana])
        form.amountText = "10000"
        form.currency = "KRW"
        let krw = PurchaseForm.Context(people: [ana], currency: "EUR", rates: RateTable(home: "EUR", rates: ["KRW": Decimal(string: "0.00068")!]))
        for locale in ["en_US", "mk_MK"] {
            let shown = form.rateDisplay(krw, locale: Locale(identifier: locale))
            #expect(CurrencyConverter.parseRate(shown).map { $0 > 1000 && $0 < 2000 } == true, "\(locale): \(shown) reads back")
        }
    }

    @Test func saysWhatIsOff() {
        #expect(form("").problem(context) == .noAmount)
        var payers = form("20")
        payers.payers = [.init(personID: ana, text: "5"), .init(personID: marko, text: "3")]
        #expect(payers.problem(context) == .payersLeft(eur(1200)))
        payers.payers[1].text = "18"
        #expect(payers.problem(context) == .payersOver(eur(300)))
        var nobody = form("20")
        nobody.included = []
        #expect(nobody.problem(context) == .nobodyInSplit)
        var noPeople = form("20")
        noPeople.payers = []
        #expect(noPeople.problem(PurchaseForm.Context(people: [], currency: "EUR", rates: context.rates)) == .noPeople)
    }

    @Test func exactPercentAndSharesReconcile() throws {
        var exact = form("10")
        exact.switchMode(to: .exact, context: context)
        #expect(exact.exactTexts[ana]?.replacingOccurrences(of: ",", with: ".") == "3.34")
        exact.exactTexts = [ana: "6", marko: "3"]
        #expect(exact.problem(context) == .splitLeft(eur(100)))
        exact.exactTexts[eva] = "1"
        #expect(try #require(exact.draft(context)).splits.map(\.amountMinor) == [600, 300, 100])

        var percent = form("10")
        percent.switchMode(to: .percent, context: context)
        #expect(percent.percentTexts[ana]?.replacingOccurrences(of: ",", with: ".") == "33.34")
        percent.percentTexts = [ana: "50", marko: "40"]
        #expect(percent.problem(context) == .percentTotal(basisPoints: 9000))
        percent.percentTexts[eva] = "10"
        let percentDraft = try #require(percent.draft(context))
        #expect(percentDraft.splits.map(\.amountMinor) == [500, 400, 100])
        #expect(percentDraft.splits.map(\.weight) == [5000, 4000, 1000])

        var shares = form("10")
        shares.switchMode(to: .shares, context: context)
        shares.shareTexts = [ana: "2", marko: "1", eva: "0"]
        let sharesDraft = try #require(shares.draft(context))
        #expect(sharesDraft.splits.map(\.amountMinor) == [667, 333])
        #expect(sharesDraft.splits.map(\.personID) == [ana, marko], "a zero share leaves the split")
    }

    @Test func aPayerNeedntBeInTheSplit() throws {
        var gift = form("15.50")
        gift.included = [eva]
        let draft = try #require(gift.draft(context))
        #expect(draft.payers.map(\.personID) == [ana])
        #expect(draft.splits == [Portion(personID: eva, amountMinor: 1550)])
    }

    @Test func foreignCurrencyNeedsAndLocksARate() throws {
        var usd = form("10")
        usd.currency = "USD"
        #expect(usd.missingHomeRates(context) == ["USD"])
        #expect(usd.problem(context) == .missingRate("USD"))
        usd.homeRateTexts["USD"] = "57"
        let draft = try #require(usd.draft(context))
        #expect(draft.rateToTrip == Decimal(string: "0.9268292683"))
        #expect(usd.tripAmount(context) == eur(927))

        var mkd = form("1230")
        mkd.currency = "MKD"
        #expect(mkd.missingHomeRates(context).isEmpty)
        #expect(mkd.tripAmount(context) == eur(2000))
        #expect(mkd.rateIsInverted(context), "shown as 1 EUR = 61,5 ден")
        #expect(mkd.rateDisplay(context, locale: Locale(identifier: "en_GB")) == "61.5")
        mkd.rateInput = "62"
        #expect(mkd.tripAmount(context) == eur(1984), "a typed rate wins, in the direction shown")
        #expect(mkd.rateToTrip(context) == Decimal(string: "0.01612903226"))
        mkd.rateInput = "abc"
        #expect(mkd.problem(context) == .missingRate("MKD"))

        // A locked rate stays exactly as saved until it's edited.
        var locked = form("1230")
        locked.currency = "MKD"
        locked.lockedRate = "0.01626"
        #expect(locked.rateToTrip(context) == Decimal(string: "0.01626"))
        #expect(locked.tripAmount(context) == eur(2000))
    }

    @Test func importedEqualSplitIsKeptUntilTotalOrPeopleChange() throws {
        var edited = form("10")
        // Imported as 333/334/333: the equal split in another order.
        let stored = [Portion(personID: ana, amountMinor: 333), Portion(personID: marko, amountMinor: 334), Portion(personID: eva, amountMinor: 333)]
        edited.original = .init(amount: eur(1000), splits: stored)
        edited.name = "Renamed"
        #expect(try #require(edited.draft(context)).splits == stored)
        edited.amountText = "10.01"
        #expect(try #require(edited.draft(context)).splits.map(\.amountMinor) == [334, 334, 333])
        edited.amountText = "10"
        edited.included = [ana, marko]
        #expect(try #require(edited.draft(context)).splits.map(\.amountMinor) == [500, 500])
    }
}
