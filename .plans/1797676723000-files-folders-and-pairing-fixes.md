* Assisted-by: OpenCode · DeepSeek V4.1 Flash <opencode-opencodego-deepseekv41flash@local>
* Assisted-by: OpenCode · DeepSeek V4.1 Flash <opencode-deepseek-deepseekv41flash@local>
* Companion: [1797676723000-files-folders-and-pairing-fixes.companion.md](1797676723000-files-folders-and-pairing-fixes.companion.md)

# Files & Folders grants and Mac Sync pairing fixes

## Goal

Fix v0.3.0 issues: the macOS dashboard opened the retired Full Disk Access deep link and did not lead to the Files & Folders grant flow, and the iPhone Mac Sync Pair button was disabled when discovery reported no active pairing code. Also request the `~/Library/Biome` parent folder instead of its subfolders.

## Changes

- macOS permissions: request two folders only, `~/Library/Biome` and `~/Library/Application Support/Knowledge`. `~/Library/Biome` covers both the Biome streams and sync metadata. Permission checks probe protected paths inside each folder.
- macOS dashboard: open `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders` via **Open Files & Folders**. Probe folders before opening and poll every 1.5 seconds while access is missing, refreshing automatically when the grant appears. Do not claim the app appears under Files & Folders > + > Recently Requested: denied private-folder probes are denied with `DB Action: None` and store no TCC record. The permissions card walks through **+** > **Choose App…** when the app is missing, **Copy App Path**, and Command-Shift-G; each folder row copies its own path for the folder picker's Command-Shift-G.
- Mac Sync pairing: keep Pair enabled for every discovered Mac. Show a clear subtitle when pairing availability is stale, refresh pairing state from the Mac server's active code so consumed or expired codes disappear, and keep pairing codes valid for 10 minutes.
- Update README, DESIGN, AGENTS, docs, scripts, tests, and bump to 0.3.2 as the verified follow-up to the premature v0.3.1 release.

## Verification

- `swift test`: 29 tests in 6 suites pass, including pairing, wrong-code single-use, expiry, replay, tamper, unauthorized, snapshot store, and real HTTPServer + NWConnection pairing and pull.
- macOS 0.3.2 Release app builds, signs with Bevry Self-Signing (stable requirement across rebuilds), and installs. After the owner granted the two folders, `/v1/status` and `libre-screen-time status` report all four sources readable with record counts, and `today`/`apps`/`websites` return the report through the app API without relaunch. Folder grants survived the 0.3.2 rebuild and install.
- The permissions card is hidden when both required folders are readable, and the report/snapshot refresh automatically once grants appear.
- iOS simulator build and signed Debug 0.3.2 device build pass; installed on the connected iPhone.
- Local commits `0ec8501` (fix) and `7055a3a` (release 0.3.2) and the installed macOS/iOS 0.3.2 builds contain this work, but nothing is pushed or tagged yet.
- Live iPhone pairing and sync through the Mac **Show Pairing Code** button and the iPhone **Mac Sync** tab remain for owner verification before any v0.3.2 push or release.

## Owner actions

1. On the Mac, open Libre Screen Time and click **Show Pairing Code** in the iPhone Sync section.
2. On the iPhone (Libre Screen Time 0.3.2 installed), open **Mac Sync**, tap **Find Macs**, tap **Pair** beside the Mac (enabled), and enter the 6-digit code. Confirm the Today tab shows synced Mac data and **Refresh Sync** works.
3. After owner confirms pairing, push main and tag/release v0.3.2, then verify CI and the GitHub release assets.
