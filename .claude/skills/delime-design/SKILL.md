---
name: delime-design
description: Delime's design system — tokens (spacing, radii, palette, type), the reusable SwiftUI components in Delime/DesignSystem and when to use each, copy rules, and the anti-slop checklist. Use before building or reviewing any Delime screen or notification text.
---

# Delime design

Native first. Use system components (`NavigationStack` with Trips at the root, `List`/`Form` inset grouped, sheets with detents, `.searchable`, `ContentUnavailableView`, `Menu`, `Picker`). They adopt Liquid Glass on their own; never hand-roll blur or glass. The one custom glass element is the floating add button on the trip screen.

## Tokens (`Delime/DesignSystem/Tokens.swift`)

| Token | Value |
|---|---|
| Spacing | `xs 4`, `s 8`, `m 12`, `l 16`, `xl 24`, `xxl 32` |
| Radii | `control 12`, `tile 16` (grid cells, keypad keys), `card 22` (sections outside List). Use `.rect(cornerRadius:style: .continuous)`. |
| Tap target | ≥ 44 × 44 pt everywhere |
| Accent | petrol blue `#0B6F8A` light / `#43B8D4` dark (`Color.accentColor`, asset `AccentColor`); ≥ 4.5:1 wherever it colours text |
| Balances | gets back = palette green (`CategoryPalette.fill(4)`: `#15803D` / `#3FB868`), owes = palette red (`fill(0)`: `#C62828` / `#E5534B`); ≥ 4.5:1 in both modes (system green is 2.2:1 on white); always paired with words ("gets back €12.00", "owes €8.50") |

Palette (12; `CategoryPalette`, indexed by `colorIndex`) for categories, people and trips. Light: fill + white glyph. Dark: lighter fill + black glyph. All pairs ≥ 4.5:1. New people get the least-used colour in their trip.

| # | Name | Light | Dark |
|---|------|-------|------|
| 0 | red | `#C62828` | `#E5534B` |
| 1 | orange | `#C2410C` | `#E8743B` |
| 2 | amber | `#A16207` | `#D4A017` |
| 3 | lime | `#4D7C0F` | `#7FB53A` |
| 4 | green | `#15803D` | `#3FB868` |
| 5 | teal | `#0F766E` | `#2DB3A3` |
| 6 | cyan | `#0E7490` | `#30A9C9` |
| 7 | blue | `#1D4ED8` | `#5B8DEF` |
| 8 | indigo | `#4338CA` | `#8A84F0` |
| 9 | purple | `#7E22CE` | `#B67AE8` |
| 10 | pink | `#BE185D` | `#E8609A` |
| 11 | brown | `#8B5E34` | `#C08A5A` |

With Increase Contrast on, use the light column in light mode and add a 1 pt `.primary.opacity(0.3)` stroke to badges and avatars.

## Type

System fonts only (SF Pro), always via text styles so Dynamic Type works to AX5.
- Hero amount (the trip's "to settle" amount, the first thing read on a trip): `.system(size: 52, weight: .bold)` scaled with `@ScaledMetric(relativeTo: .largeTitle)`, `.monospacedDigit()`, `minimumScaleFactor(0.5)`, one line.
- Section titles: `.headline`. Row title `.body`; secondary `.subheadline` + `.secondary`.
- Every amount: `.monospacedDigit()`. Purchases have no sign and use `.primary`. Balances use the words above, never a bare sign.

## Components (`Delime/DesignSystem`)

| Component | Use it for |
|---|---|
| `MoneyText(money)` / `Money.formatted()` | Any amount. Handles MKD in whole denars, monospaced digits, and the home-currency value beside it when asked. Never format money by hand. |
| `CategoryBadge(category, size:)` | The only way to show a category icon (symbol in a palette circle). `.small 28`, `.regular 36`, `.large 52`. |
| `CategoryLabel(category)` | Badge + name in rows and pickers. Archived adds "Archived" in secondary text. |
| `PersonAvatar(person, size:)` | The only way to show a person: initials (first letters of the first and last word, at most two) on their palette colour, with the name as the accessibility label. Same sizes as `CategoryBadge`. |
| `BalanceText(net)` | Any balance, on its own line: "Gets back €12.00" in green, "Owes €8.50" in red, "Settled" in secondary. |
| `CategoryGrid(categories, recents, onPick)` | The "More" category picker. 4 columns (2 at AX sizes), recents first, each cell ≥ 64 pt. |
| `AmountKeypad` | The amount-first purchase editor and Mark as paid. Large keys (`tile` radius), haptic tick, backspace long-press clears. |
| `UndoToast` / `.undoToast($item)` | After every delete. 4 s, "Deleted · Undo". |
| `FloatingAddButton` | The one custom-glass element, on the trip screen. 56 pt circle, `.glassEffect(.regular.tint(.accentColor).interactive())`, label "Add purchase". |
| `ContentUnavailableView` (system) | Every empty, no-results and error state. Title says what will appear; description says how. |

No charts in v1 (trip insights are a non-goal).

## Motion and feedback

Short (`.snappy`, ≤ 0.3 s), purposeful. Respect `accessibilityReduceMotion` (cross-fade instead of movement). `.sensoryFeedback(.success, trigger:)` on save and on mark as paid, `.impact(weight: .light)` on delete. A failed save never plays the success haptic. Every tap shows visible state within ~100 ms.

## Copy rules

- Short, plain, sentence case, numbers first ("€84.00 to settle", "3 people", "€12.00 left to assign").
- No exclamation marks, no "Oops", no emoji, no motivational filler, no celebration ("Everyone is settled", not "All square!"), no "AI insight" sentences.
- Buttons are verbs ("Save", "Mark as paid", "Add person", "Scan receipt"). Empty states say what will appear and how to make it appear ("Start your first trip").
- Every string in the String Catalog.

## Anti-slop checklist (run on every screen)

- [ ] No gradients behind content; no decorative blobs, glows or glass outside system components and the add button.
- [ ] No cards inside cards; List sections are the container.
- [ ] No decorative charts; no tile repeating a number shown elsewhere on the screen.
- [ ] No emoji as icons; SF Symbols only, category badge for categories, avatar for people.
- [ ] No sparkle badges on AI features: a suggested category looks like any other suggestion.
- [ ] The "to settle" amount is the first thing read on a trip and readable at AX5 (wraps or scales, never truncates the amount).
- [ ] Colour is never the only signal (balances always say "owes" or "gets back").
- [ ] Every icon-only control and avatar has an accessibility label; tap targets ≥ 44 pt.
- [ ] Empty, loading and error states exist.
- [ ] Copy follows the rules above.
