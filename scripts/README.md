# scripts

| script | purpose |
| --- | --- |
| `build-cli.sh` | Build the `libre-screen-time` CLI into `build/`. |
| `build-macos.sh` | Build the macOS app, embed the CLI helper and the macos-tcc login agent, sign with the stable identity, and remove the duplicate Xcode product bundle. Requires a sibling `../macos-tcc` clone or `MACOS_TCC_DIR`. |
| `build-ios.sh` | Build the iOS app for the simulator, free-team sideload (Debug), or Family Controls (Release). Add `--install` to install on the connected iPhone. |
| `install.sh` | Install the app and CLI at `~/Applications` and `~/.local/bin`, register the embedded login agent through `MacosTCC.LoginAgent`, reset stale app-data TCC entries, then remove the staging app bundle so launchers only see the installed app. Options: `--build`, `--no-server`, `--no-open`. |
| `uninstall.sh` | Unregister the login agent through `MacosTCC.LoginAgent` and remove the app, CLI, and any legacy user LaunchAgent. Add `--purge` to remove preferences, caches, and logs. |
| `make-icon.swift` | Draw the 1024 pixel app icon. |
| `test.sh` | Run tests and all builds, then remove the staging macOS app bundle. |

## macos-tcc

macOS packaging, signing, TCC resets, and the embedded login agent use the sibling clone at `../macos-tcc` by default; set `MACOS_TCC_DIR` to point elsewhere. The shared login agent, signing, TCC, and packaging rules live in [macos-tcc](https://github.com/bevry-vibes/macos-tcc); do not add project-local copies.

## iOS signing

- `scripts/build-ios.sh --device` uses the Debug configuration and sideload entitlements. A free Personal Team can sign this build. It runs the app shell, Mac Sync, HTTP API, App Intents, and synced Mac data, but iPhone-local Screen Time data is unavailable without the Family Controls entitlement.
- `scripts/build-ios.sh --family-controls` uses the Release configuration with Family Controls entitlements. It needs a paid Apple Developer Program team with the Family Controls capability.
- The script finds the team from `DEVELOPMENT_TEAM` or the OU field of the Apple Development certificate.
- Add `--install` to install and launch on the connected iPhone. Set `DEVICE_ID` to choose a device.
