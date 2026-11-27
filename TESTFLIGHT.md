# Delime on your iPhone

The steps you do yourself, in order: signing, the App Store Connect record, the upload, moving the Android data, backups, and the checks the simulator couldn't do. Keep the Android phone and its Delime app as they are until step 4 is finished for every trip.

## 1. Open the project and check signing

```sh
cd ~/Documents/personal/delime-ios
xcodegen generate        # only needed if project.yml changed
open Delime.xcodeproj
```

In Xcode, select the **Delime** target › **Signing & Capabilities** and confirm:

- **Automatically manage signing** is on.
- **Team** is your team (7JRG2CVVUX).
- **Bundle Identifier** is `dev.zimbakov.delime`.

The app needs no extra capabilities: no iCloud entitlement (backups go to a folder you pick in Files), no push and no App Groups. Settings live in `project.yml`, so `xcodegen generate` overwrites changes made in Xcode's build settings. Change them in `project.yml`.

## 2. Create the App Store Connect record

At [App Store Connect](https://appstoreconnect.apple.com) › Apps › **+** › New App:

| Field | Value |
|---|---|
| Platform | iOS |
| Name | Delime – Split Trip Costs (if taken: Delime Trip Splitter, then Delime Split DZ) |
| Primary language | English (U.S.) |
| Bundle ID | `dev.zimbakov.delime` |
| SKU | `delime-ios` |
| User access | Full access |

If the bundle ID isn't in the list, register it under Certificates, Identifiers & Profiles › Identifiers, or archive once (step 3) and come back. Automatic signing registers it.

## 3. Archive and upload to TestFlight

1. In Xcode's toolbar, choose the destination **Any iOS Device (arm64)**.
2. **Product › Archive**. The Organizer opens when it's done.
3. **Distribute App › TestFlight Internal Only › Distribute**. The encryption question is already answered in the app (`ITSAppUsesNonExemptEncryption` is false).
4. Wait for the "has completed processing" email, usually 5 to 30 minutes.
5. In App Store Connect › your app › **TestFlight**, create an internal group, add yourself, and add the build.
6. On the iPhone, install **TestFlight** from the App Store, open the invite and install Delime.

## 4. Move your data from the Android app

The CSV made from your Android backup is `imports/android-trips.csv` in the project folder. It isn't in git and should stay off any shared drive.

1. Send it to the iPhone: AirDrop it from the Mac and choose **Delime** when the iPhone asks what to open it with, or save it to iCloud Drive and open it from Files › Share › **Delime**. In the app you can also use **Import CSV** on the Trips screen (shown while there are no trips), or Settings › Backup and data › **Import CSV**.
2. If Face ID asks, unlock. The import preview opens.
3. For **each trip** in the preview, compare its balances with the Android app's **Settle** screen: who owes, who gets back and how much. On the Mac, Delime's golden test already compared every trip's purchase count, totals, and what each person paid, owes and gets back, to the cent. This step checks it on the phone.
4. Tap **Import**.
5. Open each trip's **Settle up** and check it against Android once more.

**Keep the Android app installed, and don't update it, until every trip matches.** If one doesn't, keep the Android phone as it is and note which trip and person differ.

## 5. Turn on automatic backup

1. Settings › Backup and data › **Automatic backup** on.
2. In the folder picker, go to **iCloud Drive**, create a folder named **Delime** (the folder-with-plus button), open it, and tap **Open**.
3. The section should say "Delime in iCloud Drive" and "Last backup: Today at …".
4. Check in the Files app: iCloud Drive › Delime holds `Delime Backup <date>.json` and a `Receipts` folder.

Then test a restore once, while the data is fresh:

1. Settings › Backup and data › **Restore from backup** › choose the iCloud Drive › Delime **folder** (choosing the folder brings the receipt photos too).
2. Read the "Replace all data?" message (the date and number of trips should match) and tap **Replace**.
3. Open a trip or two and check the totals and a receipt photo.

## 6. On-device checklist

Things the simulator can't prove. Tick them off on the phone.

**Face ID**
- [ ] The first launch asks for Face ID permission ("Delime uses Face ID to keep your trips private"). Allow it.
- [ ] A cold launch (swipe Delime away in the app switcher, then open it) asks for Face ID.
- [ ] Cancel Face ID: "Delime is locked" with **Unlock**; Unlock asks again; the passcode works as a fallback.
- [ ] In the app switcher, Delime's card shows the lock cover, not your trips.
- [ ] "After 5 minutes away" (the default): back within a minute, no Face ID; after more than 5 minutes, Face ID.
- [ ] "On launch": every return from the home screen asks. Pulling down Control Center doesn't.
- [ ] With a sheet open (a purchase being edited), lock and come back: the lock covers it, and the typed text is still there after unlocking.

**Receipt scanning**
- [ ] In a trip, long-press the **+** button › **Scan receipt** › **Scan with the camera**: the document camera finds the receipt edges and returns one page.
- [ ] "Reading the receipt…" leads to the purchase editor with the total, currency and date filled in and the photo under the amount. Nothing is saved until you tap Save.
- [ ] **Choose a photo** works with a receipt photo from the library.
- [ ] With Apple Intelligence on (Settings › Apple Intelligence & Siri), the merchant name is filled in as well. With it off, only the total and date are.
- [ ] A receipt in another currency (EUR on an MKD trip, for example) shows the currency and a rate before Save.

**Category suggestions (Apple Intelligence)**
- [ ] Typing a purchase name such as "Lidl groceries" or "Ферибот" suggests a category. Tapping it applies it, and nothing is applied on its own.

**iCloud Drive folder**
- [ ] Force-quit Delime, open it again: Backup and data still shows the folder, and **Back up now** works.
- [ ] Restart the iPhone and check again.

**"Open in Delime"**
- [ ] A Delime `.csv` in Files › Share offers **Delime** and opens the import preview.
- [ ] With the lock on, the import preview appears only after unlocking.

**Background backup**
- [ ] Add or edit a purchase, then go to the home screen. Within a minute, "Last backup" in Backup and data shows the new time and Files shows today's file updated.
- [ ] If backups fail for 3 days (for example, the folder was deleted), one "Backup didn't save" notification arrives. Allow notifications when Delime asks.

**Sharing**
- [ ] Settle up › Share (top right) offers Messages and WhatsApp, and the message reads as plain text: the trip, who pays whom, then each person's balance.
- [ ] A person's screen › Share sends what they paid and their share of each purchase.

**Haptics**
- [ ] Saving a purchase, deleting one and marking a payment as paid each give a haptic.

## 7. Uploading the next build

Every upload needs a new build number. In `project.yml`:

```yaml
    CURRENT_PROJECT_VERSION: "2"      # 3, 4, … for each upload
    MARKETING_VERSION: "1.0"          # change for a new version, e.g. "1.1"
```

Then run `xcodegen generate`, commit `project.yml` and `Delime.xcodeproj` together, and repeat step 3.
