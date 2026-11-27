import Foundation
import Testing
@testable import Delime

@Suite struct FormattingTests {
    /// SPEC §5.1 "9–13 Sep 2026": an English iPhone set to Macedonia must not fall back to US order.
    @Test func tripDatesFollowTheRegion() throws {
        let start = try #require(ISO8601DateFormatter().date(from: "2026-09-09T10:00:00Z"))
        let end = try #require(ISO8601DateFormatter().date(from: "2026-09-13T10:00:00Z"))
        func plain(_ text: String?) -> String? {
            text.map { String($0.unicodeScalars.filter { !CharacterSet.whitespaces.contains($0) }) }
        }
        #expect(plain(TripDates.text(start: start, end: end, locale: Locale(identifier: "en_US@rg=mkzzzz"))) == "9–13Sep2026")
        #expect(plain(TripDates.text(start: start, end: end, locale: Locale(identifier: "en_GB"))) == "9–13Sep2026")
        #expect(plain(TripDates.text(start: start, end: nil, locale: Locale(identifier: "en_GB"))) == "9Sep2026")
        #expect(TripDates.text(start: nil, end: nil) == nil)
    }

    @Test func inflection() {
        #expect(inflected("^[\(1) person](inflect: true)") == "1 person")
        #expect(inflected("^[\(4) person](inflect: true)") == "4 people")
    }
}
