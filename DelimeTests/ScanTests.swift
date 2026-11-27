import DelimeCore
import Foundation
import Testing
@testable import Delime

private struct StubReceiptModel: ReceiptModel {
    let reading: ReceiptReading?
    func read(_ text: String) async -> ReceiptReading? { reading }
}

@MainActor @Suite(.serialized) struct ScanTests {
    @Test func withoutTheModelTheFallbackFindsTheTotalAndDate() async throws {
        let image = try #require(DemoData.sampleReceipt)
        let scan = try #require(await ReceiptReader.read(imageData: image, tripCurrency: "MKD", model: StubReceiptModel(reading: nil)))
        defer { ReceiptStore.delete(scan.photoFileName) }
        #expect(scan.total == Money(minorUnits: 4900, currency: "EUR"), "Vision text → the SYNOLO line, currency from EUR")
        #expect(scan.merchant == nil, "the name stays empty without the model")
        let expected = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 11, hour: 21, minute: 47))
        #expect(scan.date == expected)
        #expect(ReceiptStore.data(for: scan.photoFileName) != nil, "the scan is kept as a receipt photo")
    }

    @Test func theModelsReadingGoesThroughTheAmountParser() async throws {
        let image = try #require(DemoData.sampleReceipt)
        let reading = ReceiptReading(merchant: "Taverna To Limanaki", total: "49,00 €", currency: "", date: "11/09/2026")
        let scan = try #require(await ReceiptReader.read(imageData: image, tripCurrency: "MKD", model: StubReceiptModel(reading: reading)))
        defer { ReceiptStore.delete(scan.photoFileName) }
        #expect(scan.total == Money(minorUnits: 4900, currency: "EUR"))
        #expect(scan.merchant == "Taverna To Limanaki")
    }

    @Test func aTotalTheReceiptDoesntShowIsIgnored() async throws {
        let image = try #require(DemoData.sampleReceipt)
        let invented = ReceiptReading(merchant: "Taverna To Limanaki", total: "76,50 €", currency: "EUR", date: "")
        let scan = try #require(await ReceiptReader.read(imageData: image, tripCurrency: "MKD", model: StubReceiptModel(reading: invented)))
        defer { ReceiptStore.delete(scan.photoFileName) }
        #expect(scan.total == Money(minorUnits: 4900, currency: "EUR"), "the SYNOLO line wins over an amount that isn't printed")
        #expect(scan.merchant == "Taverna To Limanaki")
    }

    @Test func applyingAScanFillsTheFormForConfirmation() {
        let ana = UUID()
        var form = PurchaseForm(currency: "EUR", payer: ana, people: [ana])
        form.apply(ReceiptScan(photoFileName: "x.jpg", total: Money(minorUnits: 1230, currency: "MKD"), date: nil, merchant: "Kafe Aroma"))
        #expect(form.amountText == "1230")
        #expect(form.currency == "MKD")
        #expect(form.name == "Kafe Aroma")
        #expect(form.receiptFileNames == ["x.jpg"])
        #expect(form.source == .scanned)
        // A typed name is kept.
        var named = PurchaseForm(currency: "EUR", payer: ana, people: [ana])
        named.name = "Dinner"
        named.apply(ReceiptScan(photoFileName: "y.jpg", total: nil, date: nil, merchant: "Taverna"))
        #expect(named.name == "Dinner")
        #expect(named.amountText.isEmpty)
    }
}
