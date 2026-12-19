# Open Screen Time

Read macOS and iOS Screen Time, and expose it to a CLI, an MCP server, a local HTTP API, and Apple Shortcuts.

**Status:** early release 0.1.0. Tested on macOS 27.3 and built for iOS 27. The iOS app compiles but device verification and Apple entitlement approval are pending.

Open Screen Time is a pure Swift app and library. All data stays on your devices. It has no accounts, no telemetry, and no network upload.

## what it does

- Reads Screen Time on this Mac from the local Biome streams and the `knowledgeC.db` database.
- Reads application usage synced from other devices on the same Apple Account, such as your iPhone.
- Provides a menu-bar app and a dashboard on macOS.
- Provides an iOS app with a Screen Time report extension, a threshold monitor extension, and App Intents.
- Exposes usage through:
  - a CLI: `open-screentime`
  - an MCP server over standard input and output, and over HTTP at `POST /mcp`
  - a local HTTP API: `http://127.0.0.1:47129`
  - Apple Shortcuts intents for threshold checks, totals, and summaries

## quick start on macOS

1. Build and install the app, CLI, and HTTP API.

   ```sh
   scripts/install.sh --build
   ```

2. Grant Full Disk Access to `Open Screen Time.app` in System Settings > Privacy & Security > Full Disk Access.

   Do not grant Full Disk Access to a terminal or to an agent host. The app bundle needs the grant. The CLI inherits the grant of its parent process when you run it from a terminal.

3. Relaunch the app and verify the CLI.

   ```sh
   open-screentime status
   open-screentime today
   ```

4. Check the HTTP API.

   ```sh
   curl 'http://127.0.0.1:47129/v1/usage?date=today&format=text'
   ```

## Apple Shortcuts intents

Open Screen Time provides three App Intents for Shortcuts and Siri on macOS and iOS:

| intent | result | use |
| --- | --- | --- |
| Check Screen Time | boolean | Check whether Screen Time today is more than a time limit |
| Get Screen Time | integer minutes | Get the total for today in minutes |
| Get Screen Time Summary | text | Get a readable summary of today |

Each intent accepts these filters:

- **Time Limit** (Check only): a duration such as 2 hours or 90 minutes. The check is strictly greater than the limit.
- **Device**: one device, or empty for all devices.
- **Applications**: selected applications, or empty for all applications.
- **Websites**: selected websites or domains, or empty for no website filter.
- **Include Synced Devices**: include usage synced from other devices on the same Apple Account.

Example Shortcut:

1. Add **Check Screen Time** and set Time Limit to 2 hours.
2. Add an **If** action that tests the result.
3. If the result is true, turn on a Focus mode or show a notification.

On macOS, the intents read exact local data and synced device data. On iOS, the intents read exact data when Data Access is active. Without Data Access, the intents answer from the DeviceActivity threshold ladder. The threshold ladder is an estimate with a configurable step, 5 minutes by default. See [docs/shortcuts.md](docs/shortcuts.md) and [docs/ios.md](docs/ios.md).

## CLI

```sh
open-screentime today
open-screentime today --device "My iPhone"
open-screentime today --app com.apple.Safari --json
open-screentime today --website github.com
open-screentime check --over 2h
open-screentime check --minutes 90 --app Safari --exit-code
open-screentime apps --date yesterday
open-screentime websites --date 2026-12-18
open-screentime devices
open-screentime status
open-screentime snapshot
open-screentime serve --port 47129
open-screentime mcp
```

Read [docs/cli.md](docs/cli.md) for all commands and options.

## MCP server

Start the stdio server:

```sh
open-screentime mcp
```

Example MCP client configuration:

```json
{
  "mcpServers": {
    "open-screentime": {
      "command": "/Users/you/.local/bin/open-screentime",
      "args": ["mcp"]
    }
  }
}
```

Tools: `get_screen_time`, `check_screen_time`, `list_apps`, `list_websites`, `list_devices`, `get_status`.

The HTTP API also serves MCP at `POST /mcp`. Read [docs/mcp.md](docs/mcp.md).

## HTTP API

The HTTP API listens on `127.0.0.1:47129` by default. Use `--host` and `--port` to change the binding, and `--token` or `OPEN_SCREENTIME_TOKEN` to require a bearer token.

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

## permissions and limits

