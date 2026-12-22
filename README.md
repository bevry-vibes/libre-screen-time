# Libre Screen Time

Read macOS and iOS Screen Time, and expose it to a CLI, an MCP server, a local HTTP API, and Apple Shortcuts.

**Status:** early release 0.3.6. Tested on macOS 27.3. The iOS app compiles for iOS 27 and includes both Screen Time extensions. A free Personal Team sideload runs the app shell, Mac Sync, and App Intents over synced macOS data; iPhone Screen Time data needs the Family Controls entitlement.

Libre Screen Time is a pure Swift app and library. All data stays on your devices. It has no accounts, no telemetry, and no network upload.

## what it does

- Reads Screen Time on this Mac from the local Biome streams and the `knowledgeC.db` database.
- Reads application usage synced from other devices on the same Apple Account, such as your iPhone.
- Provides a macOS menu-bar app and dashboard that holds the folder grants and serves the HTTP API and MCP endpoint in the app process. The dashboard has a floating Liquid Glass Usage / Mac Sync / Settings tab bar at the bottom of the window matching the iOS tabs; its menu bar menu shows only today's total. The Usage dashboard colours each device, stacks application and website bars by device, shows Applications and Websites side by side when the window is wide enough (stacked otherwise), filters bars and totals by clicking devices (multiple selectable), previews a device after hovering its row for 2 seconds, and renames devices inline. Right-click a device on macOS (or swipe it left on iOS) to hide it; hidden devices can be reviewed and unhidden in Settings.
- Shows a scrollable month red heatmap calendar on macOS and iOS, with daily cells and week-number cells both heatmapped; week cells include weekly totals. A column left of the weeks spells the month vertically (for example D E C E M B E R), can be clicked or tapped to select that month's totals, and is outlined blue only while month totals are the active filter; month day and week cells have no month outline of their own, and day/week filters show no blue month outline. The calendar only contains weeks from the earliest available sample through the current week, so it cannot scroll beyond available data. Unselected day and week cells are not dimmed; selection is shown only by the blue ring. The current day is selected by default; clicking a day shows day totals, clicking a week number shows week totals with a seven-day chart and daily average, and clicking the selected day or week again shows month totals. Selection rings and month navigation stay blue. Previous/next month arrows scroll quickly to center that month's weeks (or select that month directly when month totals are active); scrolling leaves a day/week filter unchanged, while manual scrolling in month totals selects the majority visible month. Today returns to the current day.
- Lets you choose history retention: Unlimited, 3 months, 1 month, 3 weeks, 2 weeks, 1 week, 3 days, or Today. Reads never fetch usage older than the retention cutoff, and the retention setting syncs between the Mac and iPhone over the encrypted Mac Sync connection.
- Device names sync from the Mac to the iPhone inside encrypted snapshots. Friendly names cover common macOS, iOS, tvOS, and Australian App Store identifiers, and stale website visits are clipped to browser foreground time.
- Syncs encrypted macOS Screen Time snapshots, retention, and device aliases to a paired iPhone over Bonjour on the local network. The sync uses X25519 key agreement and AES-GCM, so it is safe on public Wi-Fi.
- Provides an iOS app with Mac Sync, a Screen Time report extension, a threshold monitor extension, and App Intents.
- Exposes usage through:
  - a CLI: `libre-screen-time`
  - an MCP server over standard input and output, and over HTTP at `POST /mcp`
  - a local HTTP API: `http://127.0.0.1:47129`
  - Apple Shortcuts intents for threshold checks, totals, and summaries

## exact permissions on macOS

Libre Screen Time reads Screen Time from two folders only. Grant these folders in System Settings > Privacy & Security > Files & Folders. Do not grant Full Disk Access or all-files access.

- `~/Library/Biome` — application usage, synced device usage, and synced device metadata from Screen Time. This parent folder covers the Biome streams and sync database, so no separate subfolder grant is needed.
- `~/Library/Application Support/Knowledge` — website usage from `knowledgeC.db`.

Grant the folders on macOS 27.3 or later:

