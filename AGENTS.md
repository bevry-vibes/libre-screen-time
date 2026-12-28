# AGENTS.md

This project conforms to Bevry's skills.
Reference their remote URLs only — do not pull their contents into this file.
When a referenced skill applies with your project's tweaks, the local `<name>.md` file at this repo root references the remote URL and lists the tweaks underneath;
this process is documented in the upstream repo's [local tweaks pattern](https://github.com/bevry-vibes/skills#local-tweaks-pattern).

- https://github.com/bevry-vibes/skills/blob/main/policy.md — **applies.** Bevry's AI policy, mandating which AIs are permitted
- https://github.com/bevry-vibes/skills/blob/main/license.md — **applies.** Use RPL-1.5 for agent-generated work and keep the README license segment
- https://github.com/bevry-vibes/skills/blob/main/secrets.md — **applies.** Secrets come only from documented locations; never probe for them, print them, or commit them
- https://github.com/bevry-vibes/skills/blob/main/author.md — **applies.** Authorship: system git identity, one fresh co-author or assisted-by trailer, and unsigned agent commits
- https://github.com/bevry-vibes/skills/blob/main/commits.md — **applies.** Conventional Commits, one logical change per commit, and the release flow
- https://github.com/bevry-vibes/skills/blob/main/conventions.md — **applies.** Bevry base config files, ASD-STE100 writing, no width wrapping, and splat naming
- https://github.com/bevry-vibes/skills/blob/main/plans.md — **applies.** Plans and transcript companions live in `.plans/`
- https://github.com/bevry-vibes/skills/blob/main/design.md — **applies.** Keep evergreen decisions in `DESIGN.md`
- https://github.com/bevry-vibes/skills/blob/main/build.md — **applies.** macOS app bundle, stable signing identity, LaunchAgent, and Full Disk Access rules
- https://github.com/bevry-vibes/skills/blob/main/automate.md — **applies.** Request only the exact permissions. Never grant a terminal or harness; grant folder-scoped access only to `Libre Screen Time.app`.
- https://github.com/bevry-vibes/skills/blob/main/emdash.md — **does not apply.** This project has no EmDash CMS.
- https://github.com/bevry-vibes/skills/blob/main/cloudflare.md — **does not apply.** This project has no Cloudflare deployment.
- https://github.com/bevry-vibes/skills/blob/main/python.md — **does not apply.** This project uses Swift and bash only.
- https://github.com/bevry-vibes/skills/blob/main/powershell.md — **does not apply.** This project has no PowerShell code.
- https://github.com/bevry-vibes/skills/blob/main/zig.md — **does not apply.** This project has no Zig code.
- https://github.com/bevry-vibes/skills/blob/main/zcode.md — **does not apply.** This project has no ZCode delegation.
- https://github.com/bevry-vibes/skills/blob/main/minimax.md — **does not apply.** This project uses no MiniMax model tweaks.

## project rules

- Write all app, CLI, library, and test code in pure Swift. Keep bash only for build, install, and uninstall scripts.
- Support only the latest iOS and macOS releases: iOS 27 and macOS 27. Do not add availability paths for older releases.
- Pin Swift to the latest version in `Package.swift` and CI.
- Keep the bundle identifiers and storage names stable:
  - macOS and iOS app: `com.bevry.libre-screen-time`
  - report extension: `com.bevry.libre-screen-time.report`
  - monitor extension: `com.bevry.libre-screen-time.monitor`
  - App Group: `group.com.bevry.libre-screen-time`
  - login LaunchAgent: `com.bevry.libre-screen-time.login`
  - default HTTP port: 47129
  - macOS device colours: `~/Library/Application Support/LibreScreenTime/device-colors.json`
  - iOS local overrides: `local-device-colors.json` and `local-device-aliases.json`
