# Delime — Spec (v1)

Status: written from `KICKOFF.md` after recon and the owner's two answers (iOS 27.2.1, team `7JRG2CVVUX`). Build starts on "Start building". Changes after that are logged in `DECISIONS.md`.

## 1. Intent

Delime (Macedonian "делиме", "we split") is a private iPhone app for splitting shared costs on trips with friends. It keeps a separate ledger per trip: what was bought, who paid, how it's split, and who pays whom with the fewest payments. It replaces the owner's Flutter app of the same name on an old Android phone and takes over all of its data, with the old app's gaps fixed: real currencies, iCloud Drive backups, Face ID, an editable purchase date, and a UI that feels like iOS.

## 2. Goals

1. Every trip, person, purchase and recorded payment from the Android app arrives in Delime, and each person's balance matches the Android app to the cent.
2. Adding a typical purchase (I paid, split equally) takes under 10 seconds: amount, name, Save.
3. In any trip I see at a glance who owes whom and record a payment in a few taps.
4. My data survives deleting the app or losing the phone.

**Non-goals (v1):** friends using the app or shared trips, accounts, servers, any networking (rates are typed by hand), marking which person is "me", trip insights and charts, sharing the plan as an image (it's shared as text), widgets, Shortcuts actions and Control Center controls, natural-language or voice entry, splitting a receipt by item, payment links, Android, iPad layouts, ads, analytics, UI languages other than English.

**Anti-goals (failure even if it works):** data leaving the phone unless the owner exports or shares a file or picks an iCloud Drive backup folder; a balance off by a cent; anything an AI feature produced saved without confirmation; a UI that looks like a generic AI-generated app or a ported Android app; `main` flooded with small commits.

## 3. Environment

| Item | Value |
|---|---|
| Device | iPhone 17, iOS 27.2.1, Apple Intelligence on |
| Deployment target | iOS 27.0, iPhone only, portrait |
| Toolchain | Xcode 27.2, Swift 6 strict concurrency (approachable concurrency), SwiftUI, SwiftData |
| Frameworks | PhotosUI, VisionKit, Vision, FoundationModels, LocalAuthentication, UniformTypeIdentifiers, UserNotifications |
| Screenshot simulator | iPhone 17, iOS 27.0 (no 27.2 runtime installed); FoundationModels works there |
| Signing | Team `7JRG2CVVUX`, automatic signing |
| Bundle ID / name | `dev.zimbakov.delime` / "Delime", version 1.0 build 1 |
| App Store Connect name | "Delime – Split Trip Costs" (fallbacks "Delime Trip Splitter", "Delime Split DZ"), SKU `delime-ios` |
| Store | SwiftData in the app's own container; no App Group, no extensions |
| Networking | None. No `URLSession`, no `Network` import |
| Dependencies | None at runtime; XcodeGen for the project |
| Language | English; every string in `Localizable.xcstrings`; light and dark follow the system |

## 4. Money and currencies

- **Representation:** `Int64` minor units plus an ISO 4217 code (`DelimeCore.Money`). `Decimal` only when parsing, formatting or converting; never `Double`/`Float`. Minor digits follow ISO 4217 (EUR 2, JPY 0, KWD 3; unknown codes 2), **except MKD, which is 0 in Delime**: amounts, splits, conversion into MKD and settle-up all work in whole denars, so an MKD trip can always reach "Everyone is settled".
- **Trip currency:** every trip has one. A new trip defaults to the last currency used for a trip (EUR at first). It can be changed only while the trip has no purchases and no payments; afterwards it shows read-only with the reason.
- **Purchase currency:** any ISO currency. The chip next to the amount defaults to the trip's and opens a searchable list with the trip currency, the home currency, EUR and recently used currencies first.
- **Rates are typed by the owner** and stored as "1 <code> = x <home currency>" (decimal strings in `UserDefaults`); EUR is prefilled at 61.5 while home is MKD; the home currency's own rate is 1. Picking a currency with no rate shows an inline field ("1 USD = ___ ден") before Save; a rate is entered once, reused, and editable in Settings → Exchange rates. Changing a rate never changes a saved purchase.
- **Locked conversion:** a purchase stores its original `amountMinor` + `currencyCode`. When the currency differs from the trip's it also stores `rateToTrip` (1 unit of the purchase currency in trip currency, derived from the typed rates, shown and editable in that purchase's editor, locked at save) and `tripAmountMinor`. Conversion = amount × rate, rounded half away from zero to the trip currency's minor unit.
- **Payers and split amounts stay in the purchase currency.** Their trip-currency values are allocated from `tripAmountMinor` by largest remainder (ties to the earlier person), so every purchase's trip-currency payers and splits each sum exactly to `tripAmountMinor` and a trip's balances always sum to zero. Never add two currencies: totals, balances, the plan and payments use trip-currency amounts.
- **Home currency** (Settings, default MKD). When a trip's currency differs from it, the trip's totals and settle-up amounts show the home value beside them at today's typed rate ("€84.00 · 5.166 ден"); "Show home currency" (default on) turns this off. Changing the home currency asks first, then clears the typed rates so they're entered again against the new home; saved purchases keep their locked rates.
- **Formatting:** `Decimal.FormatStyle.Currency` with the device locale, "ден" for MKD and never a fraction for MKD; amounts in `.monospacedDigit()`.
- **Parsing (`AmountParser`, ported from Tally):** symbols and codes before or after, `ден`/`ден.`/`den`/`МКД`/`MKD`, both separator conventions (`1.234,56`, `1,234.56`, `1 234,00 ден`), NBSP and thin spaces. Extra fraction digits round half away from zero. CSV import doesn't use the parser's rounding: an amount with more digits than its currency allows needs a fix.