1. Click **Open Files & Folders** in the Libre Screen Time dashboard, or open System Settings > Privacy & Security > Files & Folders.
2. Find Libre Screen Time.app in the list. If it is not listed or under **+** > **Recently Requested**, click **+** below the list, choose **Choose App…**, press Command-Shift-G, paste the app path from **Copy App Path**, press Return, and select Libre Screen Time.app. Quit and reopen System Settings if the list looks stale.
3. Click the info button beside Libre Screen Time.app, then click **+** to open the folder picker.
4. In the folder picker press Command-Shift-G, paste a folder path copied by clicking that folder row in the dashboard, press Return, and click Add. Repeat for the other folder.
5. Click **Done**. The app polls for the grants and fills the report without a relaunch.

The Full Disk Access deep link is retired in macOS 27.3, and apps are no longer pre-added to Full Disk Access or Files & Folders just by trying to read a protected path: denied private-folder probes are not stored as TCC records and do not create a **Recently Requested** entry. macOS also has no API to prefill folders or trigger the folder prompt from an app. Files & Folders is the supported pane for folder-scoped grants. Edit folder grants later from the info button beside the app in Files & Folders.

If an older build left a stale entry such as another app under **Access to Protected Folders** in the info sheet, reset `SystemPolicyAppDataDetailed` and `SystemPolicyAppData` for `com.bevry.libre-screen-time` with `tccutil`, then reopen System Settings. Libre Screen Time needs only the two folder grants above.

Do not grant access to a terminal or to an agent host. The app bundle holds the folder grants. The app serves the HTTP API and MCP endpoint in its own process. The CLI uses the app API when the app is running, so the terminal needs no file access.

## quick start on macOS

1. Build and install the app, CLI, and login agent.

   ```sh
   scripts/install.sh --build
   ```

2. Grant the two folders to `Libre Screen Time.app` in System Settings > Privacy & Security > Files & Folders as described above.

3. Relaunch the app and verify the CLI.

   ```sh
   libre-screen-time status
   libre-screen-time today
   ```

4. Check the HTTP API.

   ```sh
   curl 'http://127.0.0.1:47129/v1/usage?date=today&format=text'
   ```

The login agent opens the app at login with `open -g`. The app starts the HTTP API and MCP endpoint automatically. Disable the server in the app's Automation section if you do not want it.

## Apple Shortcuts intents

Libre Screen Time provides App Intents for Shortcuts and Siri on macOS and iOS:

| intent | result | use |
| --- | --- | --- |
| Get Devices | device entities | List devices to filter and pass into Check/Get Screen Time |
| Get Applications | application entities | List applications to filter and pass into Check/Get Screen Time |
| Get Websites | website entities | List websites to filter and pass into Check/Get Screen Time |
| Check Screen Time | boolean | Check whether Screen Time today is more than a time limit |
| Get Screen Time | integer minutes | Get the total for today in minutes |
| Get Screen Time Summary | text | Get a readable summary of today |
| Refresh Screen Time Sync | text | Pull the latest encrypted snapshot from paired Macs on iPhone, or refresh the local snapshot on Mac |

The filter intents accept these filters:

- **Time Limit** (Check only): a duration such as 2 hours or 90 minutes. The check is strictly greater than the limit.
- **Devices**: selected devices, or empty for all devices.
- **Applications**: selected applications, or empty for all applications.
- **Websites**: selected websites or domains, or empty for no website filter.
- **Include Synced Devices**: include usage synced from other devices on the same Apple Account.

Use **Get Devices**, **Get Applications**, or **Get Websites**, apply a Shortcuts **Filter** or **Choose from List**, and pass the result into the matching **Devices**, **Applications**, or **Websites** input of Check Screen Time, Get Screen Time, or Get Screen Time Summary.

Example Shortcut:

1. Add **Check Screen Time** and set Time Limit to 2 hours.
2. Add an **If** action that tests the result.
3. If the result is true, turn on a Focus mode or show a notification.

On macOS, the intents read exact local data and synced device data. On iOS, the intents read exact data when Data Access is active. Without Data Access, the intents answer from the DeviceActivity threshold ladder, or from synced Mac snapshots when a Mac is paired. The threshold ladder is an estimate with a configurable step, 5 minutes by default. See [docs/shortcuts.md](docs/shortcuts.md) and [docs/ios.md](docs/ios.md).

## Mac to iPhone sync

The Mac app can sync encrypted Screen Time snapshots to the iPhone over Bonjour on the local network. This gives the free-team iOS app real Screen Time data from the Mac and from devices synced to the Mac.

