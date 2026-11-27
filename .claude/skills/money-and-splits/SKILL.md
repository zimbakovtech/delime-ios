---
name: money-and-splits
description: How Delime represents, parses, converts, formats and rounds money (trip currency, any currency per purchase, MKD home in whole denars), how splits and payers reconcile, how balances and both settle-up plans are computed, and the dates and category-matching rules, with the edge cases the DelimeCore tests pin down. Use whenever code touches amounts, currencies, rates, splits, balances, settlements, dates or category suggestions.
---

# Money and splits in Delime

## Money

- `Money { minorUnits: Int64, currency: String }` in DelimeCore. Minor digits come from `CurrencyInfo.digits(for:)` (ISO 4217: EUR 2, USD 2, JPY 0, KWD 3; unknown codes 2), **except MKD, which is 0 in Delime** (whole denars; Tally stores deni and only hides them).
- Never `Double`/`Float`. `Decimal` only when parsing, formatting or converting.
- Never add two currencies. Trip totals, balances, the settle-up plan and recorded payments use trip-currency amounts (`Purchase.tripAmountMinor` and the trip-currency value of each payer and split).
- Each purchase keeps its original `amountMinor` + `currencyCode` forever. When the currency differs from the trip's, it also stores `rateToTrip` (decimal string, locked at save, editable only in that purchase's editor) and `tripAmountMinor`. Changing a rate in Settings never rewrites a saved purchase.
- Rates: `rates[code]` = how many home-currency units for 1 unit of `code` (home MKD by default, EUR prefilled `61.5`), stored as decimal strings in `UserDefaults`. The home currency's own rate is 1. A purchase's rate to its trip is `rates[purchase] / rates[trip]`.
- Conversion (`CurrencyConverter`): `trip = original / 10^dFrom × rate × 10^dTrip`, rounded **half away from zero** to an integer. EUR 10.00 → 615 MKD; MKD 1230 at `0.01626` → EUR 20.00 (2000 minor).
- Payer and split amounts stay in the purchase currency. Their trip-currency values are allocated from the converted total by **largest remainder** (ties: earlier person), so every purchase's trip-currency payers and splits each sum exactly to `tripAmountMinor` and trip balances always sum to zero.
- Home currency beside trip amounts (`€84.00 · 5.166 ден`): trip minor converted at today's typed rate, only when the trip currency differs from home and "Show home currency" is on.

### Formatting

`Money.formatted(locale:)` uses `Decimal.FormatStyle.Currency(code:)` with the device locale; MKD shows "ден" and never a fraction. Other currencies use their ISO digits. Always `.monospacedDigit()` in UI.

### Parsing (`AmountParser.parse(_:defaultCurrency:) -> Money?`, ported from Tally)

1. Normalize: trim; drop spaces, NBSP (U+00A0), narrow NBSP (U+202F), thin space (U+2009); drop a leading `-`/`−` or wrapping `( )`.
2. Currency: `ден`, `ден.`, `den`, `МКД`, `MKD` → MKD; `€`/`EUR` → EUR; `$`/`US$`/`USD` → USD; `£`/`GBP` → GBP; any 3-letter ISO code → that code; none → `defaultCurrency` (the trip currency). Symbol may be before or after.
3. Separators: if both `.` and `,` appear, the **last** one is decimal and the other is grouping. If one kind appears more than once, it is grouping. If one appears once: exactly 3 digits after it → grouping (`1.240` = 1240), else decimal (`12,5` = 12.50).
4. More fraction digits than the currency allows → round half away from zero. No digits → `nil`.

Examples the tests pin (MKD in whole denars): `€12,50`→EUR 1250 · `1.234,56 €`→EUR 123456 · `$3.00`→USD 300 · `12.50 USD`→USD 1250 · `1.240 ден`→MKD 1240 · `1.240,00 ден.`→MKD 1240 · `MKD 1,240.00`→MKD 1240 · `350 ден`→MKD 350 · `1 234,00 ден`→MKD 1234 · `¥1,200`→JPY 1200 · `KWD 1.250`→KWD 1250 (3 digits, decimal by currency) · `abc`→nil.

