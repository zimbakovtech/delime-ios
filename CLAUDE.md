# Delime

A private iPhone app (Macedonian "делиме", "we split") for splitting shared costs on trips with friends: one ledger per trip, who paid and how it's split, and the fewest payments to settle up. It replaces the owner's Flutter app on Android and takes over its data. SwiftUI, SwiftData, iOS 27, no networking, no third-party runtime code.

- What to build: `docs/SPEC.md` (source of truth for behavior)
- Progress: `docs/PLAN.md` (keep it current; check items off as they ship)
- Why things are the way they are: `docs/DECISIONS.md` (log every judgment call)
- The original brief: `KICKOFF.md` (it overrides skill and plugin workflows)
- After a context compaction, re-read this file, `docs/SPEC.md` and `docs/PLAN.md` before continuing.

## Commands

```sh
xcodegen generate                                   # project.yml → Delime.xcodeproj (commit both)
scripts/check.sh                                    # regenerate + swift test + app build (warnings) + app tests + no-network grep
scripts/check.sh --no-app-tests                     # faster loop
scripts/check.sh --release                          # also the Release compile proof (milestone ends)
swift test --package-path Packages/DelimeCore       # pure logic only, seconds
scripts/shoot.sh settle settle                      # screenshots/settle-{light,dark,ax5}.png with demo data
scripts/sync-strings.sh                             # merge extracted strings into Localizable.xcstrings (after a build)
swift scripts/convert-android-backup.swift          # imports/android-backup.json → android-trips.csv + android-expected.json

# Build + run by hand (simulator "iPhone 17", iOS 27.0; override with DELIME_SIM)
xcodebuild -project Delime.xcodeproj -scheme Delime -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build/DerivedData build
xcrun simctl install "iPhone 17" build/DerivedData/Build/Products/Debug-iphonesimulator/Delime.app
xcrun simctl launch "iPhone 17" dev.zimbakov.delime -DelimeDemoData YES -DelimeSkipLock YES -DelimeRoute trips

# Release compile proof (no signing)
xcodebuild -project Delime.xcodeproj -scheme Delime -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

Launch arguments (DEBUG only): `-DelimeDemoData YES` wipes and seeds three demo trips; `-DelimeSkipLock YES`; `-DelimeRoute <route>` opens a screen (routes in `Delime/App/AppRoute.swift`). Appearance and text size come from `xcrun simctl ui`, which `scripts/shoot.sh` uses. XcodeBuildMCP works too: call `session_show_defaults` first. The full loop is the `verify` skill.

## Architecture

| Folder | What goes there |
|---|---|
| `Packages/DelimeCore` | Pure Swift, no SwiftUI/SwiftData: money, currency info and formatting, amount parsing, conversion, split math, balances and both settlement plans, CSV read/write and import planning, backup DTOs, automatic-backup policy, category matching, receipt-text fallback parser. Tested with `swift test`; fixtures in `Tests/DelimeCoreTests/Fixtures`. |
| `Delime/App` | `@main`, root view, `AppRoute` and router, opened files, lock gate wiring, scene-phase effects (backup). |
| `Delime/Models` | SwiftData `@Model`s (`Trip`, `Person`, `Purchase`, `Payment`, `Receipt`, `Category`). Only the coordinator edits them. |
| `Delime/Store` | `ModelContainer` factory, the `Ledger` write layer, `Settings` (UserDefaults), receipt file store. |
| `Delime/Features/<Feature>` | One folder per feature (Trips, Trip, Purchase, SettleUp, People, Categories, Import, Backup, Scan, Settings, Lock): views plus small `@Observable` helpers. |
| `Delime/Intelligence` | FoundationModels behind protocols: category suggestion, receipt reading. Stubbed in tests. |
| `Delime/DesignSystem` | Tokens, palette, `MoneyText`, `CategoryBadge`, `PersonAvatar`, `BalanceText`, keypad, undo toast, floating add button. |
| `Delime/Debug` | DEBUG-only developer menu and demo seeder. Wrap every file in `#if DEBUG`. |
| `DelimeTests/` | Swift Testing tests for the app layer (Ledger, import, backup), in-memory containers. |

