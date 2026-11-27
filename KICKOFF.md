# Delime: build brief for Claude Code

You are the only engineer on **Delime** (Macedonian "делиме", "we split"), a private iPhone app for splitting shared costs on trips with friends. It replaces my Flutter app of the same name, which runs on my old Android phone, and it must take over all of that app's data. I will install it on my iPhone 17 through TestFlight. This file is the complete brief. I've already answered the questions that change what gets built, so you confirm two facts, write the spec and then build on your own. Follow the phases in order: recon → spec confirmation → scaffold → build → handoff. Write no product code before I say "Start building".

---

## 0. Working agreement

- **Decisions are made; work alone.** Everything I decided is in this file. Ask only what §6 lists, then build without stopping for confirmations. If something truly needs me (a missing file, a signing detail), park that item, keep building everything else, and list blockers at the end.
- **Use the AskUserQuestion tool** when you do ask: 2–4 options, your recommendation first and labelled "(Recommended)". Never ask what this file already settles.
- **"Your call" means decide.** Record the call and the reason in `docs/DECISIONS.md`.
- **This file overrides skill and plugin workflows** where they conflict (extra approval gates, brainstorming or planning skills, other commit styles, other doc locations).
- **Keep `docs/PLAN.md` current.** It is the source of truth for progress. After any context compaction, re-read `CLAUDE.md`, `docs/SPEC.md` and `docs/PLAN.md` before continuing.
- **Report briefly.** At each milestone end: 2–3 lines on what landed and what's next.
- **Two read-only references. Never edit either.**
  - **Tally** at `/Users/damjanzimbakov/Documents/personal/Tally`: my budgeting app, built from a brief like this one with the same stack. Copy and adapt its code, scripts, skills, agent and docs freely. Its `docs/DECISIONS.md` records many SwiftData and Xcode 27 lessons; read it before M1.
  - **Flutter Delime** at `/Users/damjanzimbakov/Documents/personal/delime-app/delime`: the app being replaced. Its `README.md`, `lib/` and `test/` define the behavior to keep and the edge cases to port.

## 1. What I want

Delime keeps a separate ledger per trip. I log what was bought, who paid and how it's split, and Delime works out who pays whom with the fewest payments. Today that lives in an Android app I'm leaving. I want every trip moved into a native iPhone app, nothing lost, with the gaps of the old app fixed: real currencies, iCloud backups, Face ID, an editable purchase date, and a UI that feels like iOS rather than a Material port.

**Goals**
1. Every trip, person, purchase and recorded payment from the Android app arrives in Delime, and each person's balance matches the Android app to the cent.
2. Adding a typical purchase (I paid, split equally) takes under 10 seconds: amount, name, Save.
3. In any trip I can see at a glance who owes whom and record a payment in a few taps.
4. My data survives deleting the app or losing the phone.

**Non-goals (v1):** friends using the app or shared trips (I send them the plan myself), accounts, servers, any networking (rates are typed by hand), marking which person is "me", trip insights and charts, sharing the plan as an image, widgets, Shortcuts actions and Control Center controls, natural-language or voice entry, splitting a receipt by item, payment links, Android, iPad layouts, ads, analytics, UI languages other than English.

**Anti-goals (failure even if it works):** data leaving the phone unless I export or share a file myself or pick an iCloud Drive backup folder; a balance that is off by a cent; anything an AI feature produced being saved without my confirmation; a UI that looks like a generic AI-generated app or a ported Android app; `main` flooded with small commits (§11).

## 2. Settled decisions (don't re-ask)