Note the 3-digit rule yields to currency digits: for a 3-digit currency (KWD) a single separator followed by 3 digits is decimal.

The parser rounds (receipt scans are confirmed by hand), but **CSV import does not**: an MKD amount with deni, or any amount with more digits than its currency allows, is a "needs a fix" row (KICKOFF §3.3).

## Splits (`SplitMath`, ported exactly from Flutter `lib/utils/split.dart`)

- **Equal:** `base = total / n`, the first `total % n` people get one more minor unit ("from the top"): €10.00 ÷ 3 → 3.34, 3.33, 3.33.
- **Shares** (whole-number weights) and **Percent** (basis points, must total 10 000) both use `allocateByWeights`: `base = total × w / Σw` (integer), leftover units go to the **largest remainders, ties to the lower index**. Σw ≤ 0 → all zero; no people → empty. Equal weights reproduce the equal split.
- **Exact:** the amounts as typed; they must sum to the total.
- Payers: one or more `Portion`s that must sum to the total. A payer doesn't have to be in the split (then they're a pure creditor).
- Save is disabled until payers and split both equal the amount, with one line saying what's off ("€12.00 left to assign", "€3.00 over").
- An imported purchase is Equal when its split amounts are exactly the equal split among those people (any order), otherwise Exact. Editing it keeps stored amounts unless the total or the people change.

## Balances and settle-up (`SettlementService`, ported exactly from Flutter)

- Per person, in trip currency: `paid` (sum of payer portions), `share` (sum of split portions), `net = paid − share + paid out in recorded payments − received in recorded payments`. Positive = others owe them ("gets back"); negative = "owes". Everyone in the trip is listed, even with no activity (net 0).
- **Simplify on** (default, remembered per trip): greedy minimum transactions. Repeatedly match the biggest debtor with the biggest creditor, pay `min` of the two, drop whoever reaches zero. Equal amounts tie-break by name (case-insensitive), then id, the order the Flutter app loaded people in. Never more than `creditors + debtors − 1` payments; applying the plan zeroes every balance; the amounts sum to the total positive net.
- **Simplify off:** for each purchase, run the greedy plan on that purchase's own nets to get debtor → creditor edges; sum edges per ordered pair; a recorded payment A → B adds an edge B → A; then net each unordered pair only (never routed through a third person) and sort by amount, largest first.
- The README example: John and Marc each pay €5 of a €10 dinner split between John, Eve, Marc and Amy → exactly 2 payments: "Amy pays John €2.50" and "Eve pays Marc €2.50".
- Mark as paid records a `Payment` (from, to, amount in trip currency, editable for a partial payment, date, note). Deleting one restores the balances (with undo).

## Dates

Store `Date`. Day grouping on the trip screen, trip date ranges ("9–13 Sep 2026") and CSV local times use `Calendar.current` in the device time zone. CSV `date` accepts `YYYY-MM-DD HH:mm` (local), `YYYY-MM-DD` (taken as 12:00) or ISO 8601 with an offset; export writes `YYYY-MM-DD HH:mm`. Never fixed 86 400-second days (DST).

## Duplicates (CSV import)

A row is "Already in Delime" when the same trip, kind, minute, amount, currency, name and people already exist. Skipped by default, so importing the same file twice is harmless.

## Category suggestions (`CategoryMatcher`)

Normalize the purchase name: lowercase, strip diacritics, and map Cyrillic to Latin so `кафе` = `kafe`. Then, first hit wins:
1. History: purchases with the same normalized name in the last 365 days → the most used category (ties: most recent). Active categories only.
2. The built-in word list (about 150 English and Macedonian words, Latin and Cyrillic: `gorivo`/`бензин` → Transport, `kafe`/`кафе` → Drinks, `vecera`/`вечера` → Food, `market`/`маркет` → Groceries, `hotel`/`apartman` → Accommodation).
3. The on-device model, guided generation limited to the active category names; skipped quietly when unavailable.

The suggestion is preselected only while the person hasn't picked a category; their pick always wins.
