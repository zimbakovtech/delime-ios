#!/usr/bin/env swift
// Converts the Flutter Delime backup JSON (lib/models/backup.dart) into the two files
// the golden check reads (KICKOFF §3.2–3.5):
//   imports/android-trips.csv     Delime CSV v1, every trip, person, purchase and payment
//   imports/android-expected.json per trip: counts, total, and each person's paid, share and net
// The expected balances use Flutter's own formula (SettlementService.computeBalances), written
// here independently of DelimeCore so the golden test checks one implementation against another.
// Usage: swift scripts/convert-android-backup.swift [imports/android-backup.json] [imports]
// Never prints names or amounts.
import Foundation

let args = CommandLine.arguments
let input = URL(fileURLWithPath: args.count > 1 ? args[1] : "imports/android-backup.json")
let outDir = URL(fileURLWithPath: args.count > 2 ? args[2] : "imports")

struct Backup: Decodable { let format: String; let version: Int; let trips: [TripBackup] }
struct TripBackup: Decodable {
    let trip: Trip; let people: [Person]; let purchases: [Purchase]; let settlements: [Settlement]
}
struct Trip: Decodable {
    let name: String; let type: String?; let status: String?
    let base_currency: String?; let start_date: Int64?; let end_date: Int64?
}
struct Person: Decodable { let id: String; let name: String }
struct Contribution: Decodable { let person_id: String; let amount: Int64 }
struct Purchase: Decodable {
    let name: String; let total: Int64; let created_at: Int64; let category: String?
    let payers: [Contribution]; let splits: [Contribution]
}
struct Settlement: Decodable {
    let from_person: String; let to_person: String; let amount: Int64; let note: String?; let settled_at: Int64
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

guard let data = try? Data(contentsOf: input) else { fail("Can't read \(input.path)") }
let backup: Backup
do { backup = try JSONDecoder().decode(Backup.self, from: data) } catch { fail("Not a Flutter Delime backup: \(error)") }
guard backup.format == "delime-backup", backup.version == 1 else { fail("Unexpected format or version") }

guard let skopje = TimeZone(identifier: "Europe/Skopje") else { fail("No Europe/Skopje time zone") }
func formatter(_ pattern: String) -> DateFormatter {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.calendar = Calendar(identifier: .gregorian)
    f.timeZone = skopje
    f.dateFormat = pattern
    return f
}
let dayFormat = formatter("yyyy-MM-dd")
let minuteFormat = formatter("yyyy-MM-dd HH:mm")
func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: TimeInterval(ms) / 1000) }

/// Cents as "12.34" / "-12.34" without floating point.
func amount(_ cents: Int64) -> String {
    let sign = cents < 0 ? "-" : ""
    let value = cents.magnitude
    let fraction = value % 100
    return "\(sign)\(value / 100).\(fraction < 10 ? "0" : "")\(fraction)"
}

func field(_ value: String) -> String {
    guard value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return value }
    return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
}

let columns = ["trip", "trip_type", "trip_start", "trip_end", "trip_currency", "trip_status",
               "kind", "date", "name", "category", "amount", "currency", "rate", "paid_by", "split", "note"]
var lines = [columns.joined(separator: ",")]
func row(_ values: [String: String]) {
    lines.append(columns.map { field(values[$0] ?? "") }.joined(separator: ","))
}

var expectedTrips: [[String: Any]] = []
var totals = (people: 0, purchases: 0, payments: 0)

