# Permissions

Libre Screen Time requests only the permissions that each task needs.

## macOS folder access

The app reads Screen Time from these folders:

| folder | required | contents |
| --- | --- | --- |
| `~/Library/Biome` | yes | `streams/restricted` (`ScreenTime.AppUsage`, `App.InFocus` local and synced device streams, `App.WebUsage` fallback) and `sync/sync.db` (device platforms and OS builds; Apple leaves names empty, so the app labels devices by platform and identifier prefix) |
| `~/Library/Application Support/Knowledge` | yes | `knowledgeC.db` website usage |

The app grants these folders in System Settings > Privacy & Security > Files & Folders and does not ask for Full Disk Access or all-files access. The `~/Library/Biome` parent covers both the Biome streams and the sync metadata, so no subfolder grants are needed.

On macOS 27, access to these folders is protected by `kTCCServiceSystemPolicyPrivateFolders`; a bundle-ID app is refused without a grant and the system does not prompt. On macOS 27.3, the Full Disk Access deep link is retired and apps are no longer pre-added to Full Disk Access by a read attempt. Files & Folders is the supported pane, but the app does not appear there automatically after probing the protected folders: add it with + > Choose App… when it is missing.

Steps:

1. Open System Settings > Privacy & Security > Files & Folders, or click **Open Files & Folders** in the Libre Screen Time dashboard.
2. Find `Libre Screen Time.app` in the list. If it is not listed or under **+** > **Recently Requested**, click **+** below the list, choose **Choose App…**, press Command-Shift-G, paste the app path from **Copy App Path**, press Return, and select `Libre Screen Time.app`. Quit and reopen System Settings if the list looks stale. Denied private-folder probes are denied with `DB Action: None`, so macOS may not create a **Recently Requested** entry for the app.
3. Click the info button beside `Libre Screen Time.app`, click **+**, and add `~/Library/Biome` and `~/Library/Application Support/Knowledge`.
4. In the folder picker press Command-Shift-G, paste a path copied by clicking that folder row in the dashboard, press Return, and click Add. Repeat for the other folder.
5. Click **Done**. The app polls the folder probes every 1.5 seconds and refreshes the report when the grant appears; no relaunch is needed.

The app shows the same list with a live status for each folder. Click a folder row to copy its path. You can change folder grants later from the info button beside the app in Files & Folders.

### stale entries in the info sheet

The info sheet's **Access to Protected Folders** list shows folder grants (private folders) and other-app data container grants. Libre Screen Time needs only its two folder grants; never grant another app's container. If an old build or test left a stale entry such as another app under that list, clear Libre Screen Time's app-data records and reopen System Settings:

```sh
tccutil reset SystemPolicyAppDataDetailed com.bevry.libre-screen-time
tccutil reset SystemPolicyAppData com.bevry.libre-screen-time
```

`scripts/install.sh` runs these resets when installing or upgrading.

Do not grant file access to Terminal, Ghostty, OpenCode, or another terminal or harness. The app bundle and the login launcher (which opens the app through LaunchServices) hold the grant. The app runs the HTTP API and MCP endpoint in its own process. The CLI uses that API when the app runs, so the terminal needs no file access.

Folder access has no preflight API. Libre Screen Time detects a refusal by opening each protected folder and its probe paths, then checking the result.

## macOS signing

The app is signed with `BEVRY_SIGN_IDENTITY` when set, then the shared Bevry self-signing identity, then ad-hoc signing.

A stable signature gives the code requirement `identifier "com.bevry.libre-screen-time" and certificate root = H"..."`. This requirement survives rebuilds, so folder grants stay valid. An ad-hoc signature changes on each build and causes stale grants; reset with `tccutil reset SystemPolicyPrivateFolders com.bevry.libre-screen-time` and grant again.

The embedded login agent `com.bevry.libre-screen-time.login` is registered with ServiceManagement and runs `Contents/Helpers/libre-screen-time-login`, which calls `/usr/bin/open -g -a` for the installed app. LaunchServices makes the app its own TCC process, so the login launcher does not need its own grant.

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

The Mac app listens on port 47130 and advertises `_libre-screen-time._tcp` over Bonjour when **Sync with iPhone** is on (default). It serves only encrypted sync endpoints. macOS may show a Local Network permission prompt for Libre Screen Time; this is the only network permission the Mac app needs. All Screen Time content in sync traffic is encrypted with X25519 and AES-GCM, so the server is safe to leave on for public Wi-Fi. Pairing needs a single-use 6-digit code shown in the Mac app, valid for 10 minutes. Turn the toggle off to stop the listener and advertisement.

## summary

| platform | permission | scope |
| --- | --- | --- |
| macOS | Files & Folders folder grants | two required folders |
| macOS | none for the CLI when the app API runs | CLI talks to `127.0.0.1:47129` |
| iOS | Family Controls authorization | only when the build has the Family Controls entitlement |
| iOS | Developer certificate trust | once per free Personal Team certificate, in Settings > General > VPN & Device Management (not Settings > VPN) |
| iOS | Local Network (includes Bonjour) | Mac Sync discovery and sync; optional local HTTP API |
| macOS | Local Network permission (Bonjour) | iPhone sync server on port 47130; encrypted endpoints only |
