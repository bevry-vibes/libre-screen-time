# CLI

The `libre-screen-time` CLI reads Screen Time on macOS. It uses the same core engine as the app, the HTTP API, the MCP server, and the App Intents.

## install

Run `scripts/install.sh` to install the CLI at `~/.local/bin/libre-screen-time`. For a one-off run, use `build/libre-screen-time` or `.build/release/libre-screen-time`.

## data source

By default, the CLI uses the running app API at `http://127.0.0.1:47129`. The app bundle holds the folder grants, so the terminal needs no file access.

If the app is not running, the CLI reads local files directly and uses the file access of its parent process. To force a direct read, pass `--direct`.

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

## client options

| option | meaning |
| --- | --- |
| `--server <url>` | App API URL. Default `http://127.0.0.1:47129`. The `LIBRE_SCREEN_TIME_API` environment variable is also accepted. |
| `--token <token>` | Bearer token. Defaults to `LIBRE_SCREEN_TIME_TOKEN`. |
| `--direct` | Read local files directly and skip the app API. |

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
| `snapshot` | Write a cached usage snapshot from local files. Default path: `~/Library/Application Support/LibreScreenTime/snapshot.json`. Use `--out <path>` to change it. |
| `serve` | Run a standalone HTTP API server from this process. Options: `--host` (default `127.0.0.1`), `--port` (default 47129), `--token`. The token also reads from `LIBRE_SCREEN_TIME_TOKEN`. |
| `mcp` | Run the MCP server over standard input and output. It proxies to the app API when the app runs. |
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
| 13 | Folder access is required. |
| 64 | Invalid command-line usage. |

## examples

```sh
libre-screen-time today
libre-screen-time today --json
libre-screen-time today --device "My iPhone"
libre-screen-time today --app Safari
libre-screen-time today --website https://github.com/org/repo
libre-screen-time check --over 2h
libre-screen-time check --minutes 90 --app com.apple.Safari --website github.com
libre-screen-time check --date 2026-12-18 --hours 2 --no-synced --exit-code
libre-screen-time apps --date yesterday
libre-screen-time websites --date 2026-12-18
libre-screen-time devices
libre-screen-time status
libre-screen-time serve --port 47129
libre-screen-time mcp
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
