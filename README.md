# Libre Screen Time

Read macOS and iOS Screen Time at a glance, with a private native dashboard on your Mac and iPhone.

Libre Screen Time is a pure Swift app that shows how you spend your time across your Mac and synced devices. All usage data stays on your devices. It has no accounts, no telemetry, and no network upload.

**Status:** early release 0.5.0. macOS 27.3 and iOS 27 are supported. The iPhone app sideloads with a free Personal Team for app shell, Mac Sync, settings, automation, and synced Mac data; reading iPhone-local Screen Time requires the Family Controls entitlement.

## Features

- **Usage dashboard** — red heatmap month calendar with daily and weekly totals, selectable days, weeks, months, weekdays, and all visible weeks or months, plus a date-range pill and selected total in the calendar header. Previous/next arrows step by day, week, or month and move between adjacent column selections (Months → Weeks → weekday columns); Today returns to the current day.
- **Averages card** — monthly, weekly, and daily averages across your available history, centered in three equal columns.
- **Device cards** — every known visible device appears above the calendar with its own distinct, persistent colour and selection check; selected device cards get the blue selection border. New devices avoid red, prefer non-blue swatches that stay clearly different from earlier device colours, and use blue only as a last-resort fallback. Click or tap cards to filter the heatmap, totals, and lists; right-click on macOS or hold/force-touch on iOS to Rename, Choose Device Color from a swatch popover, or Hide. Hidden devices can be restored in Settings.
- **Applications and Websites** — colour-segmented bars show time by device and recompute for the selected period and device filter. When a period has no website data, the Websites section explains that iOS websites and non-Safari websites are not yet trackable.
- **History retention** — keep unlimited history or limit reads to 3 months, 1 month, 3 weeks, 2 weeks, 1 week, 3 days, or today. The setting stays in sync between Mac and iPhone.
- **Mac Sync** — pair your iPhone with your Mac over Bonjour on your local network. Encrypted Mac Screen Time snapshots, retention, device names, and device colours sync to the iPhone; everything decrypts only on your devices.
- **iPhone app** — Usage, Mac Sync, and Settings tabs; the synced Mac dashboard works without a paid developer account, and paid Family Controls builds add iPhone-local Screen Time, a report extension, and a threshold monitor.
- **Automation** — Apple Shortcuts and Siri intents, a command-line tool, a local HTTP API, and an MCP server for checking totals, thresholds, devices, apps, and websites.
- **Private by design** — reads only the two macOS Screen Time folders you grant, serves its HTTP API on loopback, and never uploads usage.

## Screenshots

### macOS

| | Today | Week (W51) | Month (December) | Mac Sync | Settings |
| --- | --- | --- | --- | --- | --- |
| Light | <img src="docs/screenshots/macos-light-today.png" width="170" alt="macOS Today view in light mode"> | <img src="docs/screenshots/macos-light-week-w51.png" width="170" alt="macOS Week 51 view in light mode"> | <img src="docs/screenshots/macos-light-month-december.png" width="170" alt="macOS December month view in light mode"> | <img src="docs/screenshots/macos-light-mac-sync.png" width="170" alt="macOS Mac Sync tab in light mode"> | <img src="docs/screenshots/macos-light-settings.png" width="170" alt="macOS Settings tab in light mode"> |
| Dark | <img src="docs/screenshots/macos-dark-today.png" width="170" alt="macOS Today view in dark mode"> | <img src="docs/screenshots/macos-dark-week-w51.png" width="170" alt="macOS Week 51 view in dark mode"> | <img src="docs/screenshots/macos-dark-month-december.png" width="170" alt="macOS December month view in dark mode"> | <img src="docs/screenshots/macos-dark-mac-sync.png" width="170" alt="macOS Mac Sync tab in dark mode"> | <img src="docs/screenshots/macos-dark-settings.png" width="170" alt="macOS Settings tab in dark mode"> |

### iPhone

| | Light | Dark |
| --- | --- | --- |
| Today | <img src="docs/screenshots/ios-light-today.png" width="240" alt="Today view in light mode"> | <img src="docs/screenshots/ios-dark-today.png" width="240" alt="Today view in dark mode"> |
| Week (W51) | <img src="docs/screenshots/ios-light-week-w51.png" width="240" alt="Week 51 view in light mode"> | <img src="docs/screenshots/ios-dark-week-w51.png" width="240" alt="Week 51 view in dark mode"> |
| Month (December) | <img src="docs/screenshots/ios-light-month-december.png" width="240" alt="December month view in light mode"> | <img src="docs/screenshots/ios-dark-month-december.png" width="240" alt="December month view in dark mode"> |
| Mac Sync tab | <img src="docs/screenshots/ios-light-mac-sync.png" width="240" alt="Mac Sync tab in light mode"> | <img src="docs/screenshots/ios-dark-mac-sync.png" width="240" alt="Mac Sync tab in dark mode"> |
| Settings tab | <img src="docs/screenshots/ios-light-settings.png" width="240" alt="Settings tab in light mode"> | <img src="docs/screenshots/ios-dark-settings.png" width="240" alt="Settings tab in dark mode"> |

Screenshots use synthetic demo data (`Work Mac` and `Home iPhone`) captured on macOS and iPhone.

## Installation

### macOS

1. Download `libre-screen-time-macos-arm64.zip` from the [latest release](https://github.com/bevry-vibes/libre-screen-time/releases/latest), unzip it, and move **Libre Screen Time.app** to Applications. If macOS blocks the ad-hoc signed build, allow it under System Settings > Privacy & Security.
2. Open **Libre Screen Time** from Applications or the menu bar.
3. Grant the two Screen Time folders to **Libre Screen Time.app** under System Settings > Privacy & Security > Files & Folders:
   - `~/Library/Biome`
   - `~/Library/Application Support/Knowledge`

   The app's **Open Files & Folders** button opens the right pane. If the app is not listed, choose **+** below the list, pick **Choose App…**, paste the app path from **Copy App Path**, and select **Libre Screen Time.app**. Then open the info button beside the app, choose **+**, and add each folder. Do not grant Full Disk Access or access to a terminal.
4. The report fills automatically once both folders are granted.

### iPhone

The iPhone app is installed by sideloading with Xcode (a free Apple ID works for the app shell, Mac Sync, and synced data; iPhone-local Screen Time needs a paid Family Controls team). See [docs/ios.md](docs/ios.md) for pairing, trusted developer setup, and build options. The app is not distributed through the App Store or TestFlight.

### Automation

The installed Mac app includes the `libre-screen-time` command-line tool, a local HTTP API, an MCP server, and Shortcuts/Siri intents. See **Implementation** for references.

## Implementation

Libre Screen Time is a native Swift app and library. The implementation, data sources, sync protocol, permission details, CLI/HTTP/MCP/Shortcuts reference, build modes, scripts, tests, and maintenance decisions live in [DESIGN.md](DESIGN.md) and the guides in [docs/](docs/).

## Credits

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