- **Native iOS, the same way as Tally.** Swift 6 with strict concurrency, SwiftUI, SwiftData, PhotosUI, VisionKit and Vision, FoundationModels, LocalAuthentication, UniformTypeIdentifiers. No app extensions (no widgets, no intents).
- **Zero third-party runtime dependencies.** Dev tools such as XcodeGen are fine.
- **XcodeGen** generates the project from `project.yml`, the source of truth. Also commit the generated `Delime.xcodeproj` so I can open it without running anything.
- **Pure logic lives in a local Swift package** `Packages/DelimeCore` with no SwiftUI or SwiftData imports: money, currency info and formatting, amount parsing, conversion, split math, balances and settlement plans, CSV reading and writing, backup DTOs, automatic-backup policy, category matching, and the receipt-text fallback parser. Test it with `swift test`. Start from TallyCore's files where they exist (`Money`, `MoneyFormatting`, `CurrencyConverter`, `AmountParser`, `CSVImport`, `CSVWriter`, `BackupDocument`, `AutoBackup`) and trim what Delime doesn't use. Port the settlement and split logic from the Flutter app's `lib/services/settlement_service.dart` and `lib/utils/split.dart` exactly.
- **This folder** (`/Users/damjanzimbakov/Documents/personal/delime-ios`) is the repo. Xcode project `Delime.xcodeproj`, app target `Delime`, tests `DelimeTests`, package `DelimeCore`.
- **Identity:** display name "Delime", bundle ID `dev.zimbakov.delime`, team `7JRG2CVVUX` (Tally's; confirm in §6), version 1.0, build 1.
- **Device:** iPhone 17, iOS 27.2.1 as far as I know (confirm in §6), Apple Intelligence on. Deployment target iOS 27.0. iPhone only, portrait. Screenshot simulator: **iPhone 17** (iOS 27), the same model as my phone. Use the newest stable Xcode on this Mac (27.2 when this was written).
- **Local only.** The SwiftData store lives in the app's own container. No App Group, since nothing else reads it. **No networking code at all**: no `URLSession` or other network APIs anywhere. Data leaves the phone only as a file I export or share, or through the iCloud Drive folder I pick for backups (iCloud syncs that folder, not the app).
- **English UI**, every string in a String Catalog. Light and dark mode follow the system (the Flutter app was dark only).

## 3. Moving my data from the Android app

### 3.1 What exists
- The Android app is an older Flutter build that can't be updated or export a backup: it was signed on a computer I no longer have. An agent read every trip off the phone's screens over adb and rebuilt each one in the Flutter backup JSON format (`lib/models/backup.dart`), checking that each person's paid, share and balance match the app's own Settle screen. A second agent converts that JSON into the two files in §3.2.
- Can't be recovered from the old app: receipt photos, which split mode a purchase used (only the resulting amounts), and whether an amount was typed in MKD (Flutter stored everything as EUR cents). So every imported trip and purchase is in EUR.
- The Android app must stay installed and untouched until I've compared every trip in the new app. `TESTFLIGHT.md` says so.

### 3.2 Files (contract with the conversion agent)
- `imports/android-trips.csv`: all trips in the Delime CSV format (§3.3).
- `imports/android-expected.json`: for each trip, what the Android Settle screen shows (§3.5), for an automatic check.
- `imports/` is gitignored: it holds friends' names and money. Never commit it, never print its contents in logs.

### 3.3 Delime CSV format (version 1)
The app imports and exports exactly this format, so an exported file imports again unchanged.

- UTF-8 (a BOM is allowed). A header row first; columns in any order; header names are case-insensitive. Comma or semicolon delimiter, detected from the header line. Quoting per RFC 4180: a field containing the delimiter, a quote or a newline is quoted, and quotes are doubled. Unknown columns are ignored and blank lines skipped.
- One `trip` row per trip, then one `person` row per person, then one row per purchase or recorded payment. That way a trip without purchases and a person without activity still arrive. Trip columns may also repeat on any row, which helps hand-written files; per trip, the first non-empty value of each wins. Export writes exactly this order.

| Column | Required | Meaning |
|---|---|---|
| `trip` | yes | Trip name. Rows with the same name (trimmed, case-insensitive) belong to one trip. |
| `trip_type` | no | `vacation`, `household`, `couple`, `event` or `other` (default `other`). |
| `trip_start`, `trip_end` | no | `YYYY-MM-DD`. |
| `trip_currency` | no | ISO 4217 code. Default: the `currency` of the trip's first row. |
| `trip_status` | no | `active` or `archived` (default `active`). |
| `kind` | yes | `trip` (only trip columns), `person` (a trip member: `name` only), `purchase`, or `settlement` (a recorded payment between two people). The columns below are for purchases and settlements unless noted. |
| `date` | yes | `YYYY-MM-DD HH:mm` in local time, `YYYY-MM-DD` (taken as 12:00), or ISO 8601 with an offset. |
| `name` | purchase, person | What it was (`Dinner`, `Gorivo`), or the person's name on a `person` row. Empty on settlements. |
| `category` | no | A built-in category name (§4.3) or any other text, which becomes a custom category. Empty means `Other`. |
| `amount` | yes | A number above zero, `.` as the decimal separator, no thousands separators, in `currency`. |
| `currency` | yes | ISO 4217 code of `amount`. |
| `rate` | no | Only when `currency` differs from the trip currency: 1 unit of `currency` = `rate` units of the trip currency (MKD in a EUR trip: `0.01626`). Empty: use my typed rate for that currency (§4.2). With no typed rate either, the row needs a fix. |
| `paid_by` | yes | Purchase: who paid, as `Name=amount` entries joined by `; `. A single name without an amount paid all of it. Settlement: the one person who paid. |
| `split` | yes | Purchase: who shares the cost, as `Name=amount; …`, summing to `amount`. Names without amounts (`Ana; Marko; Eva`) mean an equal split (§4.4). Settlement: the one person who received the money. |
| `note` | no | Free text. On a settlement, for example `cash`. |

Amounts inside `paid_by` and `split` are in the row's `currency` and follow the `amount` rules. Names can't contain `=` or `;`. People come from `person` rows and from any name in `paid_by` or `split`, in order of first appearance, matched case-insensitively. MKD amounts are whole denars (§4.2); an MKD amount with deni needs a fix.

```csv
trip,trip_type,trip_start,trip_end,trip_currency,trip_status,kind,date,name,category,amount,currency,rate,paid_by,split,note
"Thassos, Greece",vacation,2026-09-09,2026-09-13,EUR,active,trip,,,,,,,,,
"Thassos, Greece",,,,,,person,,Ana,,,,,,,
"Thassos, Greece",,,,,,person,,Marko,,,,,,,
"Thassos, Greece",,,,,,person,,Eva,,,,,,,
"Thassos, Greece",,,,,,person,,Ivan,,,,,,,
"Thassos, Greece",,,,,,purchase,2026-09-09 12:20,Gas,Transport,90.00,EUR,,Marko,Ana=22.50; Marko=22.50; Eva=22.50; Ivan=22.50,
"Thassos, Greece",,,,,,purchase,2026-09-10 21:05,Dinner,Food,61.00,EUR,,Eva=40.00; Ivan=21.00,Ana; Marko; Eva; Ivan,
"Thassos, Greece",,,,,,purchase,2026-09-11 10:40,Kafe,Drinks,1230,MKD,0.01626,Ana,Ana; Marko,
"Thassos, Greece",,,,,,settlement,2026-09-15 10:02,,,32.27,EUR,,Eva,Marko,cash
```

### 3.4 Mapping from the Flutter backup JSON (for the conversion agent)

| Flutter backup JSON | CSV |
|---|---|
| each trip | one `trip` row first |
| `people[].name` | one `person` row per person, in the `people[]` order |
| `trip.name`, `trip.type`, `trip.status` | `trip`, `trip_type`, `trip_status` |
| `trip.start_date`, `trip.end_date` (epoch ms) | `trip_start`, `trip_end`: the local date in Europe/Skopje |
| `trip.base_currency` (always `EUR`) | `trip_currency` |
| `purchases[].name`, `.category` | `name`, `category`, verbatim (the built-in names match §4.3) |
| `purchases[].total` (EUR cents) | `amount` = cents ÷ 100 with two decimals; `currency` = `EUR` |
| `purchases[].created_at` (epoch ms) | `date`: Europe/Skopje local time, `YYYY-MM-DD HH:mm` |
| `purchases[].payers[]`, `.splits[]` (`person_id`, cents) | `paid_by`, `split` as `Name=amount`, names from `people[]` |
| `settlements[]` (`from_person`, `to_person`, `amount`, `note`, `settled_at`) | a `settlement` row: `paid_by` = from, `split` = to, `amount`, `note`, `date` |
| ids, `people[].color`, `cover_color`, `attachments` | not carried; colours are assigned again |

If two people in one trip share a name, the conversion agent appends " 2" to the second.

### 3.5 Expected balances file

```json
{
  "trips": [
    {
      "trip": "Thassos, Greece",
      "currency": "EUR",
      "purchases": 21,
      "settlements": 3,
      "total": "1234.50",
      "people": [
        { "name": "Ana", "paid": "310.00", "share": "297.25", "net": "12.75" }
      ]
    }
  ]
}
```

`net` = paid − share + paid out in recorded payments − received in recorded payments. That's the outstanding balance on the Android Settle screen; positive means others owe that person.

### 3.6 Import and export behavior
- **Settings → Import CSV** (Files picker). Delime also appears in "Open in…" and the share sheet for `.csv` files and opens Import with that file (behind Face ID when the lock is on).
- **Preview first; nothing is saved until I tap Import.** Grouped by trip: the trip name with "New trip" or "Adds to <existing trip>" (matched by name), its people, the number of purchases and payments, the total, and each person's paid, share and balance after the import. These are computed by the same DelimeCore code as the Settle screen, so I can hold the Android phone next to it and compare.
- **Row states, as in Tally's import:**
  - *Needs a fix*, with the reason shown. Reasons: unreadable date, amount or currency; an unknown `kind`; payers or split not adding up to the amount; a missing rate; a settlement without exactly one payer and one receiver. Such rows can't be imported until fixed in the row editor, or skipped.
  - *Already in Delime*: same trip, kind, minute, amount, currency, name and people. Skipped by default, so importing the same file twice is harmless.
  - *To import*: everything else, included by default, each with a switch to skip it.
- **"Suggest categories"** fills rows filed as Other with the category suggestion (§4.7). Each suggested row shows it and can be reverted before Import.
- **Import** saves everything in one write with source Imported. Split mode is inferred: Equal when the split amounts are exactly the equal split among those people, in any order; otherwise Exact. Editing an imported purchase keeps its stored split amounts unless I change the total or the people in the split, so a rename never moves a cent. Then: "Imported 4 trips, 63 purchases and 5 payments" with Done.
- **Export:** Settings → Export CSV (all trips) and the trip's menu → Export CSV (that trip), through the share sheet, named `Delime 2026-11-27.csv` and `Delime – Thassos, Greece.csv`. `rate` is written only when the currencies differ.
- **Golden check:** a DelimeCore test reads `imports/android-trips.csv` and `imports/android-expected.json` when both exist (skipped otherwise, using Swift Testing's `.enabled(if:)`). For every trip it asserts the purchase and payment counts, the total, and every person's paid, share and net, to the cent. M6 isn't done until this passes on the real files. If the files haven't arrived yet, park it as a blocker and keep building.

## 4. Features (v1): decided

### 4.1 Trips
- The home screen is the list of trips. A trip has a name, a type (vacation, household, couple, event, other, each with an SF Symbol), a currency, optional start and end dates, a colour from the palette, and a status (active or archived).
- Create, edit, archive, unarchive and delete. Deleting a trip asks first, because it removes its purchases, payments and receipt photos. Everything else in the app uses undo instead of confirmation.
- Each row shows the colour and type symbol, name, dates ("9–13 Sep 2026"), number of people, total spent, and "€84.00 to settle" (the sum of positive balances) or "Settled". Rows are sorted by most recently changed, with Archived in its own section below.
- A trip's currency can be changed only while it has no purchases or payments. After that it's shown read-only with the reason.
- Empty state: "Start your first trip", plus "Import from CSV" and "Restore a backup".

### 4.2 Currencies
- Every trip has a currency. A new trip defaults to the last currency used for a trip (EUR at first). A purchase can be in any currency: a chip next to the amount defaults to the trip's and opens a searchable ISO 4217 list with the trip currency, home currency, EUR and recently used ones first.
- **Rates are typed by me.** They're stored as "1 <code> = x <home currency>", with EUR prefilled at 61.5 while home is MKD. Picking a currency with no rate shows an inline field ("1 USD = ___ ден") before Save. A rate is entered once, reused, and editable in Settings → Exchange rates. Changing a rate never changes a saved purchase.
- A purchase stores its original amount and currency. When that currency differs from the trip's, it also stores the rate used (locked at save, shown and editable in that purchase's editor) and the amount in the trip currency. Payer and split amounts stay in the purchase currency. Their trip-currency values are allocated from the converted total by largest remainder, so trip balances are exact to the cent.
- Balances, the settle-up plan and recorded payments are in the trip currency.
- **Home currency** (Settings, default MKD). When a trip's currency differs from it, the trip's totals and settle-up amounts show the home value beside them at today's typed rate ("€84.00 · 5.166 ден"). A Settings switch, "Show home currency", turns this off (default on). Changing the home currency asks me to re-enter rates; saved purchases keep their locked rates.
- **MKD's smallest unit in Delime is the whole denar** (0 minor digits; deni aren't used in practice, as Tally's DECISIONS #6 found). Amounts, splits, conversion into MKD and settle-up all work in whole denars, so an MKD trip can always reach "Everyone is settled". This differs from Tally, which stores deni and only hides them. Other currencies use their ISO minor digits.
- Formatting as in Tally: `FormatStyle.Currency` with the device locale, "ден" for MKD, and amounts in `.monospacedDigit()`. Conversion rounds half away from zero.

### 4.3 Categories
- **Built-ins are the Flutter app's eight, with the same names** (import depends on them): Food `fork.knife`, Drinks `wineglass.fill`, Transport `car.fill`, Accommodation `bed.double.fill`, Groceries `cart.fill`, Activities `figure.hiking`, Shopping `bag.fill`, Other `square.grid.2x2.fill`. Each has a palette colour.
- Custom categories are first class: a name, an SF Symbol and a colour. Add them in Settings → Categories or from the purchase editor ("New category…"); import creates one for each unknown name (symbol `tag.fill`). Rename, change the symbol and colour, reorder, archive (keeps history and hides it from pickers). Deleting one that's in use asks which category receives its purchases. Categories are shared by all trips.

### 4.4 Purchases
- Fields: name, amount and currency (plus the rate when the currency differs), category, date and time (default now, and editable, which the Flutter app couldn't do), paid by, split, note, receipt photos, and source (manual, imported or scanned).
- **One add/edit sheet, amount first** with the number pad, then name, category row (the suggestion first, then recents, then "More"), paid by, split, date, note and receipts. The defaults are: paid by the last payer used in this trip (the first person otherwise) for the whole amount, split equally among everyone in the trip. With the defaults, saving takes the amount, the name and Save.
- **Paid by:** one payer by default. I can add more payers, each with an amount, with a live "€12.00 left to assign" or "€3.00 over".
- **Split between:** Equal (people can be switched out), Exact (an amount each), Percent (must total 100%, stored as basis points), Shares (whole-number weights). All of them reconcile exactly. An equal split hands leftover minor units out one per person from the top (€10.00 ÷ 3 → 3.34, 3.33, 3.33). Percent and shares use the largest-remainder rule, with ties going to the earlier person. A payer doesn't have to be in the split.
- Save stays disabled until both the payers and the split equal the amount, with one line saying what's off. Editors keep a draft when dismissed by swipe, so typed input is never lost.
- **The trip screen** lists purchases newest first, grouped by day with day totals. A row shows the category badge, the name, the amount (plus the trip-currency amount when different), "Ana paid" or "Ana and 2 others paid", and a receipt symbol when photos exist. `.searchable` covers name, note, category and person. Tapping a row opens the editor; swiping deletes it, with an undo toast.
- **Receipt photos:** from the camera or the photo library, several per purchase. They open full screen with zoom and share, and deleting one offers undo. They're saved as JPEG (long edge at most 2048 px) in Application Support/Receipts. **The model stores the file name only, never an absolute path.** The Flutter app stored absolute paths, and those break when iOS moves the app container during an update.

### 4.5 People
- People belong to a trip. Add (the name field suggests names from my other trips), rename, change colour (new people get the least-used palette colour), delete. Deleting someone who appears in a purchase or payment is blocked, with a message naming those purchases.
- Avatar: initials (first letters of the first and last word, at most two) on their colour.

### 4.6 Settle up
- **Balances:** each person's paid, share and balance. Green means they get money back and red means they owe, always with words ("gets back €12.00", "owes €8.50"); colour is never the only signal.
- **The plan,** with a "Simplify debts" switch remembered per trip (default on; the Flutter app forgot it). On: the fewest payments (the biggest debtor pays the biggest creditor, repeat). Off: direct payments per pair, netted only between the two people. Port the Flutter `SettlementService` exactly. Equal amounts are tie-broken by name (case-insensitive), then id. That's the order the Flutter app loads people in, so an imported trip shows the same plan as on Android.
- Each plan row ("Ana pays Marko €20.00") has **Mark as paid**: the amount (prefilled, editable for a partial payment), the date (now) and an optional note ("cash", "Revolut"). Recorded payments reduce the balances and are listed under History, newest first, with swipe to delete and undo.
- When everyone is even: "Everyone is settled", with the trip total.
- Home-currency values appear beside amounts as described in §4.2.

### 4.7 Apple Intelligence (on device)
Both features use FoundationModels on the device. Check `SystemLanguageModel.default.availability`. When the model isn't available (Apple Intelligence off, model still downloading, an unsupported language), each feature quietly uses its fallback and the app never nags about it. The model calls sit behind a small protocol so tests can use a stub. Nothing the model produces is saved without my confirmation.

- **Category from the name.** While I type a purchase name (debounced), suggest a category in this order:
  1. My own history: purchases with the same normalized name (ignoring case and diacritics, with Latin and Cyrillic treated as the same) → the most used category in the last 365 days.
  2. A built-in word list in DelimeCore: about 150 English and Macedonian words in Latin and Cyrillic (`gorivo`/`бензин` → Transport, `kafe`/`кафе` → Drinks, `vecera`/`вечера` → Food, `market`/`маркет` → Groceries, `hotel`/`apartman` → Accommodation, …).
  3. The on-device model picking one of my active categories, using guided generation limited to their names.

  The suggestion is preselected while I haven't picked a category myself; picking another one wins. Import's "Suggest categories" uses the same code.
- **Scan a receipt.** "Scan receipt" sits in the trip's add menu and in the add sheet. It uses the VisionKit document camera, or a photo from the library; Vision reads the text. The model fills a `ReceiptDraft` (merchant, total, currency, date) through guided generation. The total is parsed with DelimeCore's `AmountParser` (ported from Tally; it handles `1.234,56`, `1 234,00 ден` and `€12.50`). The currency comes from a symbol or code, otherwise the trip currency; the date from common formats, otherwise now. The add sheet then opens prefilled, with the scan attached as a receipt and the merchant as the name, and I confirm or fix and save. Without the model, the total comes from the line with a total keyword (TOTAL, ВКУПНО, ИЗНОС, SUMME, ΣΥΝΟΛΟ, …), otherwise the largest amount, and the name stays empty.

### 4.8 Backup and restore (iCloud Drive)
Reuse Tally's automatic backup (`Tally/Features/Settings/AutoBackup.swift`, `AutoBackupSection.swift`, TallyCore `AutoBackup.swift`) and its rules in Tally's `docs/SPEC.md` §5.28, with these differences:
- **Settings → Backup and data:**
  - Automatic backup: a switch that opens the folder picker, then Folder, Last backup, Back up now and the failure row, with Tally's footers adapted.
  - Export backup and Restore from backup.
  - Import CSV and Export CSV (§3.6).
  - Delete all data.
- **Format:** versioned JSON (`"format": "delime-ios-backup"`, `"version": 1`) holding every model plus the home currency, "Show home currency", the rates and the lock mode. Restore validates the whole file before deleting anything, asks first, then replaces all data.
- **Receipt photos:** a manual export is one file with the photos embedded (base64), so it can be AirDropped or saved anywhere. Automatic backups write the JSON without images, plus a `Receipts` folder beside it with one file per photo (`<receipt-id>.jpg`). Each file is written once and never rewritten, and deleted only when none of the kept backups refers to it. Restore takes embedded images, or reads them from that folder.
- **When:**
  - On activation, when the last saved backup is 20 or more hours old (as in Tally).
  - When the app goes to the background, if anything changed since the last saved backup; this replaces that day's file. Trips change in bursts, and a day of purchases shouldn't depend on reopening the app. Finish the write inside a background task.
  - No background refresh and no BGTask.
- **Keeping, naming and safety** follow Tally's rules: the 14 newest days plus the first backup of each of the 12 newest months; files named `Delime Backup 2026-11-27.json`; nothing is written while there are no trips; the 3-day failure warning. That warning is the app's only notification, so ask for notification permission when automatic backup is turned on, not before.
- Delete all data turns automatic backup off, and its confirmation says so.

### 4.9 Face ID lock
Reuse Tally's `Tally/Features/Lock/` (`LockGate`, `LockPolicy`, `LockScreen`). Settings → Face ID offers Off, On launch, or **After 5 minutes away (default)**. It uses `deviceOwnerAuthentication` with passcode fallback, shows a privacy cover in the app switcher while the lock is on, and a cold launch starts locked.

### 4.10 Settings
- Settings opens from the Trips toolbar. It holds Home currency, Show home currency, Exchange rates, Categories, Face ID, Backup and data (§4.8), and About (version, plus "Everything stays on this iPhone").
- DEBUG builds add the Developer menu.

### 4.11 Developer menu (DEBUG only)
- **Seed demo data,** three trips:
  - a EUR beach trip with 4 people;
  - an MKD household;
  - an archived trip mixing USD and EUR.

  Together they use every split mode, purchases with several payers, recorded payments and receipt photos.
- **Wipe data.**
- **Import the CSV test fixture.**
- **Open the receipt scan** with a bundled sample receipt image.

Launch arguments: `-DelimeDemoData YES`, `-DelimeSkipLock YES`, `-DelimeRoute <route>`.

## 5. Phase 1: Recon (no code)

Check and report in one short list:
- `xcodebuild -version`, installed iOS simulator runtimes, and whether "iPhone 17" on iOS 27 is available.
- `xcodegen --version` (install with Homebrew if missing), and `git config user.name` and `user.email`.
- Loaded plugins and skills: ponytail, unslop, apple-hig, swiftui-expert, and whether the XcodeBuildMCP server is connected. For anything missing, give me the exact install command and continue; none of it blocks.
- Whether FoundationModels works in the simulator on this Mac. This decides whether the AI paths can be screenshotted or only checked on the phone.
- Whether `imports/android-trips.csv` and `imports/android-expected.json` exist yet.
- Read: Tally's `KICKOFF.md`, `CLAUDE.md`, `docs/SPEC.md` (§4, §5.11, §5.13, §5.18, §5.28) and `docs/DECISIONS.md`, plus every Tally file this brief names. Read the Flutter app's `README.md`, `lib/` and `test/`.

## 6. Phase 2: Spec confirmation

Ask in one AskUserQuestion call:
1. The iOS version on my iPhone (Settings → General → About). This confirms the deployment target of 27.0.
2. The signing team: the same as Tally's (`7JRG2CVVUX`)?

Then write `docs/SPEC.md` from this file: intent, goals, non-goals, anti-goals, decided behavior per feature, data model, screen list, risks. Write `docs/PLAN.md` with the milestones and acceptance criteria, and `docs/DECISIONS.md` with your calls so far. Show me a summary of at most 40 lines, then ask one last question: "Start building" / "Change something". After "Start building", ask nothing else unless blocked.

**Data model to start from** (your call to refine; log changes):
- `Trip`: id, name, type, currencyCode, startDate?, endDate?, colorIndex, isArchived, simplifyDebts, createdAt, updatedAt. It owns people, purchases and payments, which are deleted with it.
- `Person`: id, name, colorIndex, sortIndex, trip.
- `Purchase`: id, name, amountMinor, currencyCode, rateToTrip (a decimal string, nil for the same currency), tripAmountMinor, date, note, splitMode, payers and splits (arrays of a Codable `Portion`: personID, amountMinor, weight?), category, receipts (deleted with it), source, createdAt, updatedAt.
- `Payment` (a recorded settle-up): id, from and to (Person), amountMinor (trip currency), date, note, trip.
- `Receipt`: id, fileName, createdAt, purchase.
- `Category`: id, name, symbol, colorIndex, sortIndex, isArchived, builtInKey?.
- Kept in `UserDefaults`: home currency, show home currency, rates (`[code: decimal string]`), lock mode, the last trip currency, and the automatic-backup state.

## 7. Phase 3: Scaffold

Create this structure (deviate only with a reason logged in `docs/DECISIONS.md`):

```
delime-ios/
├── CLAUDE.md
├── README.md
├── KICKOFF.md                 (this file)
├── TESTFLIGHT.md              (written at the end)
├── project.yml
├── Delime.xcodeproj           (generated, committed)
├── .claude/                   (already in place, adapted from Tally)
│   ├── settings.json
│   ├── skills/
│   │   ├── verify/SKILL.md
│   │   ├── delime-design/SKILL.md
│   │   └── money-and-splits/SKILL.md
│   └── agents/ui-reviewer.md
├── .githooks/commit-msg
├── docs/
│   ├── SPEC.md
│   ├── PLAN.md
│   └── DECISIONS.md
├── imports/                   (gitignored; Android data for the golden check)
├── scripts/                   (check.sh, shoot.sh, sync-strings.sh, make-icon.swift, adapted from Tally)
├── Packages/DelimeCore/
│   ├── Package.swift
│   ├── Sources/DelimeCore/
│   └── Tests/DelimeCoreTests/  (plus small CSV and receipt-text fixtures)
├── Delime/
│   ├── App/                   (@main, root, routes, lock gate)
│   ├── Models/                (SwiftData models)
│   ├── Store/                 (container, Ledger write layer, Settings)
│   ├── Features/
│   │   ├── Trips/  Trip/  Purchase/  SettleUp/  People/
│   │   └── Categories/  Import/  Backup/  Scan/  Settings/  Lock/
│   ├── Intelligence/          (FoundationModels: category suggestion, receipt reading)
│   ├── DesignSystem/
│   ├── Debug/
│   └── Resources/             (Assets, Localizable.xcstrings, PrivacyInfo.xcprivacy, sample receipt)
└── DelimeTests/
```

**CLAUDE.md**: concise (under ~200 lines), written for future Claude sessions:
- What Delime is (3 lines), with pointers to SPEC, PLAN and DECISIONS.
- Exact commands: generate, build, test (package and app), run on the simulator with demo data, take screenshots.
- An architecture map: where each kind of code goes.
- The conventions (§9) and design rules (§10), condensed.
- The four working principles from Tally's `CLAUDE.md` "How to work" section (think before coding, simplicity first, surgical changes, goal-driven execution), adapted. No fetch is needed.
- The git rules (§11), stated in full, and the definition of done (§12).

**`.claude/` is already in place.** It was copied from Tally and adapted to Delime. Keep it and commit it with the scaffold. Change it only where the code turns out to differ (for example the route list in `verify`), in the commit of that work.

**.claude/settings.json**: Tally's, unchanged (`attribution` empty, the same `enabledPlugins` and permission rules). It allows `xcodebuild`, `xcrun`, `xcodegen`, `swift`, `git`, `plutil`, `sips`, `open`, the XcodeBuildMCP server, and WebFetch on developer.apple.com. It denies `git push`, adding remotes, `sudo`, and reading `~/.ssh` and other credential folders. Machine-specific settings go in `.claude/settings.local.json` (gitignored).

**Project skills** (already written), each a short SKILL.md with a precise description:
- `verify`: the exact build → test → run → screenshot loop, adapted from Tally's.
- `delime-design`: tokens, components and when to use each, copy rules, and the anti-slop checklist.
- `money-and-splits`: money representation, currencies and locked rates, the split rules and the settlement algorithms, with the edge cases from the tests.

**Subagent** `.claude/agents/ui-reviewer.md` (already written): Tally's reviewer adapted to Delime and `delime-design`.

**Git:**
- `git init -b main`.
- Tally's `.gitignore`, plus `imports/`.
- Tally's `.githooks/commit-msg`, which strips `Co-Authored-By:`, `Claude-Session:` and "Generated with" lines; then `git config core.hooksPath .githooks`.
- Use my global git identity.

**project.yml**:
- An app target `Delime`, a unit test target `DelimeTests` (Swift Testing) and the local package `DelimeCore`. Automatic signing with the team from §6.
- Info.plist:
  - display name;
  - `ITSAppUsesNonExemptEncryption = NO`;
  - `NSFaceIDUsageDescription` ("Delime uses Face ID to keep your trips private.");
  - `NSCameraUsageDescription` ("Delime uses the camera to photograph and scan receipts.");
  - a CSV document type (Viewer, Alternate) with `LSSupportsOpeningDocumentsInPlace = NO`;
  - portrait only.
- No App Groups, no background modes, no iCloud entitlement (the folder picker and security-scoped bookmarks need none, as in Tally).
- `PrivacyInfo.xcprivacy` declaring the required-reason APIs used and no tracking.

End the phase with an empty app that builds and launches on the simulator and with the docs written. The scaffold is the first commit on `main`: `Scaffold project`.

## 8. Phase 4: Build

Milestones, each with acceptance criteria written into `docs/PLAN.md`:

| # | Milestone | Depends on |
|---|-----------|------------|
| M1 | DelimeCore (money, currencies, `AmountParser`, conversion, split math, balances and both settlement plans, CSV read and write, backup DTOs, category matching, receipt fallback parser), with the Flutter tests ported; SwiftData models, `Ledger`, settings, DEBUG seeder, app shell | — |
| M2 | Trips list and trip editor (archive, delete), people | M1 |
| M3 | Purchases: the editor (currencies and rates, payers, four split modes, date, note), the trip screen with search, delete with undo, receipt photos | M2 |
| M4 | Settle up: balances, the plan, the simplify switch, mark as paid, history | M3 |
| M5 | Categories management, and category suggestions (history, word list, model) | M3 |
| M6 | CSV import (preview, fixes, duplicates, suggestions), CSV export, the golden check | M4, M5 |
| M7 | Backup: manual export and restore, automatic iCloud Drive backups with receipt photos | M3 |
| M8 | Receipt scanning | M5 |
| M9 | Settings: home currency, exchange rates, Face ID lock, delete all data | M1 |
| M10 | Polish: empty states, accessibility, haptics, app icon, final reviews, README, TESTFLIGHT | all |

If dynamic workflows (ultracode) are on, run independent milestones in parallel waves: M2 ∥ M9, then M3, then M4 ∥ M5 ∥ M7, then M6 ∥ M8, then M10. Rules for parallel work:
- Only the coordinator edits `project.yml` and the SwiftData models.
- Each agent works in its own git worktree, on its own branch, in its own feature folders.
- The coordinator lands each branch as described in §11 and builds and tests `main` after each one.

If workflows are off, go in order.

The loop for every milestone:
1. Write or extend DelimeCore tests first.
2. Implement with the least code that fully meets the spec. Ponytail's minimalism applies to code, never to dropping features from SPEC.md.
3. Build with zero warnings and run all tests.
4. Launch on the simulator with demo data and screenshot every new screen in light mode, dark mode and the largest accessibility text size.
5. Run the `ui-reviewer` subagent on the screenshots and fix what it flags that is real.
6. Update `docs/PLAN.md` and land the work on `main` per §11.

**Required DelimeCore tests** (Swift Testing):
- **Ported from Flutter:**
  - every case in `test/utils/split_test.dart` and `test/services/settlement_service_test.dart`;
  - the `splitEqually` cases in `test/utils/money_test.dart` (its Double, fixed-61.5 and en_US formatting cases are replaced by the rules above);
  - the logic behind the simplify-toggle, mark-settled and delete-settlement cases in `test/state/app_state_test.dart`, tested directly on DelimeCore.
- **Settlement:**
  - The README example: John and Marc each pay €5 of a €10 dinner split between John, Eve, Marc and Amy → exactly 2 payments, which with the name tie-break are "Amy pays John €2.50" and "Eve pays Marc €2.50".
  - The direct (unsimplified) plan.
  - Recorded payments reducing balances.
- **Conversion:** largest-remainder allocation of converted totals to people, so trip balances always sum to zero; zero-digit (JPY), three-digit (KWD) and whole-denar MKD amounts.
- **`AmountParser`:** Tally's cases plus receipt formats.
- **CSV:**
  - export → import round trip unchanged, including a trip with no purchases and a person with no activity;
  - quoting, semicolons and a BOM;
  - all three date forms;
  - the equal-split shorthand;
  - every "needs a fix" reason;
  - duplicates;
  - trip-column precedence.
- **Backup:** round trip; refuses newer versions and non-Delime files; embedded and folder receipts; Tally's retention cases.
- **Category matching:** normalization (Latin and Cyrillic, diacritics), history ranking, the word list.
- **Receipt fallback parser:** at least 15 OCR text fixtures (Macedonian, Greek, Austrian and Slovak receipts).
- **Golden import check** (§3.6).

Whatever the simulator can't prove goes into an on-device checklist in `TESTFLIGHT.md`: Face ID, the camera and document scanner, model suggestions and receipt reading, the iCloud Drive folder, "Open in Delime", and the background-time backup.

## 9. Engineering conventions

- **Money:** store `Int64` minor units plus an ISO 4217 code. Use `Decimal` only at parse, format and convert boundaries; never `Double` or `Float` for money. Respect each currency's minor digits. Never add amounts in different currencies; balances use the trip-currency amounts. Every split and every conversion reconciles to the exact total.
- **Dates:** store `Date`; do day grouping and CSV local times with `Calendar` in the device time zone.
- **Architecture:** SwiftUI views plus small `@Observable` services through `@Environment`. No MVVM boilerplate, no coordinators, no TCA.
  - Lists read with `@Query`.
  - Every write goes through one `Ledger` on the main context. Tally removed its background `ModelActor` for this reason (its DECISIONS #63).
  - A failed save shows "Couldn't save · Nothing was changed. Try again.", never plays the success haptic, and never closes the editor (Tally #72).
- **Concurrency:** Swift 6 strict checking with approachable concurrency, as in Tally (#21). UI and the main `ModelContext` stay on `@MainActor`; models stay nonisolated.
- **Files:** receipt photos and anything else on disk are referenced by names relative to a known directory, never by absolute paths.
- **Code:** feature folders, small files, names that follow the Swift API Design Guidelines, no force unwraps outside tests. Use `os.Logger` instead of `print`, with names, amounts and notes logged as `.private`.
- **SwiftUI:** a preview for every screen with an in-memory container and sample data; no `AnyView`; stable identities in lists.
- **Text:** every user-facing string in the String Catalog (run `scripts/sync-strings.sh` after adding strings); dates and numbers formatted for the locale.
- **Accessibility:** labels and values on every icon-only control and avatar; Dynamic Type up to AX5; 44 pt tap targets; Reduce Motion and Increase Contrast respected; colour never the only signal (balances always say "owes" or "gets back").
- **No networking, no analytics, no crash-reporting SDKs.** The definition of done includes a grep proving there's no `URLSession`.

## 10. Design direction

- **Native first.** `NavigationStack` with Trips at the root and Settings from its toolbar. Use sheets with detents, `List` and `Form`, `.searchable`, `ContentUnavailableView` and `Menu`. Don't hand-roll glass or blur; system components already adopt Liquid Glass. The one custom glass element is the floating add button on the trip screen (as in Tally).
- **Proposed trip screen:**
  - A summary section at the top: the total, "€84.00 to settle" leading to Settle up, and a row of people's avatars leading to People.
  - Below it, the purchases grouped by day.
  - A toolbar menu: Edit trip, People, Export CSV, Archive, Delete.

  This replaces the Flutter app's three-tab trip shell, which doesn't fit a push hierarchy. Adjust it if screenshots show a better layout, and log why.
- **Accent: petrol blue**, `#0B6F8A` in light mode and `#43B8D4` in dark mode. It sits between Tally's teal and indigo, so it's related to Tally but not the same. Measure it at ≥ 4.5:1 wherever it colours text. Balances use system green and red, always with words.
- **Palette:** Tally's 12-colour category palette (`Tally/DesignSystem/CategoryPalette.swift`, light and dark columns, all pairs ≥ 4.5:1) for categories, people and trips.
- **Type and numbers:** system fonts only; amounts use `.monospacedDigit()`; on a trip, the "to settle" amount is the first thing I read.
- **Motion and feedback:** short, purposeful animation; `.sensoryFeedback` on save, delete and mark as paid; Reduce Motion respected.
- **UX rules:**
  - Every tap gives visible feedback within about 100 ms.
  - Undo instead of confirmation, except deleting a trip, restoring a backup and deleting all data.
  - Never lose typed input.
  - Show options instead of making me remember them (suggested names, recent categories).
  - Ask for the minimum: amount and name.
- **Copy:** short, plain, sentence case, numbers first. No exclamation marks, no "Oops", no emoji in UI text, no celebration ("Everyone is settled", not "All square!").
- **Anti-slop checklist:** no gradients behind content, no cards inside cards, no decorative charts, no emoji as icons, no "AI insight" sentences, no tiles repeating the same number, no sparkle badges on AI features (a suggestion looks like any other suggestion). Every element answers a question I actually have.
- **App icon:** original and simple, generated programmatically like Tally's `scripts/make-icon.swift`, on the accent colour. I may replace it later in Icon Composer.
- Use the `apple-hig` and `swiftui-expert` skills while building UI. In M10, run `unslop` over the UI copy and code and `/ponytail-review` over the whole codebase, and fix what they find.

## 11. Git rules

- **Every feature or fix lands on `main` as exactly one commit with a clear message.** Don't flood `main` with small commits.
- **Do the work on a short-lived branch** (`git switch -c settle-up`) and commit there as often as you like. Then land it as one commit and delete the branch:

  ```sh
  git switch main
  git merge --squash settle-up
  git commit
  git branch -D settle-up
  ```

  No merge commits, no "WIP", "fixup" or "Review fixes (n of m)" commits on `main`.
- **What counts as one feature:** one coherent capability from `docs/PLAN.md` (for example Trips list, Purchase editor, Settle up, CSV import, Automatic backup, Receipt scanning). Expect v1 to land as roughly 15–25 commits on `main`, not hundreds.
  - Fixes from reviews and screenshots made while a feature is still on its branch are part of that feature's commit.
  - A bug found after its feature has landed is one fix commit.
  - Polish from one review pass (copy, spacing) lands as one commit for that pass.
- **Docs travel with the work.** `docs/PLAN.md`, `DECISIONS.md` and `SPEC.md` changes go into the commit of the work they describe, never separate doc-only commits.
- **Messages:** a subject line in the imperative, at most 60 characters, that names the feature or fix (`Add settle-up with recorded payments`, `Fix rounding in percent splits`). A feature commit gets a short body: what it contains (3–6 bullets) and anything non-obvious. No prefixes (`feat:`), no emoji, no `Co-Authored-By`, no "Generated with", no session links; the commit-msg hook strips them anyway.
- **`main` builds and passes all tests at every commit.**
- **Parallel waves:** each agent works in its own git worktree and branch. The coordinator lands branches one at a time with `merge --squash`, builds and tests after each, then removes the worktree.
- **History:** never push, never add remotes, never rewrite the history of `main`. The tree is clean at every milestone end.

## 12. Definition of done

- Every feature in `docs/SPEC.md` works and `docs/PLAN.md` is fully checked off.
- The golden import check passes on the real Android files, or is listed as a blocker if they never arrived.
- `swift test` and the app tests pass with zero compiler warnings.
- The Release configuration compiles for a generic iOS device (`CODE_SIGNING_ALLOWED=NO`), proving an archive will build.
- `grep -rnE "URLSession|import Network" Delime Packages/DelimeCore/Sources` finds nothing.
- Every screen is screenshotted (light, dark, AX5) and reviewed; empty, loading and error states exist.
- Demo data and the developer menu exist only in DEBUG builds.
- The app icon, launch screen, display name, privacy manifest and encryption flag are all set.
- `README.md` and `TESTFLIGHT.md` are written, and `git log --oneline main` reads as a short list of features and fixes.

## 13. Handoff

Write `TESTFLIGHT.md` for steps I do myself (don't touch Xcode signing, App Store Connect or TestFlight):
1. Open the project in Xcode; confirm the team, signing and the bundle ID `dev.zimbakov.delime`.
2. Create the App Store Connect record: name "Delime – Split Trip Costs" (fallbacks "Delime Trip Splitter", "Delime Split DZ"), the bundle ID, SKU `delime-ios`.
3. Product → Archive → Distribute App → TestFlight Internal Only; upload; wait for processing; install with the TestFlight app.
4. **Move my data:**
   - Get `imports/android-trips.csv` to the iPhone (AirDrop or iCloud Drive) and open it with Delime.
   - Compare each trip's preview balances with the Android Settle screen, then Import.
   - Keep the Android app installed and don't update it until every trip matches.
5. Turn on automatic backup and choose a folder in iCloud Drive (iCloud Drive › Delime). Then do one test backup and restore.
6. The on-device checklist for everything the simulator couldn't verify.
7. How to bump the build number for the next upload.

Then send me a final message: what's built, what to do first on the phone, known limitations, and up to 5 ideas for v2.
