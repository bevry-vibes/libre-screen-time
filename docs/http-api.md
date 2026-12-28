# HTTP API

The HTTP API exposes Screen Time over HTTP on the local machine.

- Default binding: `127.0.0.1:47129`.
- Runs in the macOS app process. The app holds the folder grants for Screen Time data. The embedded login agent from macos-tcc opens the app with `open -g`.
- Default auth: none on loopback.
- Optional auth: set a token in the app's Automation section, or use `--token` / `LIBRE_SCREEN_TIME_TOKEN` with `libre-screen-time serve`. Every route except `GET /health` and CORS `OPTIONS` preflight then requires `Authorization: Bearer <token>`.
- Response encoding: JSON unless `format=text`.

Change the port or token in the app's Automation section. `libre-screen-time serve` runs a standalone server from a terminal process; that process uses the file access of its parent. The iOS app can run the same server while the app is open. The iOS server binds all local interfaces and shows a local network permission prompt.

## iPhone sync server

The Mac app also runs a separate local-network listener on port 47130 when **Sync with iPhone** is on. It advertises `_libre-screen-time._tcp` over Bonjour and serves only encrypted sync routes:

| method | path | purpose |
| --- | --- | --- |
| GET | `/v1/sync/info` | Protocol version, Mac X25519 public key, and pairing availability. No user data. |
| POST | `/v1/sync/pair` | Pair an iPhone with a single-use 6-digit code. Authenticated with HMAC-SHA256. |
| POST | `/v1/sync/pull` | Pull an encrypted Screen Time snapshot (AES-GCM, X25519 shared key, replay check). |

All Screen Time content is end-to-end encrypted. The sync listener rejects other paths. Do not expose port 47130 to the internet. See [ios.md](ios.md) for the protocol details.

## routes

| method | path | purpose |
| --- | --- | --- |
| GET | `/health` | Liveness check. Returns status, name, version, and time. |
| GET | `/v1/usage` | Usage report for a date or range. |
| GET | `/v1/usage/today` | Same as `/v1/usage` with the default date `today`. |
| GET | `/v1/apps` | Application usage items for the range. |
| GET | `/v1/websites` | Website usage items for the range. |
| GET | `/v1/devices` | Devices with Screen Time data. |
| GET | `/v1/status` | Source availability and readability. |
| GET | `/v1/suggestions` | Devices, applications, and websites for pickers. |
| GET | `/v1/check` | Threshold check with query parameters. |
| POST | `/v1/check` | Threshold check with a JSON body. |
| POST | `/mcp` | MCP JSON-RPC endpoint. |

## query parameters

| parameter | meaning |
| --- | --- |
| `date` | `today`, `yesterday`, or `YYYY-MM-DD`. Defaults to `today`. |
| `start`, `end` | ISO 8601 range bounds. Both are required when either is used. |
| `device` | Device id or name. Separate values with commas. |
| `app`, `application`, `applications` | Bundle identifiers or application names. Separate with commas. |
| `website`, `websites` | Domains, subdomains, or URLs. Separate with commas. |
| `include_synced`, `synced` | Set to `false` to exclude synced devices. Defaults to `true`. |
| `format` | `json` or `text`. Defaults to `json`. |

## threshold parameters

Use one of these forms:

| parameter | meaning |
| --- | --- |
| `threshold_minutes` or `minutes` | Limit in minutes. |
| `threshold_hours` or `hours` | Limit in hours. |
| `threshold_seconds` or `seconds` | Limit in seconds. |
| `threshold` or `over` | Duration text such as `2h`, `90m`, or `3600s`. |

For `POST /v1/check`, send a JSON object with `threshold_minutes`, `threshold_seconds`, or `threshold`. Add any filter fields: `date`, `start`, `end`, `device`, `devices`, `applications`, `websites`, and `include_synced`.

## response shape

A usage report contains:

```json
{
  "rangeStart": "2026-12-18T16:00:00Z",
  "rangeEnd": "2026-12-19T05:00:00Z",
  "generatedAt": "2026-12-19T05:00:01Z",
  "totalSeconds": 12042.5,
  "totalIsEstimate": false,
  "certainty": "exact",
  "applications": [
    { "identifier": "com.apple.Safari", "name": "Safari", "seconds": 6000, "isEstimate": false }
  ],
  "websites": [
    { "identifier": "github.com", "name": "github.com", "seconds": 1200, "isEstimate": false }
  ],
  "devices": [
    { "deviceID": "local", "deviceName": "My Mac", "platform": "macOS", "seconds": 6000, "isEstimate": false }
  ],
  "filters": { "devices": [], "applications": [], "websites": [], "includeSyncedDevices": true },
  "threshold": {
    "thresholdSeconds": 7200,
    "totalSeconds": 12042.5,
    "exceeded": true,
    "deltaSeconds": 4842.5,
    "certainty": "exact"
  },
  "sources": [],
  "notes": []
}
```

`threshold` is present when a threshold is supplied. `exceeded` is true only when `totalSeconds` is strictly greater than `thresholdSeconds`.

## status codes

| code | meaning |
| --- | --- |
| 200 | Success. |
| 202 | MCP notification accepted with no JSON-RPC response body. |
| 204 | CORS preflight response. |
| 400 | Invalid query or JSON body. |
| 401 | Missing or invalid bearer token. |
| 403 | Folder access is required, or iOS Screen Time data access is unavailable for this query. |
| 404 | Unknown route. |
| 413 | Request body is larger than 10 MB. |
| 503 | No data source or no snapshot is available. |
| 500 | Unexpected failure. |

## examples

```sh
curl 'http://127.0.0.1:47129/health'
curl 'http://127.0.0.1:47129/v1/usage?date=today'
curl 'http://127.0.0.1:47129/v1/usage?date=today&format=text'
curl 'http://127.0.0.1:47129/v1/usage?date=today&device=local&include_synced=false'
curl 'http://127.0.0.1:47129/v1/apps?date=yesterday'
curl 'http://127.0.0.1:47129/v1/websites?website=github.com'
curl 'http://127.0.0.1:47129/v1/check?threshold_minutes=120&applications=Safari'
curl -X POST 'http://127.0.0.1:47129/v1/check' -H 'Content-Type: application/json' \
  -d '{"threshold_minutes": 120, "applications": ["com.apple.Safari"], "include_synced": false}'
curl -X POST 'http://127.0.0.1:47129/mcp' -H 'Content-Type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
```
