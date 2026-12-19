# Permissions

Libre Screen Time requests only the permissions that each task needs.

## macOS folder access

The app reads Screen Time from these folders:

| folder | required | contents |
| --- | --- | --- |
| `~/Library/Biome/streams/restricted` | yes | `ScreenTime.AppUsage`, `App.InFocus` local and synced device streams, `App.WebUsage` fallback |
| `~/Library/Application Support/Knowledge` | yes | `knowledgeC.db` website usage |
| `~/Library/Biome/sync` | no | `sync.db` device names, models, and platforms for synced devices |

The settings pane is named Full Disk Access, but the app does not ask for all-files access. Use Choose Folders so macOS grants only the folders you select.

On macOS 27.3 or later, Full Disk Access offers folder-scoped grants. On macOS 27, access to these folders is protected by `kTCCServiceSystemPolicyPrivateFolders`; a bundle-ID app is refused without a grant and the system does not prompt.

Steps:

1. Open System Settings > Privacy & Security > Full Disk Access.
2. Click + and select `Libre Screen Time.app`.
3. Click **Choose Folders**. Do not choose Bypass System Protections.
4. Add `~/Library/Biome/streams/restricted` and `~/Library/Application Support/Knowledge`. Add `~/Library/Biome/sync` only if you want synced device metadata.
5. Click Done. Quit and open Libre Screen Time again.

The app shows the same list with a live status for each folder and a Copy Folder Paths button. You can change folder grants later from the info button beside the app in Files & Folders.

Do not grant file access to Terminal, Ghostty, OpenCode, or another terminal or harness. The app bundle and the login agent (which opens the app through LaunchServices) hold the grant. The app runs the HTTP API and MCP endpoint in its own process. The CLI uses that API when the app runs, so the terminal needs no file access.

Full Disk Access has no preflight API. Libre Screen Time detects a refusal by opening each protected folder and checking the result.

## macOS signing

The app is signed with `BEVRY_SIGN_IDENTITY` when set, then the shared Bevry self-signing identity, then ad-hoc signing.

A stable signature gives the code requirement `identifier "com.bevry.libre-screen-time" and certificate root = H"..."`. This requirement survives rebuilds, so folder grants stay valid. An ad-hoc signature changes on each build and causes stale grants; reset with `tccutil reset SystemPolicyPrivateFolders com.bevry.libre-screen-time` and grant again.

The login agent `com.bevry.libre-screen-time.login` runs `/usr/bin/open -g -a` for the installed app. LaunchServices makes the app its own TCC process, so the launch agent does not need its own grant.

## iOS Screen Time authorization

When the app holds the `com.apple.developer.family-controls` entitlement, it requests Screen Time authorization with `AuthorizationCenter.shared.requestAuthorization(for: .individual)`. This is the only Screen Time permission.

The app and its extensions use these capabilities:

| target | capability | why |
| --- | --- | --- |
| app | `com.apple.developer.family-controls` | Request authorization, embed the report, schedule threshold monitoring |
| report extension | `com.apple.developer.family-controls` | Render `DeviceActivityReport` content |
| monitor extension | `com.apple.developer.family-controls` | Receive DeviceActivity threshold callbacks |
| app and monitor extension (Release only) | App Group `group.com.bevry.libre-screen-time` | Share threshold ladder state and snapshots |

The Debug configuration uses empty sideload entitlements. A free Personal Team can sign that build. Apple does not grant Family Controls to Personal Teams, and the Personal Team profile does not include App Groups, so Debug builds show an explanation instead of Screen Time data.

The Release configuration adds `com.apple.developer.family-controls`. It needs a paid Apple Developer Program team with the Family Controls capability. Distribution approval from Apple is only needed for TestFlight or App Store distribution, not for local sideloading from Xcode.

## iOS Data Access (optional, EU only)

Exact host-app values and filters use `DeviceActivityData.activityData(filteredBy:using:)` and need:

- the `com.apple.developer.family-controls.app-and-website-usage` entitlement on the app
- authorization status `.approvedWithDataAccess`
- iOS 27

The entitlement is not in the default entitlements files. Add `com.apple.developer.family-controls.app-and-website-usage` to `Apps/IOS/Entitlements/LibreScreenTime.entitlements` only when you have a provisioned capability for it.

Apple limits customer installs with Data Access to devices in the EU signed in with an EU Apple Account. Development can use Data Access in other regions with an Apple-provided provisioning profile. Only one app on a device can hold Data Access at a time.

Without Data Access:

- the report extension shows exact totals and breakdowns inside the app
- the report extension cannot export values to the app
- the app answers all-application Shortcuts threshold checks from the DeviceActivity threshold ladder
- application and website filters return an error

## iOS local network

iOS shows one Local Network permission prompt when the app first uses the network on the LAN. Libre Screen Time uses it for:

- **Mac Sync:** Bonjour discovery of `_libre-screen-time._tcp` and encrypted sync requests to paired Macs.
- **Local HTTP API:** optional. It is off by default. When you turn it on in Settings, the server listens while the app is open. Use a bearer token when other devices can reach the phone.

No other iOS permission is requested. No camera, photos, or contacts.

## macOS iPhone sync server

The Mac app listens on port 47130 and advertises `_libre-screen-time._tcp` over Bonjour when **Sync with iPhone** is on (default). It serves only encrypted sync endpoints. macOS may show a Local Network permission prompt for Libre Screen Time; this is the only network permission the Mac app needs. All Screen Time content in sync traffic is encrypted with X25519 and AES-GCM, so the server is safe to leave on for public Wi-Fi. Pairing needs a single-use 6-digit code shown in the Mac app, valid for 5 minutes. Turn the toggle off to stop the listener and advertisement.

## summary

| platform | permission | scope |
| --- | --- | --- |
| macOS | Full Disk Access with Choose Folders | two required folders; one optional folder |
| macOS | none for the CLI when the app API runs | CLI talks to `127.0.0.1:47129` |
| iOS | Family Controls authorization | only when the build has the Family Controls entitlement |
| iOS | Developer certificate trust | once per free Personal Team certificate, in Settings > General > VPN & Device Management (not Settings > VPN) |
| iOS | Local Network (includes Bonjour) | Mac Sync discovery and sync; optional local HTTP API |
| macOS | Local Network permission (Bonjour) | iPhone sync server on port 47130; encrypted endpoints only |