1. In the Mac app's **iPhone Sync** section, keep **Sync with iPhone over Bonjour (encrypted)** on. The Mac advertises `_libre-screen-time._tcp` on port 47130. Approve the macOS Local Network prompt if it appears.
2. On the iPhone, open the **Mac Sync** tab, tap **Find Macs**, then **Pair** beside the Mac. The Mac opens a **Pair with iPhone** window with a single-use 6-digit code valid for 10 minutes. Enter the code on the iPhone. You can also click **Show Pairing Code** in the Mac app first. If Bonjour is blocked, use **Pair Manually** with the Mac address, port 47130, and the code.
3. After pairing, the Mac moves from the discovered list into **Paired Macs** on the iPhone. The iPhone pulls an encrypted snapshot of the last 7 days. The Usage tab shows the synced Mac data, and App Intents and the HTTP API answer from it.
4. Refresh from the **Mac Sync** tab or with the **Refresh Screen Time Sync** App Intent (also an App Shortcut phrase).

Encryption: pairing and sync use X25519 key agreement and AES-GCM with per-request nonces, authenticated additional data, timestamps, and replay rejection. The Mac sync server serves only `/v1/sync/info`, `/v1/sync/pair`, and `/v1/sync/pull`; `GET /v1/sync/info?requestPairing=1` asks the Mac app to show its pairing window without returning the code, and Screen Time data never crosses the network in plaintext. The pairing code is single-use and expires after 10 minutes. Bonjour exposes the service name on the local network, and public Wi-Fi users can see that encrypted sync traffic exists.

Limits: the Mac app must run, and both devices must reach each other on the same LAN (or use the manual address). Sync runs when the iPhone app refreshes in the foreground or when the Refresh Screen Time Sync intent runs. Shortcuts use the last synced snapshot and show its sync time. Paired iPhone data in the Mac snapshot is included as a synced device.

## CLI

```sh
libre-screen-time today
libre-screen-time today --device "My iPhone"
libre-screen-time today --app com.apple.Safari --json
libre-screen-time today --website github.com
libre-screen-time check --over 2h
libre-screen-time check --minutes 90 --app Safari --exit-code
libre-screen-time apps --date yesterday
libre-screen-time websites --date 2026-12-18
libre-screen-time devices
libre-screen-time status
libre-screen-time serve --port 47129
libre-screen-time mcp
```

The CLI tries the running app at `http://127.0.0.1:47129` first. If the app is not running, the CLI reads local files directly and uses the file access of its parent process. Use `--direct` to force a direct read. Read [docs/cli.md](docs/cli.md) for all commands and options.

## MCP server

Use the HTTP MCP endpoint while the app runs:

```
http://127.0.0.1:47129/mcp
```

Or start the stdio server:

```sh
libre-screen-time mcp
```

When the app runs, the stdio server proxies to the app API and needs no terminal file access. Example MCP client configuration:

```json
{
  "mcpServers": {
    "libre-screen-time": {
      "command": "/Users/you/.local/bin/libre-screen-time",
      "args": ["mcp"]
    }
  }
}
```

Tools: `get_screen_time`, `check_screen_time`, `list_apps`, `list_websites`, `list_devices`, `get_status`.

Read [docs/mcp.md](docs/mcp.md).

## HTTP API

The app serves the HTTP API on `127.0.0.1:47129` by default. Change the port or token in the app's Automation section. A standalone server is also available with `libre-screen-time serve --host 127.0.0.1 --port 47129`; that process uses the file access of its parent.

```sh
curl 'http://127.0.0.1:47129/v1/usage?date=today'
curl 'http://127.0.0.1:47129/v1/check?threshold_minutes=120'
curl -X POST 'http://127.0.0.1:47129/v1/check' -H 'Content-Type: application/json' \
  -d '{"threshold_minutes": 120, "applications": ["com.apple.Safari"], "include_synced": false}'
curl 'http://127.0.0.1:47129/v1/devices'
curl 'http://127.0.0.1:47129/v1/status'
```

Read [docs/http-api.md](docs/http-api.md) for routes, parameters, and response shapes.

## what counts as Screen Time

- With no content filter, the total counts applications only. Website usage is a breakdown of browser activity and does not add to the total.
- With an application filter, the total counts matching application usage.
- With a website filter, the total counts matching website usage only.
- With both filters, the total is the union. Website usage inside a selected browser application is not counted twice.
- Device filters apply to all queries. Application filters match bundle identifiers or application names. Website filters match domains, subdomains, and URLs.