Rules: views read with `@Query`; **every write goes through `Ledger` on the main context**, so writes never race (Tally #63). A failed save shows "Couldn't save · Nothing was changed. Try again.", never plays the success haptic and never closes the editor. Only the coordinator edits `project.yml` and `Delime/Models`.

## Conventions

- **Money:** `Int64` minor units + ISO code (`DelimeCore.Money`). `Decimal` only at parse/format/convert boundaries. Never `Double`/`Float`. MKD has 0 minor digits in Delime (whole denars). Never add different currencies; trip totals, balances, plans and payments use trip-currency amounts. Every split and conversion reconciles to the exact total (largest remainder). Rules: `.claude/skills/money-and-splits`.
- **Dates:** store `Date`; day grouping and CSV local times with `Calendar.current` in the device time zone.
- **SwiftUI:** views plus small `@Observable` services through `@Environment`. No MVVM boilerplate, coordinators or TCA. No `AnyView`. Stable `id`s in lists. A `#Preview` for every screen with an in-memory container and sample data.
- **Concurrency:** Swift 6 strict with approachable concurrency; UI and the main `ModelContext` on `@MainActor`; models stay nonisolated.
- **Files:** receipt photos and anything on disk are referenced by names relative to a known directory, never absolute paths.
- **Code:** feature folders, small files, Swift API Design Guidelines names, no force unwraps outside tests, `os.Logger` with names, amounts and notes `.private`, no `print`.
- **Text:** every user-facing string through the String Catalog (`Text("…")` literals, `String(localized:)`); run `scripts/sync-strings.sh` after adding strings. Dates and numbers via locale formatters.
- **Accessibility:** labels and values on every icon-only control and avatar; Dynamic Type to AX5; 44 pt targets; Reduce Motion and Increase Contrast respected; colour never the only signal (balances say "owes" or "gets back").
- **No networking, no analytics, no crash SDKs.** `grep -rnE "URLSession|import Network" Delime Packages/DelimeCore/Sources` must find nothing (`check.sh` runs it).
- **Private data:** `imports/` (gitignored) holds friends' names and money. Never commit it and never print its contents in logs or test output.

## Design (full rules: `.claude/skills/delime-design`)

Native first: `NavigationStack` with Trips at the root and Settings from its toolbar; sheets with detents, `List`/`Form`, `.searchable`, `ContentUnavailableView`, `Menu`. System glass only, except the floating add button on the trip screen. Accent petrol blue (`#0B6F8A` / `#43B8D4`), ≥ 4.5:1 for text; balances palette green/red (≥ 4.5:1) with words; Tally's 12-colour palette for categories, people and trips. System fonts, `.monospacedDigit()` amounts; on a trip the "to settle" amount is read first. `.sensoryFeedback` on save, delete and mark as paid. Undo instead of confirmation, except deleting a trip, restoring a backup and deleting all data. Never lose typed input (drafts). Copy: short, plain, sentence case, numbers first, no exclamation marks, emoji or celebration. No gradients behind content, no cards in cards, no decorative charts, no sparkle badges on AI suggestions.

## How to work (adapted from Karpathy's guidelines, via Tally)

1. **Think before coding.** State assumptions; if SPEC is ambiguous, pick the reading that best serves the goals, log it in `DECISIONS.md`, and keep going (the owner delegated these calls). Surface trade-offs in the commit body or DECISIONS, not by stopping.
2. **Simplicity first.** Minimum code that fully meets SPEC. No speculative options, single-use abstractions, or handling for impossible states. If 200 lines could be 50, rewrite. Minimalism applies to code, never to dropping SPEC features.
3. **Surgical changes.** Touch only what the task needs; match existing style; don't refactor what isn't broken. Remove only orphans your change created; mention other dead code instead of deleting it.
4. **Goal-driven execution.** Turn work into checks: DelimeCore test first, then code, then `scripts/check.sh`, then screenshots and the `ui-reviewer` agent. Loop until verified. A milestone is done when its PLAN.md criteria are checked off with evidence.

## Git (KICKOFF §11)

- **Every feature or fix lands on `main` as exactly one commit with a clear message.** Don't flood `main` with small commits.
- **Work on a short-lived branch** (`git switch -c settle-up`), commit there as often as you like, then land it as one commit and delete the branch: `git switch main && git merge --squash settle-up && git commit && git branch -D settle-up`. No merge commits, no "WIP", "fixup" or "Review fixes (n of m)" commits on `main`.
- **One feature** = one coherent capability from `docs/PLAN.md` (Trips list, Purchase editor, Settle up, CSV import, Automatic backup, Receipt scanning…). Expect v1 as roughly 15–25 commits on `main`. Fixes from reviews and screenshots while a feature is on its branch are part of that commit; a bug found after landing is one fix commit; polish from one review pass is one commit.
- **Docs travel with the work:** `docs/PLAN.md`, `DECISIONS.md` and `SPEC.md` changes go into the commit of the work they describe, never separate doc-only commits.
- **Messages:** imperative subject ≤ 60 characters naming the feature or fix (`Add settle-up with recorded payments`, `Fix rounding in percent splits`); a feature commit gets a short body (3–6 bullets and anything non-obvious). No prefixes, emoji, `Co-Authored-By`, "Generated with" or session links (the `.githooks/commit-msg` hook strips them; `git config core.hooksPath .githooks`).
- **`main` builds and passes all tests at every commit.**
- **Parallel waves:** each agent in its own worktree and branch; the coordinator lands branches one at a time with `merge --squash`, builds and tests after each, then removes the worktree.
- **History:** never push, never add remotes, never rewrite the history of `main`. The tree is clean at every milestone end. Commit `Delime.xcodeproj` after `xcodegen generate`; never commit `build/`, `screenshots/`, `imports/` or `.claude/settings.local.json`.

## Definition of done (KICKOFF §12)

- Every feature in `docs/SPEC.md` works and `docs/PLAN.md` is fully checked off.
- The golden import check passes on the real Android files (or is listed as a blocker).
- `swift test` and the app tests pass with zero compiler warnings.
- The Release configuration compiles for a generic iOS device (`CODE_SIGNING_ALLOWED=NO`).
- `grep -rnE "URLSession|import Network" Delime Packages/DelimeCore/Sources` finds nothing.
- Every screen is screenshotted (light, dark, AX5) and reviewed; empty, loading and error states exist.
- Demo data and the developer menu exist only in DEBUG builds.
- App icon, launch screen, display name, privacy manifest and encryption flag are set.
- `README.md` and `TESTFLIGHT.md` are written, and `git log --oneline main` reads as a short list of features and fixes.
