# Delime

A private iPhone app for splitting shared costs on trips with friends (Macedonian "делиме", "we split"). One ledger per trip: what was bought, who paid, how it's split, and the fewest payments to settle up. It replaces the Flutter app of the same name and imports its data.

Local only: SwiftUI, SwiftData, iOS 27, Swift 6. No networking, accounts, analytics or third-party runtime code.

## What it does

- **Trips** with people, a trip currency, dates and a colour; archive and delete.
- **Purchases** in any currency, converted at a rate you type and locked when saved. Several payers; split equally, by shares, by percent or by exact amounts; categories, notes, an editable date and receipt photos.
- **Settle up**: each person's balance in words ("owes", "gets back"), the fewest payments (or one payment per purchase), marking payments as paid or recording any other payment, and the history. Each person has a breakdown of what they paid and their share of every purchase, and both the plan and a person's breakdown can be shared as text to the group chat.
- **Receipt scanning**: the document camera or a photo, then Vision and the on-device model read the total, currency, date and merchant into the purchase editor. Nothing is saved until you tap Save.
- **Category suggestions** from your own history, a word list and the on-device model.
- **CSV import and export** (the Delime CSV v1 format, which also carries the Android data) with a preview to check before anything is written.
- **Backups**: one-file export and restore, plus automatic daily backups to a folder you choose (iCloud Drive), keeping 14 days and a monthly backup for a year.
- **Face ID lock** with an app-switcher cover, a home currency shown beside trip totals, and typed exchange rates.

## Build and test

Needs Xcode 27 with the iOS 27 SDK and [XcodeGen](https://github.com/yonaskolb/XcodeGen). `project.yml` is the source of truth; `Delime.xcodeproj` is generated from it and committed.

```sh
xcodegen generate                               # after changing project.yml
scripts/check.sh                                # everything: core tests, app build (0 warnings), app tests, no-network grep
scripts/check.sh --release                      # also compiles Release for a generic device
swift test --package-path Packages/DelimeCore   # money, splits, settlement, CSV, backup logic, in seconds
scripts/shoot.sh settle settle                  # screenshots/settle-{light,dark,ax5}.png with demo data
```

The simulator defaults to "iPhone 17" (override with `DELIME_SIM`). Debug builds accept `-DelimeDemoData YES` (wipe and seed three demo trips), `-DelimeSkipLock YES` and `-DelimeRoute <route>`; Settings › Developer has the same tools. None of it is in Release builds.

## Layout

| Folder | Contents |
|---|---|
| `Packages/DelimeCore` | Pure Swift logic with its tests: money, parsing, conversion, splits, balances, settlement plans, CSV, backup format, category matching, receipt text parsing |
| `Delime/Models` | SwiftData models |
| `Delime/Store` | Container, the `Ledger` (the only place that writes), settings, receipt files |
| `Delime/Features` | One folder per screen or feature |
| `Delime/DesignSystem` | Tokens and shared components |
| `Delime/Intelligence` | On-device model behind protocols |
| `DelimeTests` | App-layer tests with in-memory containers |

## Docs

- `docs/SPEC.md`: what the app does, the source of truth for behaviour.
- `docs/DECISIONS.md`: every judgement call and why.
- `docs/PLAN.md`: milestones and their evidence.
- `TESTFLIGHT.md`: installing on the iPhone, moving the Android data, and the on-device checklist.
- `CLAUDE.md`: conventions for working on the code.

## Private data

`imports/` (gitignored) holds the Android backup and the CSV made from it, with friends' names and money. It never goes into git, and tests read it without printing it. `scripts/convert-android-backup.swift` turns `imports/android-backup.json` into `imports/android-trips.csv` and the expected totals the golden test checks against.