- **macOS:** The app reads `~/Library/Biome/streams/restricted` and `~/Library/Application Support/Knowledge/knowledgeC.db`. Both need Full Disk Access for `Open Screen Time.app`. The CLI reads the same files through the Full Disk Access grant of its parent app.
- **macOS synced devices:** Synced device application usage comes from the Biome `App.InFocus` remote streams. Website usage for synced devices is not available on macOS.
- **iOS Data Access:** Exact host-app usage data and filters need the Family Controls App and Website Usage capability and the `.approvedWithDataAccess` status. Apple limits customer installs to devices in the EU with an EU Apple Account. Development profiles can use it in other regions. See [docs/ios.md](docs/ios.md).
- **iOS without Data Access:** The report extension shows exact totals and breakdowns inside the app. The report extension cannot export values to the app. Shortcuts checks use the DeviceActivity threshold ladder estimate for all applications. Application and website filters return an error.
- **iOS simulator:** FamilyControls and DeviceActivity are not available on the simulator. Build and verify on a physical device.

Read [docs/permissions.md](docs/permissions.md) for setup steps and entitlement links.

## iOS app

The iOS app has these targets:

- `Open Screen Time`: SwiftUI app with the report, settings, threshold control, and optional local HTTP API.
- `OpenScreenTimeReport`: DeviceActivityReport extension that renders today's report inside the app.
- `OpenScreenTimeMonitor`: DeviceActivityMonitor extension that records threshold callbacks in the App Group.

Build the iOS app without signing:

```sh
scripts/build-ios.sh
scripts/build-ios.sh --device
```

Read [docs/ios.md](docs/ios.md) for signing, entitlements, and device install steps.

## development

- `swift test` runs the core test suite.
- `scripts/build-cli.sh` builds the CLI.
- `scripts/build-macos.sh` builds and signs the macOS app and helper CLI.
- `scripts/build-ios.sh` builds the iOS app and extensions.
- `scripts/install.sh` installs the app, CLI, and HTTP API LaunchAgent.
- `scripts/uninstall.sh` removes the app, CLI, and LaunchAgent. Add `--purge` to remove caches and logs.

Layout:

- `Sources/OpenScreenTimeCore`: models, query engine, macOS data providers, snapshot store, HTTP router and server, MCP handler, App Intents.
- `Sources/OpenScreenTimeCLI`: the `open-screentime` command-line tool.
- `Apps/MacOS`: macOS menu-bar app and dashboard.
- `Apps/IOS`: iOS app, report extension, and monitor extension.
- `Apps/Shared/ThresholdLadder.swift`: shared threshold ladder code for the app and monitor extension.
- `project.yml`: XcodeGen project definition. Run `xcodegen generate` after adding files.
- `DESIGN.md`: architecture, data source facts, decisions, and open items.
- `docs/`: CLI, MCP, HTTP API, Shortcuts, permissions, and iOS guides.

Read [DESIGN.md](DESIGN.md) before changing a data source or a usage rule.

## prior art

Open Screen Time builds on local findings and open work from these projects:

- Dorothy's `screentime` command for `knowledgeC.db` queries.
- [arraypress/swift-app-usage](https://github.com/arraypress/swift-app-usage) for the documented macOS 27 Biome SEGB and ScreenTime.AppUsage layout.
- [Siddhu7007/screen-time-api-agent-skill](https://github.com/Siddhu7007/screen-time-api-agent-skill) for the Screen Time API evidence baseline.
- [tomoyanakano/screentime-mcp-server](https://github.com/tomoyanakano/screentime-mcp-server), [adityapidaparti/tempo-cli](https://github.com/adityapidaparti/tempo-cli), and [0Itsuki0/SwiftUI_DeviceActivityReportDemo](https://github.com/0Itsuki0/SwiftUI_DeviceActivityReportDemo) for prior work on MCP, merged local sources, and report extensions.

Open Screen Time is not affiliated with Apple. Screen Time, Family Controls, DeviceActivity, and Shortcuts are Apple technologies.

<!-- LICENSE/ -->

## License

Unless stated otherwise all works are:

- Copyright &copy; [Benjamin Lupton](https://balupton.com)

and licensed under:

- [Reciprocal Public License 1.5](http://spdx.org/licenses/RPL-1.5.html)

<!-- /LICENSE -->
