# Permissions

## macOS Full Disk Access

Open Screen Time reads these protected locations on macOS:

- `~/Library/Biome/streams/restricted/ScreenTime.AppUsage/local` — local Mac application usage.
- `~/Library/Biome/streams/restricted/App.InFocus/local` — local foreground stream.
- `~/Library/Biome/streams/restricted/App.InFocus/remote/<device-id>` — synced device application usage.
- `~/Library/Biome/streams/restricted/App.WebUsage/local` — fallback website usage.
- `~/Library/Biome/sync/sync.db` — device peer metadata.
- `~/Library/Application Support/Knowledge/knowledgeC.db` — fallback application usage and primary website usage.

Grant Full Disk Access to `Open Screen Time.app`:

1. Open System Settings > Privacy & Security > Full Disk Access.
2. Click + and select `Open Screen Time.app`.
3. Enable the switch for Open Screen Time.
4. Quit and reopen the app. The LaunchAgent also needs a restart: `launchctl kickstart -k gui/$(id -u)/com.bevry.open-screentime.server`.

Do not grant Full Disk Access to Terminal, Ghostty, OpenCode, or another terminal or harness. When you run the CLI directly from a terminal, that terminal needs its own grant. Prefer the app bundle, the LaunchAgent, and the HTTP API.

Full Disk Access has no preflight API. Open Screen Time detects a refusal by opening the protected paths and reporting the failure.

## macOS signing

The app is signed with the shared Bevry self-signing identity when it is present, then `BEVRY_SIGN_IDENTITY`, then ad-hoc signing.

A stable signature gives the code requirement `identifier "com.bevry.open-screentime" and certificate root = H"..."`. This requirement survives rebuilds, so the Full Disk Access grant stays valid. An ad-hoc signature changes on each build and causes a new prompt.

## iOS Family Controls

The iOS app and its two extensions use the `com.apple.developer.family-controls` entitlement:

- main app: request authorization, run the report view, schedule threshold monitoring
- report extension: render DeviceActivityReport content
- monitor extension: receive DeviceActivity threshold callbacks

Before App Store distribution, request the Family Controls entitlement for the app and for each extension:

- [Family Controls distribution request](https://developer.apple.com/contact/request/family-controls-distribution)
- [Apple guide: Requesting the Family Controls entitlement](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement)

## iOS Data Access

Exact host-app usage values and filters need:

- the `com.apple.developer.family-controls.app-and-website-usage` entitlement on the main app
- authorization status `.approvedWithDataAccess`
- iOS 27

Apple limits customer installs with Data Access to devices in the EU signed in with an EU Apple Account. Development and testing can use Data Access in other regions with an Apple-provided provisioning profile. Only one app on a device can hold Data Access at a time.

Without Data Access:

- the report extension shows exact totals and breakdowns inside the app
- the report extension cannot export values to the app, because Apple isolates that extension
- the app answers all-application Shortcuts threshold checks from the DeviceActivity threshold ladder
- application and website filters return an error

See [ios.md](ios.md) for build and device steps.

## iOS local network

The optional iOS HTTP API listens on local interfaces while the app is open. iOS shows a Local Network permission prompt. Enable the API only on trusted networks, and set a bearer token when other devices can reach the phone.
