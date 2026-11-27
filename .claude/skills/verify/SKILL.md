---
name: verify
description: The exact Delime verification loop — regenerate, test DelimeCore, build the app with zero warnings, run app tests, launch on the iPhone 17 simulator with demo data, and screenshot each screen in light, dark and AX5 for the ui-reviewer agent. Use at the end of every milestone or before committing UI work.
---

# Verify Delime

Run from the repo root. Simulator: **iPhone 17** (iOS 27, the same model as the owner's phone). Override with `DELIME_SIM="<name>"`; parallel agents also set `DELIME_DD=build/DD-<agent>` so builds don't collide.

1. **Gate:** `scripts/check.sh`
   - Regenerates the project, runs `swift test` for DelimeCore, builds the app and prints every warning/error, then runs the app tests.
   - Exit code 0 only with all tests passing and **0 warnings**. Fix warnings; never silence them.
2. **Strings:** `scripts/sync-strings.sh` after adding UI text, then rebuild.
3. **Screenshots:** `scripts/shoot.sh <name> <route>` for every new or changed screen.
   - Launches with `-DelimeDemoData YES -DelimeSkipLock YES -DelimeRoute <route>`.
   - Writes `screenshots/<name>-light.png`, `-dark.png`, `-ax5.png` (AX5 = `accessibility-extra-extra-extra-large`).
   - Routes are the `AppRoute` cases (`trips`, `trip`, `purchase`, `settle`, `people`, `settings`, `categories`, `rates`, `backup`, `import`, `scan`, `lock`, `debug`, …); see `Delime/App/AppRoute.swift` and keep this list in step with it.
   - For a state no route reaches, add a DEBUG route rather than tapping by hand. XcodeBuildMCP `snapshot_ui`/taps are fine for spot checks.
4. **Look** at each PNG yourself (Read the file), then run the `ui-reviewer` agent with the list of PNG paths and the screen's purpose. Fix every real item it reports; note rejected ones with a reason in the commit body.
5. **Release proof** (milestone ends and before handoff):
   `xcodebuild -project Delime.xcodeproj -scheme Delime -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build`
6. **No networking:** `grep -rnE "URLSession|import Network" Delime Packages/DelimeCore/Sources` finds nothing.
7. Update `docs/PLAN.md` (check items, evidence) and land the work on `main` as one squashed commit (KICKOFF §11); `git status` must be clean afterwards.

Things the simulator cannot prove (Face ID on device, the camera and document scanner, Apple Intelligence suggestions and receipt reading, the iCloud Drive folder, "Open in Delime", the backup when the app goes to the background) go to the on-device checklist in `TESTFLIGHT.md`.
