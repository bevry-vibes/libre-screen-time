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
- Mac Sync pairing UX follow-up from the live pairing test: the iPhone Mac Sync tab filters paired Macs out of the discovered list so a paired Mac moves into **Paired Macs**, reports when every discovered Mac is already paired, and tapping **Pair** sends `GET /v1/sync/info?requestPairing=1` to ask the Mac app to open a **Pair with iPhone** window with the 6-digit code. Reuses an active code, starts one when none exists, and never returns the code over the network. The paired-list filter lives in `SyncPairingFilter`.
- Synced device labels follow-up: Apple leaves `DevicePeer.name` empty on current macOS/iOS builds and stores the OS build in `model`, so names are absent even with full `~/Library/Biome` access. Map the full Biome platform enum (iPad, iPhone, macOS desktop/portable, Apple TV, Apple Watch, HomePod, Vision) and add platform-aware fallback names such as `Synced iPhone 96C9457C` and `Synced Apple TV BB66DDD8`.
- Device rename UI: persistent aliases in `~/Library/Application Support/LibreScreenTime/device-aliases.json` (0600) override names in dashboard, reports, CLI, HTTP API, snapshots, and iPhone sync; blank resets. The device name is inline editable with a text cursor, click selects all, Return saves, Escape cancels. Fixed-width platform icons align all device labels.
- App names: preload `AppNameCatalog` with the top 100 free and top 100 paid Australian App Store apps plus common synced-device apps, merged with installed Mac app names and Apple defaults. Verified Amazon Prime Video and ABC iview resolve for synced TV usage.
- Per-device dashboard bars: each device has a stable hash colour. `UsageItem.deviceSeconds` splits each application and website bar into device segments. Hovering a segment highlights that device across all bars, dims others, updates right-hand totals and tooltips for that device. Clicking device rows locks a multi-device filter and disables hover previews; clicking again unlocks; summary and item totals show only selected devices.
- Apple TV identity investigation: `DevicePeer.model` is the OS build, not a hardware model or generation. iOS/macOS Biome data has no per-user Screen Time attribution. `BB66DDD8` is the active TV (tvOS 26.6.1 build 23L781, still syncing today) and shows ABC iview and Amazon Prime Video; `D90D5761` is an inactive TV (tvOS 27 beta 5 build 24J5346a, last sync 2026-08-18). No today TV records for Plex or Plezy exist in the synced stream.

## Verification

- `swift test`: 34 tests in 6 suites pass, including pairing, wrong-code single-use, expiry, replay, tamper, unauthorized, snapshot store, real HTTPServer + NWConnection pairing and pull, `requestPairing=1` handler notification over both in-process and real NWConnection transport, paired-Mac discovered-list filtering, platform mapping, fallback names, a `sync.db` fixture, app-name catalogue coverage, per-device item breakdown, and alias persistence/reset.
- macOS 0.3.2 Release app builds, signs with Bevry Self-Signing (stable requirement across rebuilds), and installs. After the owner granted the two folders, `/v1/status` and `libre-screen-time status` report all four sources readable with record counts, and `today`/`apps`/`websites` return the report through the app API without relaunch. Folder grants survived the 0.3.2 rebuild and install.
- The permissions card is hidden when both required folders are readable, and the report/snapshot refresh automatically once grants appear.
- iOS simulator build and signed Debug 0.3.2 device build pass; installed on the connected iPhone.
- v0.3.2 was pushed and released after pairing succeeded: commits through `6acdc40` are on origin/main and tag `v0.3.2`; CI and release workflows passed and both release assets are published.
- v0.3.3 is pushed, tagged, and released; CI and release workflows passed with both assets.
- Local commits `6c6e914` (device rename and icons), `25c63db` (release 0.3.4), and `05114d8` (per-device bars, app catalogue, inline rename refinement, iOS path fix) are local; 0.3.4 is built and installed on Mac and iPhone.
- Live `/v1/devices` from installed 0.3.3 reports `Synced iPhone 96C9457C` [iOS] and `Synced Apple TV BB66DDD8` [tvOS]; `today` shows all three devices with total 10h53m and all four sources readable.
- Live 0.3.4 verification: temporary device aliases applied through `/v1/devices` and `today` then cleared; `today` resolves Amazon Prime Video and ABC iview; JSON `deviceSeconds` splits app time by device; Mac and iPhone 0.3.4 builds install and all four sources remain readable.
- Live iPhone pairing succeeded on 2026-12-19T14:51:30Z: `sync-state.json` lists the iPhone public key, and the owner's iPhone screenshot shows **Paired Macs** with `Last synced 19 Dec 2026 at 10:51 pm`.
- Live pairing-window check against the installed Mac 0.3.2 app: `GET /v1/sync/info?requestPairing=1` returned only protocol version, public key, and pairing availability (no code), set `pairingAvailable` to true, and `CGWindowListCopyWindowInfo` showed an onscreen `Pair with iPhone` window (window 7643, 419×335 at layer 0).

## Owner actions

1. On the iPhone (Libre Screen Time 0.3.2 installed), open **Mac Sync**: the paired Mac stays under **Paired Macs** and must not appear under **Find a Mac on This Network**. Tapping **Find Macs** should say every discovered Mac is already paired.
2. To exercise the new pairing flow again, remove the paired Mac, tap **Find Macs**, tap **Pair** beside the Mac: the Mac opens the **Pair with iPhone** window with a code, and after pairing the Mac moves to **Paired Macs**.
3. v0.3.2 and v0.3.3 are released. Push main and tag/release v0.3.4 with device renaming, aligned platform icons, segmented per-device bars and filters, and the Australian app name catalogue, then verify CI and the GitHub release assets.
