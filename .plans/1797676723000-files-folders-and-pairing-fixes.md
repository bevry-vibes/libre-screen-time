* Assisted-by: OpenCode · DeepSeek V4.1 Flash <opencode-opencodego-deepseekv41flash@local>
* Companion: [1797676723000-files-folders-and-pairing-fixes.companion.md](1797676723000-files-folders-and-pairing-fixes.companion.md)

# Files & Folders grants and Mac Sync pairing fixes

## Goal

Fix v0.3.0 issues: the macOS dashboard opened the retired Full Disk Access deep link and did not lead to the Files & Folders grant flow, and the iPhone Mac Sync Pair button was disabled when discovery reported no active pairing code. Also request the `~/Library/Biome` parent folder instead of its subfolders.

## Changes

- macOS permissions: request two folders only, `~/Library/Biome` and `~/Library/Application Support/Knowledge`. `~/Library/Biome` covers both the Biome streams and sync metadata. Permission checks probe protected paths inside each folder.
- macOS dashboard: open `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders` via **Open Files & Folders**. Probe folders before opening so macOS lists the app under Files & Folders and under + > Recently Requested. Poll every 1.5 seconds while access is missing and refresh automatically when the grant appears.
- Mac Sync pairing: keep Pair enabled for every discovered Mac. Show a clear subtitle when pairing availability is stale, refresh pairing state from the Mac server's active code so consumed or expired codes disappear, and keep pairing codes valid for 10 minutes.
- Update README, DESIGN, AGENTS, docs, scripts, tests, and bump to 0.3.1.

## Verification

- `swift test`: 29 tests in 6 suites pass.
- macOS Release app builds, signs with Bevry Self-Signing, and installs; `libre-screen-time status` reports the two new folder paths.
- iOS simulator build and signed Debug device build pass; installed on the connected iPhone.
- The Mac dashboard now points at the Files & Folders pane and lists Libre Screen Time under + > Recently Requested after probing. Owner can grant the two folders and verify the report fills without a relaunch.

## Owner actions

1. On the iPhone, open Libre Screen Time, Mac Sync tab, tap **Pair** beside the Mac (no longer greyed out), and enter the code shown on the Mac.
2. On the Mac, click **Open Files & Folders**, click the info button beside Libre Screen Time.app, click **+**, and add `~/Library/Biome` and `~/Library/Application Support/Knowledge`.