## iOS app and free vs paid accounts

The iOS app has three targets: `Libre Screen Time`, `LibreScreenTimeReport`, and `LibreScreenTimeMonitor`. It has three tabs: Usage, Mac Sync, and Settings.

Apple rules from the Screen Time frameworks:

- Screen Time APIs on iPhone need the `com.apple.developer.family-controls` entitlement.
- Free Personal Teams cannot sign Family Controls. Xcode reports a signing error when a build requests it.
- TestFlight and App Store builds need the paid Apple Developer Program. This project does not target App Store builds.

Build modes:

| command | configuration | entitlements | use |
| --- | --- | --- | --- |
| `scripts/build-ios.sh` | Debug | none, unsigned | Simulator compile check |
| `scripts/build-ios.sh --device` | Debug | none | Free Personal Team sideload. Runs the app shell, Mac Sync, settings, App Intents, and HTTP API. Shows synced Mac Screen Time data. iPhone's own Screen Time data needs Family Controls. |
| `scripts/build-ios.sh --family-controls` | Release | Family Controls and App Group | Paid team sideload with Screen Time report, threshold ladder, and intents |

For device builds, enable Developer Mode on the iPhone first: Settings > Privacy & Security > Developer Mode. Then connect the iPhone, trust the computer, and run one of the device commands. Add `--install` to install and launch on the connected iPhone. For a free Personal Team build, open Settings > General > VPN & Device Management on the iPhone (not the top-level Settings > VPN row), select the Apple Development certificate, and tap Trust before the first launch.

Read [docs/ios.md](docs/ios.md) and [docs/permissions.md](docs/permissions.md).

## development

- `swift test` runs the core test suite.
- `scripts/build-cli.sh` builds the CLI.
- `scripts/build-macos.sh` builds and signs the macOS app and helper CLI.
- `scripts/build-ios.sh` builds the iOS app and extensions.
- `scripts/install.sh` installs the app, CLI, and login agent.
- `scripts/uninstall.sh` removes the app, CLI, and login agent. Add `--purge` to remove preferences, caches, and logs.

Layout:

- `Sources/LibreScreenTimeCore`: models, query engine, macOS data providers, folder permission checks, snapshot store, HTTP router, server, API client, MCP handler, App Intents.
- `Sources/LibreScreenTimeCLI`: the `libre-screen-time` command-line tool.
- `Apps/MacOS`: macOS menu-bar app and dashboard.
- `Apps/IOS`: iOS app, report extension, monitor extension, entitlements.
- `Apps/Shared/ThresholdLadder.swift`: shared threshold ladder code for the app and monitor extension.
- `project.yml`: XcodeGen project definition. Run `xcodegen generate` after adding files.
- `DESIGN.md`: architecture, data source facts, decisions, and open items.
- `docs/`: CLI, MCP, HTTP API, Shortcuts, permissions, and iOS guides.

Read [DESIGN.md](DESIGN.md) before changing a data source or a usage rule.

## prior art

Libre Screen Time builds on local findings and open work from these projects:

- [Dorothy](https://dorothy.bevry.me)'s `screentime` command for `knowledgeC.db` queries.
- [arraypress/swift-app-usage](https://github.com/arraypress/swift-app-usage) for the documented macOS 27 Biome SEGB and ScreenTime.AppUsage layout.
- [Siddhu7007/screen-time-api-agent-skill](https://github.com/Siddhu7007/screen-time-api-agent-skill) for the Screen Time API evidence baseline.
- [tomoyanakano/screentime-mcp-server](https://github.com/tomoyanakano/screentime-mcp-server), [adityapidaparti/tempo-cli](https://github.com/adityapidaparti/tempo-cli), and [0Itsuki0/SwiftUI_DeviceActivityReportDemo](https://github.com/0Itsuki0/SwiftUI_DeviceActivityReportDemo) for prior work on MCP, merged local sources, and report extensions.

Libre Screen Time is not affiliated with Apple. Screen Time, Family Controls, DeviceActivity, and Shortcuts are Apple technologies.

<!-- LICENSE/ -->

## License

Unless stated otherwise all works are:

- Copyright &copy; [Benjamin Lupton](https://balupton.com)

and licensed under:

- [Reciprocal Public License 1.5](http://spdx.org/licenses/RPL-1.5.html)

<!-- /LICENSE -->
