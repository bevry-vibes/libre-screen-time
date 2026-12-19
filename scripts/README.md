# scripts

| script | purpose |
| --- | --- |
| `build-cli.sh` | Build the `libre-screen-time` CLI into `build/`. |
| `build-macos.sh` | Build the macOS app, bundle the CLI helper, and sign with the stable identity. |
| `build-ios.sh` | Build the iOS app for the simulator, free-team sideload (Debug), or Family Controls (Release). Add `--install` to install on the connected iPhone. |
| `sign.sh` | Sign an app bundle with `BEVRY_SIGN_IDENTITY`, then the shared Bevry identity, then ad-hoc. |
| `install.sh` | Install the app, CLI, and login agent at `~/Applications`, `~/.local/bin`, and `~/Library/LaunchAgents`. |
| `uninstall.sh` | Remove the app, CLI, and login agent. Add `--purge` to remove preferences, caches, and logs. |
| `make-icon.swift` | Draw the 1024 pixel app icon. |
| `test.sh` | Run tests and all builds. |

## iOS signing

- `scripts/build-ios.sh --device` uses the Debug configuration and sideload entitlements. A free Personal Team can sign this build. It runs the app shell, HTTP API, and App Intents, but Screen Time data is unavailable without the Family Controls entitlement.
- `scripts/build-ios.sh --family-controls` uses the Release configuration with Family Controls entitlements. It needs a paid Apple Developer Program team with the Family Controls capability.
- The script finds the team from `DEVELOPMENT_TEAM` or the OU field of the Apple Development certificate.
- Add `--install` to install and launch on the connected iPhone. Set `DEVICE_ID` to choose a device.
