# Plan

Source of truth for progress. Check an item only when it is verified (tests, build or a reviewed screenshot). Workflows are off, so milestones run in order; each lands on `main` as one squashed commit per feature (KICKOFF §11).

Legend: `[x]` done and verified · `[~]` done, device check pending (listed in TESTFLIGHT.md) · `[!]` blocked (see Blockers) · `[ ]` open.

## Phase 1–2 — Recon and spec
- [x] Recon: Xcode 27.2, iPhone 17 on iOS 27.0, XcodeGen 2.46.0, plugins installed, FoundationModels works in the simulator
- [x] Android data: the owner's Flutter backup (`imports/android-backup.json`, 4 trips, 16 people, 67 purchases, 5 payments) converted to `imports/android-trips.csv` and `imports/android-expected.json`
- [x] Owner answers: iOS 27.2.1 (target 27.0), team `7JRG2CVVUX`
- [x] `docs/SPEC.md`, `docs/PLAN.md`, `docs/DECISIONS.md`

## Phase 3 — Scaffold
Evidence: `scripts/check.sh` green (1 + 1 tests, 0 warnings), app launched on iPhone 17 (iOS 27.0).
- [x] `git init -b main`, `.gitignore` (Tally's + `imports/`), `.githooks/commit-msg`, `core.hooksPath`
- [x] `project.yml` (app `Delime`, tests `DelimeTests`, package `DelimeCore`; Info.plist keys, CSV document type, portrait, iPhone only), generated `Delime.xcodeproj` committed
- [x] `PrivacyInfo.xcprivacy`, asset catalog (AccentColor, LaunchBackground, AppIcon), empty String Catalog
- [x] `scripts/` (check, shoot, sync-strings, make-icon) adapted from Tally, plus `convert-android-backup.swift`
- [x] `CLAUDE.md`, `README.md` stub; `.claude/` kept as delivered
- [x] Empty app builds and launches on iPhone 17; `swift test` and app tests pass; commit `Scaffold project`

## M1 — DelimeCore, models, Ledger, shell
Acceptance: all required DelimeCore tests below pass; models and Ledger covered by app tests on an in-memory container; demo data seeds; the shell launches on every route; 0 warnings.
Evidence: 102 DelimeCore tests (17 receipt fixtures), golden check green on the real Android CSV (4 trips, every person's paid/share/net to the cent), 10 app tests, 0 warnings, shell launched with demo data.
- [x] `Money`, `CurrencyInfo` (MKD 0 digits), `MoneyFormatting`, `AmountParser` (Tally's cases + receipt formats), `CurrencyConverter` + `RateTable` (half away from zero; JPY, KWD, MKD)
- [x] `SplitMath` (equal, exact, percent bp, shares; ported Flutter tests), trip-currency allocation by largest remainder (balances sum to zero)
- [x] `SettlementService`: balances with payments, simplified plan (Flutter tests, README example → "Amy pays John €2.50", "Eve pays Marc €2.50"), direct plan, recorded payments, simplify/mark/delete logic from `app_state_test`
- [x] `DelimeCSV` reader and writer (quoting, semicolons, BOM, three date forms, equal shorthand, every fix reason, trip-column precedence, round trip incl. empty trip and idle person)
- [x] `ImportPlanner` (grouping, people, duplicates, preview balances, split-mode inference)
- [x] `BackupDocument` (round trip, refuses newer and non-Delime, embedded and folder receipts), `AutoBackupPolicy` (Tally's retention cases, background rule, receipt pruning)
- [x] `CategoryMatcher` (normalization Latin/Cyrillic/diacritics, history ranking, word list of 150+ terms)
- [x] `ReceiptTextParser` (17 OCR fixtures: Macedonian, Greek, Austrian, Slovak)
- [x] Golden import check on `imports/` (skipped when the files are absent)
- [x] SwiftData models, container, `Ledger` (all writes, rollback on a failed save), `Settings`, built-in categories, receipt file store
- [x] DEBUG seeder (3 trips), launch arguments, `AppRoute`, app shell (NavigationStack, Trips root, Settings sheet), DesignSystem basics (tokens, palette, `MoneyText`, `BalanceText`, `CategoryBadge`, `PersonAvatar`, `UndoToast`, `FloatingAddButton`, save error alert)

## M2 — Trips and people
Acceptance: create/edit/archive/unarchive/delete (asks) a trip; currency locked once used; rows show dates, people, total, to settle; empty state; people add (suggested names), rename, colour, delete blocked with names; screenshots reviewed.
Evidence: 12 app tests (Ledger, date order, inflection), 0 warnings; trips, empty, trip, people, new and edit trip shot in light, dark and AX5; review found 12 items (accent not applied, AX5 clipping, US date order, wrapping, separators, copy), all fixed and re-shot.
- [x] Trips list with active/archived sections, rows, empty state; archive with undo; delete asks
- [x] Trip editor (name, type, currency, dates, colour, people for a new trip), currency lock with reason, draft kept on swipe
- [x] Trip summary (to settle first, home value, total, people) and toolbar menu (edit, people, archive, delete)
- [x] People screen and person editor; least-used colour; suggestions from other trips; delete blocked with names, undo otherwise
- [x] Screens screenshotted (light, dark, AX5) and reviewed

## M3 — Purchases
Acceptance: typical purchase in amount + name + Save; all split modes reconcile; multi-payer with live remainder; foreign currency with inline rate and locked rate; editable date; draft survives swipe-dismiss; trip screen grouped by day with search; delete with undo; receipts add/view/zoom/share/delete with undo; screenshots reviewed.
Evidence: 18 app tests (incl. 7 purchase-form tests: defaults, problems, every split mode, payer outside the split, rates locked/typed/inverted, imported equal split kept), 0 warnings; trip, new purchase, 5 edit states and the receipt viewer shot in light, dark and AX5; review found 12 items (AX5 overlaps and wrapping, rate shown with 10 decimals, dark viewer title, chip row clipping), all fixed and re-shot.
- [x] Purchase editor (keypad, currency chip + picker, inline rate, rate row, name, category row, paid by, split modes, date, note, receipts), draft store
- [x] Trip screen (summary, day groups, day totals, rows, search, swipe delete + undo, toolbar menu, add button)
- [x] Receipt photos (camera, library, JPEG ≤ 2048 px, file names only, viewer with zoom and share, delete with undo)
- [x] Screens screenshotted and reviewed

## M4 — Settle up
Acceptance: balances with words; plan on/off remembered per trip; mark as paid (partial, date, note); history with swipe delete + undo; "Everyone is settled"; home-currency values; screenshots reviewed.
Evidence: 20 app tests (simplify per trip, partial payment), the ported Flutter settle-up logic in DelimeCore; settle, direct, settled, history and Mark as paid shot in light, dark and AX5; review found 12 items (44 pt targets, home values, balances not adding up after payments, AX layouts, VoiceOver labels, over-payment footer, docs), all fixed and re-shot.
- [x] Settle up screen (plan with Mark as paid, Simplify debts per trip, balances in words, history with swipe delete and undo, "Everyone is settled" with the total), Mark as paid sheet (partial and over-payments explained)
- [x] Screens screenshotted and reviewed

## M5 — Categories and suggestions
Acceptance: categories CRUD, reorder, archive, delete-in-use moves purchases (undo); suggestions from history, word list, model (stubbed in tests), preselected until the owner picks.
Evidence: 25 app tests (unique names, delete moving purchases with undo, built-ins protected, reorder, suggestion order history → word list → model with stubs); the on-device model answered in the simulator; categories, new category, move-on-delete and a live suggestion ("Бензин" → Transport) shot in light, dark and AX5; review found 10 items (chip row clipping, More styling, glass move sheet, copy, colours), 9 fixed, 1 rejected (the "Th…" at the sheet edge is the trip screen behind the sheet corner).
- [x] Categories list + editor (symbol and colour pickers) + move sheet; archive and unarchive with undo; "New category…" from the editor's More
- [x] `CategorySuggester` (history, word list, then the on-device model after a pause; model behind a protocol), preselected until the owner picks
- [x] Screens screenshotted and reviewed

## M6 — CSV import and export
Acceptance: preview by trip with balances; fix/duplicate/to-import states; row editor; suggest categories with revert; one-write import; done summary; export all and per trip; Open in Delime; golden check passes on real files.
Evidence: 28 app tests (one-write import with source Imported, preview balances equal to the saved trip's, re-import all duplicates, unknown category becomes custom, suggested categories applied, export reads back the same); start, preview, row editor and done shot in light, dark and AX5; review found 12 items (comma keypad vs the file's dot, preview balances not adding up after payments, two buttons in one row, switch labels, trip counts, fix rows not mentioned, copy), all fixed and re-shot.
- [x] Import flow (Files picker, "Open in Delime", preview by trip with balances, needs-a-fix rows and the row editor, duplicates skipped, suggest categories with revert, one-write import, done, errors)
- [x] Export CSV (all trips from Settings, one trip from its menu) via the share sheet
- [x] Golden check on the real Android files (passes since M1; re-run after import changes)
- [x] Screens screenshotted and reviewed (see Evidence above)

## M7 — Backup
Acceptance: manual export with embedded photos and restore (validates, asks, replaces); automatic backup on activation (≥ 20 h) and on background when changed; receipts folder written once and pruned by reference; retention; 3-day warning; delete all turns it off.
Evidence: 34 app tests (export → restore brings trips, rates, categories, payments and photos back; a receipt without its photo is left out; automatic backup through a real bookmark writes the JSON without photos and the Receipts folder, replaces today's own file, keeps another setup's file of today, prunes photos by reference; nothing written without trips; delete all turns it off); off, on, failed, local, scrolled AX5 and restore shot; review found 10 items (fixture ran a real backup, restore message order, date formats, folder wording, footer spacing, AX5 toggle), 9 fixed, 1 rejected (a simulator back-link in one frame).
- [x] Export backup (one JSON with photos embedded) / Restore from backup (a file, or a folder with its newest automatic backup and Receipts; validates, asks, replaces)
- [~] Automatic backup section, policy, Receipts folder written once and pruned by reference, activation and background-time runs, 3-day notification (folder access after relaunch and the background run are checked on the phone)
- [x] Screens screenshotted and reviewed

## M8 — Receipt scanning
Acceptance: scan from document camera or library; model or fallback fills a draft; editor opens prefilled with the scan attached; nothing saved without Save.
Evidence: 38 app tests (fallback reads the sample's Vision text: €49.00 and the date; the model's reading goes through AmountParser; a total the receipt doesn't print is ignored; applying a scan fills the form), 103 DelimeCore tests; the real on-device model in the simulator read the merchant and, before the cross-check, an invented total (€76.50), which the cross-check now rejects; scan sheet, reading state and the prefilled editor shot; review found 9 items (AX5 clipping, glass blobs, cancel during reading, all-caps names, no way to check the total, no-total case, copy), all fixed.
- [~] Scan flow (VisionKit document camera or a photo, Vision OCR, model `ReceiptDraft` checked against the printed amounts, fallback parser), from the trip's add menu and the add sheet; DEBUG sample receipt (the camera and real receipts are checked on the phone)
- [x] Screens screenshotted and reviewed

## M9 — Settings
Acceptance: home currency (asks, clears rates), show home currency, exchange rates editor, Face ID lock modes with privacy cover and cold-launch lock, delete all data (asks, turns auto backup off), About.
- [x] Settings, Exchange rates, Face ID lock, Delete all data, About — `SettingsTests` (lock policy for all three modes, home currency change clears rates and the MKD→EUR default, a saved purchase keeps its rate); delete all shipped in M7 (`BackupTests`)
- [x] Screens screenshotted and reviewed — m9-settings, m9-settings-bottom (AX5), m9-rates, m9-lock (over the Settings sheet), m9-cover; ui-reviewer fixes: lock window tinted petrol and below the status bar, rate and "ден" stay on one line at AX5 (also in the purchase editor), an unreadable rate says so in red, no mixed row icons, Face ID as an inline picker (the menu truncated at AX5), shorter rates footer
  - Not taken: Home currency as a pushed screen; the value-and-chevron row opening the searchable picker sheet is the same pattern as the purchase editor's currency and the backup folder rows. Keeping an unreadable rate after leaving the screen; it's flagged in red when the field loses focus.

## M10 — Polish and handoff
- [x] Empty, loading and error states everywhere; accessibility pass (labels, AX5, Increase Contrast, Reduce Motion); haptics — every icon-only control and avatar has a label (grep of bare `Image(systemName:)`); the one moving transition (undo toast) follows Reduce Motion; badges, avatars and the colour picker add an outline with Increase Contrast; `.sensoryFeedback` on save, delete, mark as paid, import and restore; export and restore now show progress; m10-* screenshots
- [x] App icon from `scripts/make-icon.swift` (light, dark, tinted); launch screen (`UILaunchScreen` with `LaunchBackground`)
- [x] `unslop` and `/ponytail-review` passes, fixes landed — unslop: 20 copy fixes (agreement bugs "1 row need", "1 receipt photo aren’t", an empty "Deleted · " toast, straight apostrophes, one name per action, error messages that say what failed). Ponytail over the whole codebase in four parts; fixed: restore dropped receipts whose photos were still on the phone and swept their files; restore from a folder skipped iCloud placeholders (new phone) and "Choose the folder" restored the newest backup instead of the picked one; a rate above 1,000 was shown grouped and read back 1,000× smaller; a 0 in Percent blocked Save; a kept draft could keep a deleted payer; a scan wiped the add-sheet draft; re-importing a foreign-currency settlement doubled it; rows without a trip made a nameless trip; "den", "all" and "try" on receipts read as currencies; a stray quote swallowed the rest of a CSV; "rent a car" never matched; Mark as paid lost input on a swipe; payment-only trips had no way to Settle up; plus speed (CSV dates without a formatter per row, the import plan once per change, the CSV share file written only when shared, prune reads only receipt ids, export/restore off the main thread, every backup run in a background task) and lean code (one delete loop, one name-suggestion helper, one least-used colour, `Purchase.displayName`, dead code removed). New tests: 3 DelimeCore, 4 app.
  - Not taken: normalizing history names once per call in `CategoryMatcher.fromHistory` (14 ms at 3,000 purchases; the quick suggestion runs once per name now); the duplicate number check in CSV portions (harmless).
- [x] Release compile proof; no-networking grep clean — `scripts/check.sh --release`; the Release binary has no demo-data or developer-menu strings
- [x] `README.md`, `TESTFLIGHT.md` (with on-device checklist)

## UX pass (after the first TestFlight build)
Acceptance: the owner's trip tasks are quicker and harder to get wrong; every changed screen shot in light, dark and AX5 and reviewed; tests for the new logic.
- [x] Purchase editor: "Paid by" and "Split" menu rows under the amount, in view above the keypad (DECISIONS #76–77); screens shot (ux-purchase, ux-editPurchase) and reviewed
- [x] Person breakdown from People and Settle up, with the sum spelled out and Share as text (#78, #81) — `ShareTextTests` (parts add up to paid and share for every person, the sum with paid back and received, a person's text)
- [x] Settle up: Share the plan and balances as text, compact plan rows, "Record a different payment", History rows (#79–80) — `ShareTextTests` (plan text, settled trip); screens shot (ux-person, ux-people, ux-settle, ux-recordPayment, ux-history) and reviewed
- [x] Trip: plan lines under "to settle"; rows say who shares a purchase when it isn't everyone (#82–83) — `ShareTextTests.splitHintNamesWhoSharesItWhenItIsNotEveryone`
- [x] New trip: People after the name with "Same people as…"; trips list with "to settle" in one place (#84–85); screens shot (ux-trip, ux-trips, ux-newTrip) and reviewed

## Blockers
- None.