for tripBackup in backup.trips {
    let trip = tripBackup.trip
    let currency = trip.base_currency ?? "EUR"
    guard currency == "EUR" else { fail("A trip isn't in EUR") }

    // Unique display names within the trip: the second "Ana" becomes "Ana 2".
    var names: [String: String] = [:]
    var used: Set<String> = []
    for person in tripBackup.people {
        var name = person.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.contains("=") || name.contains(";") { fail("A name contains = or ;") }
        var n = 2
        let base = name
        while used.contains(name.lowercased()) { name = "\(base) \(n)"; n += 1 }
        used.insert(name.lowercased())
        names[person.id] = name
    }
    func name(_ id: String) -> String {
        guard let name = names[id] else { fail("A payer or split refers to an unknown person") }
        return name
    }
    func portions(_ list: [Contribution]) -> String {
        list.map { "\(name($0.person_id))=\(amount($0.amount))" }.joined(separator: "; ")
    }

    row([
        "trip": trip.name, "trip_type": trip.type ?? "other",
        "trip_start": trip.start_date.map { dayFormat.string(from: date($0)) } ?? "",
        "trip_end": trip.end_date.map { dayFormat.string(from: date($0)) } ?? "",
        "trip_currency": currency, "trip_status": trip.status ?? "active", "kind": "trip",
    ])
    for person in tripBackup.people {
        row(["trip": trip.name, "kind": "person", "name": name(person.id)])
    }

    // Purchases and payments in time order (stable for equal times).
    enum Entry { case purchase(Purchase), payment(Settlement) }
    var entries: [(Int64, Int, Entry)] = []
    for (i, p) in tripBackup.purchases.enumerated() { entries.append((p.created_at, i, .purchase(p))) }
    for (i, s) in tripBackup.settlements.enumerated() {
        entries.append((s.settled_at, tripBackup.purchases.count + i, .payment(s)))
    }
    entries.sort { ($0.0, $0.1) < ($1.0, $1.1) }

    for (_, _, entry) in entries {
        switch entry {
        case .purchase(let p):
            guard p.total > 0,
                  p.payers.reduce(0, { $0 + $1.amount }) == p.total,
                  p.splits.reduce(0, { $0 + $1.amount }) == p.total else { fail("A purchase doesn't balance") }
            row([
                "trip": trip.name, "kind": "purchase", "date": minuteFormat.string(from: date(p.created_at)),
                "name": p.name, "category": p.category ?? "Other", "amount": amount(p.total), "currency": currency,
                "paid_by": portions(p.payers), "split": portions(p.splits),
            ])
        case .payment(let s):
            row([
                "trip": trip.name, "kind": "settlement", "date": minuteFormat.string(from: date(s.settled_at)),
                "amount": amount(s.amount), "currency": currency,
                "paid_by": name(s.from_person), "split": name(s.to_person), "note": s.note ?? "",
            ])
        }
    }

    // Flutter SettlementService.computeBalances: net = paid − owed + settled out − settled in.
    var paid: [String: Int64] = [:], owed: [String: Int64] = [:], settled: [String: Int64] = [:]
    for p in tripBackup.purchases {
        for c in p.payers { paid[c.person_id, default: 0] += c.amount }
        for c in p.splits { owed[c.person_id, default: 0] += c.amount }
    }
    for s in tripBackup.settlements {
        settled[s.from_person, default: 0] += s.amount
        settled[s.to_person, default: 0] -= s.amount
    }
    let people: [[String: String]] = tripBackup.people.map { person in
        let p = paid[person.id] ?? 0, o = owed[person.id] ?? 0, s = settled[person.id] ?? 0
        return ["name": name(person.id), "paid": amount(p), "share": amount(o), "net": amount(p - o + s)]
    }
    expectedTrips.append([
        "trip": trip.name, "currency": currency,
        "purchases": tripBackup.purchases.count, "settlements": tripBackup.settlements.count,
        "total": amount(tripBackup.purchases.reduce(0) { $0 + $1.total }),
        "people": people,
    ])
    totals.people += tripBackup.people.count
    totals.purchases += tripBackup.purchases.count
    totals.payments += tripBackup.settlements.count
}

try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
let csvURL = outDir.appendingPathComponent("android-trips.csv")
let jsonURL = outDir.appendingPathComponent("android-expected.json")
try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: csvURL, options: .atomic)
let json = try JSONSerialization.data(withJSONObject: ["trips": expectedTrips], options: [.prettyPrinted, .sortedKeys])
try json.write(to: jsonURL, options: .atomic)
print("Wrote \(csvURL.path) and \(jsonURL.path): \(backup.trips.count) trips, \(totals.people) people, \(totals.purchases) purchases, \(totals.payments) payments.")