- Keep all usage data on the device. Do not add upload, telemetry, analytics, or accounts. The macOS HTTP server binds loopback by default.
- Request only the exact permissions. On macOS 27.3, guide users to Files & Folders (not the retired Full Disk Access deep link) with only `~/Library/Biome` and `~/Library/Application Support/Knowledge`. Probe the folders before opening `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_FilesAndFolders` and poll for the grant so the report refreshes without a relaunch. Do not claim the app appears under + > Recently Requested: denied private-folder probes store no TCC record, so the card must give the + > Choose App fallback (Copy App Path and Command-Shift-G) and the folder picker Command-Shift-G flow with per-folder click-to-copy. Never ask for all-files access, another app's data container, or access to a terminal, Ghostty, or an agent host. Clear stale other-app data entries with `tccutil reset SystemPolicyAppDataDetailed com.bevry.libre-screen-time` and `SystemPolicyAppData` when the Files & Folders info sheet shows them.
- Use [macos-tcc](https://github.com/bevry-vibes/macos-tcc) for macOS helper-app packaging, stable signing, TCC guidance, and embedded `SMAppService` login agents. Keep the login LaunchAgent label `com.bevry.libre-screen-time.login`; `scripts/build-macos.sh` embeds `tcc-login-agent` and its LaunchAgent through `macos-tcc/scripts/embed-login-agent.sh`, and the app uses `MacosTCC.LoginAgent` for registration and command-line control. Keep the HTTP API and MCP server inside the app process; the login agent opens the app with `open -g` so the app bundle holds the TCC identity. Do not add a project-local login-agent implementation or legacy `~/Library/LaunchAgents` plist.
- Keep the CLI HTTP-first: use the app API when it runs and fall back to direct reads. `--direct` forces direct reads.
- iOS Debug builds must sign with empty sideload entitlements. Free Personal Teams cannot sign Family Controls or App Groups. Keep `com.apple.developer.family-controls` and App Groups in the Release entitlements only. Do not add `com.apple.developer.family-controls.app-and-website-usage` to default entitlements; it is an EU-only opt-in.
- Do not add App Store or TestFlight build steps. The project targets local sideloading only.
- Never commit real usage data, device names, snapshots, or logs. Tests use temporary synthetic fixtures only.
- Keep App Intents in `Sources/LibreScreenTimeCore/Intents`. Keep the `AppShortcutsProvider` in each app target, because a static package library drops the provider metadata.
- Run `xcodegen generate` after adding or removing files in an app target. Commit `LibreScreenTime.xcodeproj` with `project.yml`.
- Unset `LIBRARY_PATH`, `LDFLAGS`, and `CPPFLAGS` for iOS `xcodebuild` calls. The Dorothy environment sets macOS SDK library paths that break iOS links.
- Read `DESIGN.md` before changing a data source, a usage rule, the sync protocol, or an iOS data access path.
- `docs/` is tracked. The base `.gitignore` ignores it, so the custom section re-includes it.
- Version 0.2.0 renamed the project from Open Screen Time to Libre Screen Time. Keep the new names everywhere.
- Mac to iPhone sync must stay end-to-end encrypted. Keep X25519 + HKDF-SHA256 + AES-GCM, authenticated additional data, per-request nonces, timestamp windows, and replay rejection. Never add a plaintext sync data endpoint. Pairing codes are single-use and expire after 10 minutes.
- Keep the sync server on port 47130 and Bonjour service type `_libre-screen-time._tcp`. It must serve only `/v1/sync/info`, `/v1/sync/pair`, and `/v1/sync/pull`. `GET /v1/sync/info?requestPairing=1` asks the Mac app to open its local pairing-code window and must never return the code over the network. Hide already-paired Macs from the iPhone discovered list.
- Keep `RefreshScreenTimeSyncIntent` and the App Shortcut phrases registered in both app targets. Keep `NSBonjourServices` and the Local Network purpose string in the iOS Info.plist.
- Keep the iOS free-team path working: Mac Sync uses the app container and no App Group or Family Controls entitlement.
- Device builds need Developer Mode enabled on the iPhone, a concrete device destination (`-destination 'platform=iOS,id=<udid>'`) so xcodebuild can register the device with the team, and a one-time trust of the Apple Development certificate in Settings > General > VPN & Device Management on the iPhone. State clearly that this is not the top-level Settings > VPN row.
- Keep `NSExtension` with `NSExtensionPointIdentifier = com.apple.deviceactivityui.report-extension` and `NSExtensionAttributes.DeviceActivityReportExtension.ContextIdentifiers` in the report extension Info.plist. Do not add `NSExtensionPrincipalClass`; the extension point rejects it.
