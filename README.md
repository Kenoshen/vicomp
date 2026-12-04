# ViComp

Stands for Victim's Compensation. A Mac app for tracking counseling sessions and
billing them to counties as invoices.

ViComp is a native macOS app (SwiftUI, macOS 13+). People install it from a DMG.

## Privacy

- **All data stays on the Mac it was entered on.** It is stored in one SQLite file,
  `~/Library/Application Support/ViComp/ViComp.sqlite`. Its folder is readable
  only by the user's account (mode 700, file 600). It is not in iCloud or any
  synced folder.
- **The app makes no network requests except the update check.** It has no
  server, no analytics, no crash reporting and no web views. Invoice PDFs are
  drawn on the Mac. The only code that goes online is
  [Sparkle](https://sparkle-project.org), which fetches the update feed
  (`SUFeedURL` in `Resources/Info.plist`). System profiling is off
  (`SUEnableSystemProfiling`), and updates are never installed without asking
  (`SUAllowsAutomaticUpdates`).
- **Backups are manual.** Use **File → Back Up Data…**: it writes a full copy of
  the database to a file the user chooses. If the Mac is lost, any data that
  wasn't backed up is lost with it.

To check that it holds no network connections while running:
`lsof -nP -i -a -p $(pgrep -x ViComp)` prints nothing.

## Features

| Section    | What it holds |
|------------|---------------|
| Counties   | Payer agencies: name, contact, address, phone, email, and optional session defaults (rate, minutes, CPT code). |
| Clinicians | Providers: name, credentials, NPI, tax ID, address, phone, email. Selecting one lists their clients. |
| Clients    | Linked to one county and one clinician. Date of birth, claim number, notes. Can be archived or deleted. |
| Sessions   | Date, minutes, amount, CPT code (default 90834) and notes. New sessions start from the county's defaults, then Settings. |
| Invoices   | Created per client by rolling up every session not yet invoiced. Numbered from 1000 up. Status: draft, sent, paid. |
| Settings   | Practice and billing details (the invoice "From" block), "make checks payable to", session defaults, backups. |

- A clinician's own address, contact or ID fields override the practice details
  on their invoices. Fields they leave blank fall back to Settings.
- Once a session is on an invoice it is locked: it can't be edited, deleted or
  invoiced again. Deleting the invoice releases its sessions.
- A session marked **Won't Bill** stays off invoices and out of the unbilled total.
- Invoices open in their own window with **Save PDF…** (⌘S) and **Print…** (⌘P).
  PDFs are US Letter, split onto more pages when needed, and named like
  `AL 03.01.2026 to 03.29.2026.pdf` (client initials, first and last session date).
- Deleting a client or an invoice is a soft delete: the row gets a `deleted_at`
  timestamp and stays in the database. A deleted client's sessions and invoices
  disappear with them. An archived client stays in the client list but leaves
  every picker. Deleting a county or clinician only unlinks them from clients.
- Overview shows unbilled, outstanding and paid totals, quick actions, and any
  setup steps not done yet.

Keyboard: ⌘1–⌘7 switch sections, ⌘N adds a session, ⇧⌘N adds a client, ⇧⌘I
starts an invoice, ⌘, opens Settings, ⇧⌘B backs up.

## Develop

Needs Xcode or the Command Line Tools, plus `brew install create-dmg` to make
the DMG.

```sh
make run     # build and launch from the terminal (updates disabled)
make test    # core tests: storage, invoicing, money, pagination
make app     # build/ViComp.app and build/ViComp.dmg, ad-hoc signed
make open    # build the bundle and open it
```

`make run` and `make open` use the same database as the installed app.

### Layout

| Path | What it is |
|---|---|
| `Sources/ViCompCore/` | Models, SQLite access (system `libsqlite3`, no dependencies), schema migrations, invoice logic. No UI, so `swift test` covers it. |
| `Sources/ViCompCore/Schema.swift` | Migrations, tracked with `PRAGMA user_version`. Add new ones at the end and never edit a shipped one. |
| `Sources/ViComp/` | The SwiftUI app: one file per section, `InvoicePDF.swift` for PDFs, `Updater.swift` for Sparkle. |
| `Resources/` | `Info.plist`, icon, DMG background. |
| `scripts/` | Build, signing, update feed and artwork scripts, from the macOS app template. |
| `app.env` | App name, bundle ID and GitHub repository, read by the scripts and CI. |

Money is stored as integer cents, dates as `YYYY-MM-DD` text and timestamps as
Unix seconds.

## Releases and auto-updates

This works the same way as the template it came from
(`~/Documents/macos-menubar-app-template`). See that README for the full
signing walkthrough. In short:

1. **Once per Apple team:** create a Developer ID certificate and an App Store
   Connect API key (`scripts/signing/new-developer-id.sh`, then `make-p12.sh`).
2. **Once for this app:** `scripts/signing/sparkle-keys.sh ~/Keys/vicomp`. This
   writes the public key into `Resources/Info.plist`; commit that change. Until
   then the app runs with updates turned off. Back up the private key: without
   it, installed copies can never be updated.
3. Set the six repository secrets with `scripts/signing/set-github-secrets.sh`.
4. Release by pushing a tag:
   ```sh
   git tag v1.0.0
   git push origin v1.0.0
   ```
   The workflow tests, builds a universal app, signs and notarizes it, and
   publishes the DMG and `appcast.xml` to a GitHub release. Installed copies
   check `releases/latest/download/appcast.xml` once a day, or right away from
   **ViComp → Check for Updates…**.

The repository must be public for the update feed and DMG to download without a
GitHub login.

## License

[MIT](LICENSE). The app bundles [Sparkle](https://github.com/sparkle-project/Sparkle),
which has its own MIT license; `build-app.sh` copies both notices into the app's
`Contents/Resources`.
