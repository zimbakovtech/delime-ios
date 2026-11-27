import DelimeCore
import Foundation
import SwiftUI

extension TripType {
    var title: LocalizedStringResource {
        switch self {
        case .vacation: "Vacation"
        case .household: "Household"
        case .couple: "Couple"
        case .event: "Event"
        case .other: "Other"
        }
    }
}

enum TripDates {
    /// "9–13 Sep 2026" in the device's style; one date when only one is set; nil without dates.
    static func text(start: Date?, end: Date?, locale: Locale = .current) -> String? {
        let locale = regional(locale)
        switch (start, end) {
        case let (start?, end?):
            let formatter = DateIntervalFormatter()
            formatter.locale = locale
            formatter.dateTemplate = "dMMMy"
            return formatter.string(from: min(start, end), to: max(start, end))
        case let (date?, nil), let (nil, date?):
            return date.formatted(.dateTime.day().month(.abbreviated).year().locale(locale))
        case (nil, nil):
            return nil
        }
    }

    /// The language with the region's conventions: an English iPhone set to Macedonia
    /// ("en_US@rg=mkzzzz") writes intervals the US way unless the region is part of the locale.
    static func regional(_ locale: Locale) -> Locale {
        guard let language = locale.language.languageCode?.identifier, let region = locale.region?.identifier else { return locale }
        return Locale(identifier: "\(language)_\(region)")
    }
}

extension Trip {
    var datesText: String? { TripDates.text(start: startDate, end: endDate) }
}

/// Typed input that must survive a swipe-dismissed editor (SPEC §5.4): one draft per editor key
/// ("new trip", a trip's id, "new purchase in trip X", a purchase's id), kept while the app runs.
@MainActor @Observable
final class Drafts {
    static let shared = Drafts()
    var trips: [String: TripEditorDraft] = [:]
    var purchases: [String: PurchaseForm] = [:]
}

struct TripEditorDraft: Equatable {
    var trip: Ledger.TripDraft
    var people: [String] = []
    /// Typed in "Add person" but not added yet; added on Save, kept on a swipe.
    var newPerson = ""
    var hasDates = false
}

/// A localized string with automatic grammar agreement ("^[3 person](inflect: true)" → "3 people").
/// `String(localized:)` alone leaves the markdown in place.
func inflected(_ resource: LocalizedStringResource) -> String {
    String(AttributedString(localized: resource).characters)
}
