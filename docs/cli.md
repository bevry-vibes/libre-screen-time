# CLI

The `open-screentime` CLI reads Screen Time on macOS. It uses the same core engine as the app, the HTTP API, the MCP server, and the App Intents.

## install

Run `scripts/install.sh` to install the CLI at `~/.local/bin/open-screentime`. For a one-off run, use `build/open-screentime` or `.build/release/open-screentime`.

The CLI inherits the Full Disk Access grant of the app that starts it. When you run it from a terminal, grant Full Disk Access to that terminal app. The app bundle and LaunchAgent carry their own grant for `Open Screen Time.app`.

## general options

| option | meaning |
| --- | --- |
| `--date <today\|yesterday\|YYYY-MM-DD>` | Select a local calendar day. Defaults to today. |
| `--start <timestamp> --end <timestamp>` | Select an explicit range. Accepts ISO 8601 or `YYYY-MM-DD`. Both are required. |
| `--device <id or name>` | Filter by device. Repeat the option or separate values with commas. |
| `--app <bundle id or name>` | Filter by application. Repeat or separate with commas. |
| `--website <domain or URL>` | Filter by website. Repeat or separate with commas. |
| `--no-synced` | Exclude synced devices. |
| `--json` | Print JSON. |
| `--text` | Print text. This is the default. |

## commands

| command | purpose |
| --- | --- |
| `today` | Show today's Screen Time report. |
| `query` | Show a report for `--date`, `--start`, and `--end`. |
| `check` | Check whether Screen Time is strictly more than a limit. |
| `apps` | List application usage for the range. |
| `websites` | List website usage by domain for the range. |
| `devices` | List devices with data. |
| `status` | Show data source availability and readability. |
| `snapshot` | Write a cached usage snapshot. Default path: `~/Library/Application Support/OpenScreenTime/snapshot.json`. Use `--out <path>` to change it. |
| `serve` | Run the HTTP API server. Options: `--host` (default `127.0.0.1`), `--port` (default 47129), `--token`. The token also reads from `OPEN_SCREENTIME_TOKEN`. |
| `mcp` | Run the MCP server over standard input and output. |
| `version` | Print the version. |
| `help` | Print the help text. |

## check options

| option | meaning |
| --- | --- |
| `--over <2h\|90m\|3600s\|1h30m>` | Set the limit as duration text. A plain number is minutes. |
| `--minutes <n>`, `--hours <n>`, `--seconds <n>` | Set the limit in a fixed unit. |
| `--exit-code` | Exit 0 when Screen Time is more than the limit. Exit 1 when it is not. |

## exit codes

| code | meaning |
| --- | --- |
| 0 | Success. For `check --exit-code`, the limit was exceeded. |
| 1 | `check --exit-code` found that the limit was not exceeded, or an unexpected error occurred. |
| 2 | Invalid query, such as an invalid date or timestamp. |
| 13 | Full Disk Access is required. |
| 64 | Invalid command-line usage. |

## examples

```sh
open-screentime today
open-screentime today --json
open-screentime today --device "My iPhone"
open-screentime today --app Safari
open-screentime today --website https://github.com/org/repo
open-screentime check --over 2h
open-screentime check --minutes 90 --app com.apple.Safari --website github.com
open-screentime check --date 2026-12-18 --hours 2 --no-synced --exit-code
open-screentime apps --date yesterday
open-screentime websites --date 2026-12-18
open-screentime devices
open-screentime status
open-screentime snapshot --date today
open-screentime serve --port 47129
open-screentime mcp
```

## text report format

The text report contains:

- the range in UTC ISO 8601;
- the total duration and an estimate marker when applicable;
- the threshold result for `check`;
- active filters;
- per-device totals;
- the top 20 applications and top 20 websites;
- source states and record counts;
- notes about filters, synced devices, and estimates.