## 5. Features — decided behavior

### 5.1 Trips
- The home screen is the list of trips. A trip has a name, a type (vacation `beach.umbrella.fill`, household `house.fill`, couple `heart.fill`, event `party.popper.fill`, other `suitcase.fill`), a currency, optional start and end dates, a colour from the palette, and a status (active or archived).
- Create, edit, archive, unarchive and delete. Deleting a trip asks first (it removes its people, purchases, payments and receipt photos). Everything else uses undo instead of confirmation.
- A row shows the colour and type symbol, the name with dates ("9–13 Sep 2026"), number of people and total spent under it, and what's left to settle ("€84.00 / to settle", the sum of positive balances, or "Settled") always in the trailing column. Sorted by most recently changed; Archived in its own section below.
- New trip: name and type, then People (with "Same people as…", a menu of the 3 most recently changed trips that adds their people in one tap, and names from other trips), then currency, dates and colour.
- Empty state: "Start your first trip", with "Import from CSV" and "Restore a backup".

### 5.2 People
- People belong to a trip. Add (the name field suggests names from other trips), rename, change colour (new people get the least-used palette colour in that trip), delete. Deleting someone who appears in a purchase or payment is blocked with a message naming those purchases.
- Avatar: initials (first letters of the first and last word, at most two, uppercased) on the person's colour.
- People rows show each person's balance in words and open their **breakdown**; Edit (rename, colour) and Delete are swipe actions.
- **Person breakdown** (from People and from Settle up's balances): the balance with the sum spelled out under it ("Paid €210.00 − share €229.43 − received €20.00 = owes €39.43"); every purchase they paid and their share of each purchase they're in, in trip currency, each list with its total; their payments. Tapping a purchase opens it. Share sends the same breakdown as text; Edit renames or recolours.

### 5.3 Categories
- Built-ins are the Flutter app's eight, same names and order: Food `fork.knife`, Drinks `wineglass.fill`, Transport `car.fill`, Accommodation `bed.double.fill`, Groceries `cart.fill`, Activities `figure.hiking`, Shopping `bag.fill`, Other `square.grid.2x2.fill`, each with a palette colour.
- Custom categories are first class (name, SF Symbol, colour). Add in Settings → Categories or from the purchase editor ("New category…"); import creates one per unknown name (symbol `tag.fill`). Rename, change symbol and colour, reorder, archive (keeps history, hidden from pickers). Deleting one in use asks which category receives its purchases. Shared by all trips. Names are unique ignoring case.

### 5.4 Purchases
- Fields: name, amount and currency (plus the rate when it differs), category, date and time (default now, editable), paid by, split, note, receipt photos, source (manual, imported or scanned).
- **One add/edit sheet, amount first** with the number pad, then "Paid by" and "Split" as menu rows right under the amount (visible above the keypad: each person, "Several people paid", equal-split toggles per person, and "Exact, percent or shares…", which scrolls to the split section where the mode is chosen), then name, the category row (the suggestion first, then recents, then "More"), paid by, split, date, note and receipts. Defaults: paid by the last payer used in this trip (the first person otherwise) for the whole amount, split equally among everyone in the trip. With the defaults, saving takes amount, name, Save.
- **Paid by:** one payer by default; more payers each with an amount, with a live "€12.00 left to assign" or "€3.00 over".
- **Split between:** Equal (people can be switched out), Exact (an amount each), Percent (must total 100%, stored as basis points), Shares (whole-number weights). All reconcile exactly. Equal hands leftover minor units out one per person from the top (€10.00 ÷ 3 → 3.34, 3.33, 3.33). Percent and Shares use largest remainder, ties to the earlier person. A payer doesn't have to be in the split.
- Save stays disabled until payers and split both equal the amount, with one line saying what's off. Editors keep a draft when dismissed by swipe, so typed input is never lost.
- An imported purchase keeps its stored split amounts when edited unless the total or the people in the split change, so a rename never moves a cent.
- **Trip screen:** a summary section ("€84.00 to settle" with up to three plan lines under it, "Eva pays Ana €20.00", leading to Settle up; at accessibility sizes "3 payments to settle up"; the total; a row of avatars leading to People), then purchases newest first, grouped by day with day totals. A row shows the category badge, name, amount (plus the trip-currency amount when different), "Ana paid" or "Ana and 2 others paid", who shares it when it isn't everyone ("not Ivan", "for Ana and Eva", "for 3 of 5"), and a receipt symbol when photos exist. `.searchable` covers name, note, category and person. Tap opens the editor; swipe deletes with an undo toast. Toolbar menu: Edit trip, People, Export CSV, Archive, Delete. A floating glass add button adds a purchase; its menu also offers "Scan receipt".
- **Receipt photos:** camera or photo library, several per purchase; full screen with zoom and share; deleting one offers undo. Saved as JPEG (long edge ≤ 2048 px) in Application Support/Receipts; the model stores the **file name only**, never an absolute path.

### 5.5 Settle up
- **Balances:** each person's paid, share and balance, in trip currency. Green = gets money back, red = owes, always with words ("gets back €12.00", "owes €8.50", "settled").
- **The plan,** with "Simplify debts" remembered per trip (default on). On: fewest payments (biggest debtor pays biggest creditor, repeat). Off: direct payments per pair, netted only between the two people. Exact port of Flutter `SettlementService`; people are ordered by name as the Android app loaded them (case-insensitive, then id), so an imported trip shows the Android plan.
- Each plan row ("Ana pays Marko €20.00") has **Mark as paid** beside it (stacked at accessibility sizes): amount (prefilled, editable for a partial payment), date (now), optional note ("cash", "Revolut"). Recorded payments reduce the balances and are listed under History, newest first, with swipe to delete and undo.
- **Record a different payment** under the plan: the amount on the keypad, then From and To (with what each owes or gets back now), date and note, for money that moved outside the plan.
- Balances open the person breakdown (§5.2). **Share** in the toolbar sends the plan and every balance with its parts as plain text through the share sheet, for the group chat; nothing leaves the phone unless the owner shares it.
- All even: "Everyone is settled" with the trip total. Home-currency values beside amounts per §4.

### 5.6 Apple Intelligence (on device)
FoundationModels behind a small protocol (stubbed in tests). `SystemLanguageModel.default.availability` decides; when unavailable each feature quietly uses its fallback, never nags. Nothing the model produces is saved without confirmation.
- **Category from the name** (debounced while typing): (1) history: purchases with the same normalized name (case, diacritics, Latin/Cyrillic folded) → the most used active category in the last 365 days (ties: most recent); (2) a built-in word list of ~150 English and Macedonian words in Latin and Cyrillic; (3) the model, guided generation limited to the active category names. The suggestion is preselected while the owner hasn't picked a category; their pick wins. Import's "Suggest categories" uses the same code.
- **Scan a receipt:** "Scan receipt" in the trip's add menu and in the add sheet. VisionKit document camera, or a photo from the library; Vision reads the text. The model fills a `ReceiptDraft` (merchant, total, currency, date) through guided generation; the total goes through `AmountParser`; currency from a symbol or code, otherwise the trip currency; date from common formats, otherwise now. The add sheet opens prefilled with the scan attached as a receipt and the merchant as the name; the owner confirms or fixes and saves. Without the model: the total comes from the line with a total keyword (TOTAL, ВКУПНО, ИЗНОС, SUMME, ΣΥΝΟΛΟ, SPOLU, …), otherwise the largest amount; the name stays empty.

### 5.7 CSV import and export (Delime CSV v1)
Format exactly as `KICKOFF.md` §3.3 (columns `trip, trip_type, trip_start, trip_end, trip_currency, trip_status, kind, date, name, category, amount, currency, rate, paid_by, split, note`; UTF-8 with optional BOM; comma or semicolon detected from the header; RFC 4180 quoting; header case-insensitive; unknown columns ignored; blank lines skipped; `trip` row, `person` rows, then purchases and settlements; trip columns may repeat, first non-empty wins).
- **Entry points:** Settings → Backup and data → Import CSV (Files picker), the Trips empty state, and "Open in…"/share sheet for `.csv` (behind Face ID when the lock is on).
- **Preview first; nothing saved until Import.** Grouped by trip: name with "New trip" or "Adds to <trip>" (matched by trimmed, case-insensitive name), its people, the number of purchases and payments, the total, and each person's paid, share and balance after the import, computed by the same DelimeCore code as Settle up.
- **Row states:** *Needs a fix* (reason shown: unreadable date, amount or currency; unknown `kind`; payers or split not adding up; a missing rate; a settlement without exactly one payer and one receiver; MKD with deni or too many digits) — fixable in the row editor, or skipped. *Already in Delime* (same trip, kind, minute, amount, currency, name and people) — skipped by default. *To import* — included, each with a skip switch.
- **"Suggest categories"** fills rows filed as Other with the §5.6 suggestion; each shows it and can be reverted before Import.
- **Import** saves everything in one write with source Imported. Split mode inferred: Equal when the split amounts are exactly the equal split among those people in any order, else Exact. Then "Imported 4 trips, 63 purchases and 5 payments" with Done.
- **Export:** Settings → Export CSV (all trips, `Delime 2026-11-27.csv`) and the trip menu → Export CSV (`Delime – Thassos, Greece.csv`), through the share sheet. `rate` only when currencies differ. An exported file imports again unchanged.
- **Golden check:** a DelimeCore test reads `imports/android-trips.csv` and `imports/android-expected.json` when both exist (`.enabled(if:)`), and asserts per trip the purchase and payment counts, the total, and every person's paid, share and net to the cent.

### 5.8 Backup and restore (iCloud Drive)
Reuses Tally's automatic backup and its rules (Tally SPEC §5.28) with these differences:
- **Settings → Backup and data:** Automatic backup (switch opening the folder picker, then Folder, Last backup, Back up now and the failure row, Tally's footers adapted); Export backup and Restore from backup; Import CSV and Export CSV; Delete all data.
- **Format:** versioned JSON (`"format": "delime-ios-backup"`, `"version": 1`) holding every model plus the home currency, "Show home currency", the rates and the lock mode. Restore refuses newer versions and non-Delime files, validates the whole file before deleting anything, asks first, then replaces all data.
- **Receipts:** a manual export is one file with photos embedded (base64). Automatic backups write the JSON without images plus a `Receipts` folder beside it (`<receipt-id>.jpg`), each written once and never rewritten, deleted only when none of the kept backups refers to it. Restore takes embedded images or reads them from that folder.
- **When:** on activation when the last saved backup is ≥ 20 hours old; when the app goes to the background if anything changed since the last saved backup (replacing that day's file), finished inside a background task. No background refresh, no BGTask.
- **Keeping, naming, safety:** the 14 newest days plus the first backup of each of the 12 newest months; `Delime Backup 2026-11-27.json`; nothing written while there are no trips; the 3-day failure warning, the app's only notification (permission asked when automatic backup is turned on). Delete all data turns automatic backup off and its confirmation says so.

### 5.9 Face ID lock
Tally's `LockGate`, `LockPolicy`, `LockScreen`. Settings → Face ID: Off, On launch, After 5 minutes away (default). `deviceOwnerAuthentication` with passcode fallback; a privacy cover in the app switcher while the lock is on; a cold launch starts locked.

### 5.10 Settings
From the Trips toolbar: Home currency, Show home currency, Exchange rates, Categories, Face ID, Backup and data (§5.8), About (version and "Everything stays on this iPhone"). DEBUG builds add the Developer menu.

### 5.11 Developer menu (DEBUG only)
Seed demo data (a EUR beach trip with 4 people; an MKD household; an archived trip mixing USD and EUR; together every split mode, several-payer purchases, recorded payments and receipt photos), Wipe data, Import the CSV test fixture, Open the receipt scan with a bundled sample receipt. Launch arguments `-DelimeDemoData YES`, `-DelimeSkipLock YES`, `-DelimeRoute <route>`.

## 6. Data model

SwiftData models (`Delime/Models`), store in the app container:

| Model | Fields |
|---|---|
| `Trip` | `id: UUID` (unique), `name`, `typeRaw`, `currencyCode`, `startDate?`, `endDate?`, `colorIndex`, `isArchived`, `simplifyDebts = true`, `createdAt`, `updatedAt`; `people`, `purchases`, `payments` (cascade) |
| `Person` | `id`, `name`, `colorIndex`, `sortIndex` (order added; CSV order), `trip`; inverses `paymentsMade`, `paymentsReceived` |
| `Purchase` | `id`, `name`, `amountMinor: Int64`, `currencyCode`, `rateToTrip: String?` (nil = trip currency), `tripAmountMinor: Int64`, `date`, `note`, `splitModeRaw`, `payersData` / `splitsData` (JSON of `[Portion]`), `category: Category?`, `receipts` (cascade), `sourceRaw`, `createdAt`, `updatedAt`, `trip` |
| `Portion` (Codable, DelimeCore) | `personID: UUID`, `amountMinor: Int64` (purchase currency), `weight: Int?` (shares, or percent basis points) |
| `Payment` | `id`, `from: Person?`, `to: Person?`, `amountMinor` (trip currency), `date`, `note`, `createdAt`, `trip` |
| `Receipt` | `id`, `fileName`, `createdAt`, `purchase` |
| `Category` | `id`, `name`, `symbol`, `colorIndex`, `sortIndex`, `isArchived`, `builtInKey: String?`; inverse `purchases` |

`UserDefaults` (app's own): home currency, show home currency, rates (`[code: decimal string]`), lock mode, last trip currency, recent purchase currencies, last change time, and the automatic-backup state (`AutoBackupState` JSON, never in a backup).

**DelimeCore** (pure Swift, `swift test`): `Money`, `CurrencyInfo`, `MoneyFormatting`, `AmountParser`, `CurrencyConverter`, `SplitMath`, `Allocation` (trip-currency portions), `SettlementService` (balances, simplified and direct plans), `NameOrder`, `DelimeCSV` (reader, rows, validation, writer), `ImportPlanner` (grouping, duplicates, preview balances), `BackupDocument` (DTOs, coding), `AutoBackupPolicy`/`AutoBackupState`, `CategoryMatcher` (normalization, history ranking, word list), `ReceiptTextParser` (fallback), `TripDates`.

## 7. Screens

1. Trips (home) · 2. Trip editor · 3. Trip (summary + purchases by day, search) · 4. Purchase editor (keypad, currency picker, rate, category grid, payers, split modes, date, note, receipts) · 5. Receipt viewer · 6. People (+ person editor, person breakdown) · 7. Settle up (balances, plan, simplify, history, share) · 8. Mark as paid and Record payment · 9. Settings · 10. Exchange rates · 11. Categories + category editor (symbol and colour pickers, move-on-delete) · 12. Backup and data · 13. Import preview + row editor + done · 14. Scan receipt (camera/library → reading → prefilled editor) · 15. Lock screen · 16. Developer menu (DEBUG).

Every list has an empty state (`ContentUnavailableView`); import, export, restore and scan show error states.

## 8. Design

Native first (`NavigationStack` with Trips at the root, Settings from its toolbar, sheets with detents, `List`/`Form`, `.searchable`, `ContentUnavailableView`, `Menu`); system glass only, except the floating add button. Accent petrol blue `#0B6F8A` light / `#43B8D4` dark, ≥ 4.5:1 wherever it colours text; balances green and red from the palette (`#15803D`/`#3FB868`, `#C62828`/`#E5534B`, ≥ 4.5:1; system green is 2.2:1 on white), always with words. Tally's 12-colour palette for categories, people and trips. System fonts, `.monospacedDigit()` amounts; on a trip the "to settle" amount is read first. `.sensoryFeedback` on save, delete and mark as paid; Reduce Motion respected. Undo instead of confirmation except deleting a trip, restoring a backup and deleting all data. Copy: short, plain, sentence case, numbers first, no exclamation marks, no emoji, no celebration. Full rules: `.claude/skills/delime-design`. App icon: original, drawn by `scripts/make-icon.swift` on the accent colour.

Cross-cutting: labels and values on every icon-only control and avatar; Dynamic Type to AX5; 44 pt targets; Increase Contrast respected; colour never the only signal; `os.Logger` with names, amounts and notes `.private`; failed saves show "Couldn't save · Nothing was changed. Try again." and never close the editor or play the success haptic.

## 9. Risks

| Risk | Mitigation |
|---|---|
| Android data arrives late or not at all | Golden check skips without the files and is listed as a blocker; preview lets the owner compare by eye with the Android phone |
| Plan differs from Android for tied balances | Exact port including load order (SQLite `NOCASE` name order) and Dart's stable sort; tests pin the README example |
| Cross-currency rounding leaves a balance off by a cent | Largest-remainder allocation of each purchase's converted total; tests assert every trip sums to zero |
| iCloud Drive folder access lost after relaunch (Tally #247) | Failure row + 3-day notification; TESTFLIGHT checks after relaunch and restart |
| Background-time backup may not finish | `beginBackgroundTask`; activation backup as a second chance; device check |
| Model quality or availability differs on the phone | Word list and history first; fallback parser; nothing saved without confirmation; device checklist |
| Receipt file names vs container moves | File names only, resolved against Application Support at use |
| Simulator runtime is iOS 27.0, phone is 27.2.1 | Target 27.0, no newer API; device checklist |
