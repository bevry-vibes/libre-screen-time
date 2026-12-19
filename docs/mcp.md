# MCP server

Libre Screen Time exposes a Model Context Protocol server in two modes:

- **HTTP:** `POST http://127.0.0.1:47129/mcp` while the app runs
- **stdio:** `libre-screen-time mcp`

The HTTP endpoint runs in the app process and uses the folder grants of `Libre Screen Time.app`. When the app runs, the stdio command proxies each message to the HTTP endpoint, so an MCP client that starts the CLI needs no terminal file access. If the app is not running, the CLI reads local files directly through its parent process.

The server speaks JSON-RPC 2.0. It supports `initialize`, `ping`, `tools/list`, and `tools/call`. It uses protocol version `2025-06-18`. Notifications receive no response.

## client configuration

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

If your MCP client supports HTTP, use `http://127.0.0.1:47129/mcp` directly. Add `Authorization: Bearer <token>` when a token is set in the app.

## tools

### `get_screen_time`

Get a Screen Time report for a date range.

Arguments:

- `date`: `today`, `yesterday`, or `YYYY-MM-DD`.
- `start`, `end`: ISO 8601 range bounds.
- `device`: device id or name. Comma-separated values are allowed.
- `applications`: array of bundle identifiers or application names.
- `websites`: array of domains or URLs.
- `include_synced`: boolean. Defaults to true.
- `format`: `json` or `text`.

Returns a usage report. The text content holds the JSON report. The `structuredContent` field holds the same object.

### `check_screen_time`

Check whether Screen Time today is strictly more than a limit.

Arguments:

- `threshold_minutes`, `threshold_seconds`, or `threshold` (duration text such as `2h`).
- The same filter arguments as `get_screen_time`.

Returns an object with `exceeded`, `threshold_seconds`, `total_seconds`, `delta_seconds`, `certainty`, and the full `report`.

### `list_apps`

List application usage for a date range. Accepts the filter arguments.

### `list_websites`

List website usage by domain for a date range. Accepts the filter arguments.

### `list_devices`

List devices with Screen Time data.

### `get_status`

Report data source availability and readability.

## example session

```sh
printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}' \
  '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
  '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"check_screen_time","arguments":{"threshold_minutes":120}}}' \
  | libre-screen-time mcp
```

## errors

Tool failures return `isError: true` with a text message. Unknown methods return JSON-RPC error `-32601`. Malformed JSON returns `-32700`.
