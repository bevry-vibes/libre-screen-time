# AGENTS.md

This project conforms to Bevry's skills.
Reference their remote URLs only — do not pull their contents into this file.
When a referenced skill applies with your project's tweaks, the local `<name>.md` file at this repo root references the remote URL and lists the tweaks underneath;
this process is documented in the upstream repo's [local tweaks pattern](https://github.com/bevry-vibes/skills#local-tweaks-pattern).

- https://github.com/bevry-vibes/skills/blob/main/policy.md — **applies.** Bevry's AI policy, mandating which AIs are permitted
- https://github.com/bevry-vibes/skills/blob/main/license.md — **applies.** Use RPL-1.5 for agent-generated work and keep the README license segment
- https://github.com/bevry-vibes/skills/blob/main/secrets.md — **applies.** Secrets come only from documented locations; never probe for them, print them, or commit them
- https://github.com/bevry-vibes/skills/blob/main/author.md — **applies.** Authorship: system git identity, one fresh co-author or assisted-by trailer, and unsigned agent commits
- https://github.com/bevry-vibes/skills/blob/main/commits.md — **applies.** Conventional Commits, one logical change per commit, and the release flow
- https://github.com/bevry-vibes/skills/blob/main/conventions.md — **applies.** Bevry base config files, ASD-STE100 writing, no width wrapping, and splat naming
- https://github.com/bevry-vibes/skills/blob/main/plans.md — **applies.** Plans and transcript companions live in `.plans/`
- https://github.com/bevry-vibes/skills/blob/main/design.md — **applies.** Keep evergreen decisions in `DESIGN.md`
- https://github.com/bevry-vibes/skills/blob/main/build.md — **applies.** macOS app bundle, stable signing identity, LaunchAgent, and Full Disk Access rules
- https://github.com/bevry-vibes/skills/blob/main/automate.md — **applies.** Never grant a terminal or harness; grant only `Open Screen Time.app`
- https://github.com/bevry-vibes/skills/blob/main/emdash.md — **does not apply.** This project has no EmDash CMS.
- https://github.com/bevry-vibes/skills/blob/main/cloudflare.md — **does not apply.** This project has no Cloudflare deployment.
- https://github.com/bevry-vibes/skills/blob/main/python.md — **does not apply.** This project uses Swift and bash only.
- https://github.com/bevry-vibes/skills/blob/main/powershell.md — **does not apply.** This project has no PowerShell code.
- https://github.com/bevry-vibes/skills/blob/main/zig.md — **does not apply.** This project has no Zig code.
- https://github.com/bevry-vibes/skills/blob/main/zcode.md — **does not apply.** This project has no ZCode delegation.
- https://github.com/bevry-vibes/skills/blob/main/minimax.md — **does not apply.** This project uses no MiniMax model tweaks.

## project rules

- Write all app, CLI, library, and test code in pure Swift. Keep bash only for build, install, and uninstall scripts.
- Support only the latest iOS and macOS releases: iOS 27 and macOS 27. Do not add availability paths for older releases.
- Pin Swift to the latest version in `Package.swift` and CI.
- Keep the bundle identifiers and storage names stable:
  - macOS and iOS app: `com.bevry.open-screentime`
  - report extension: `com.bevry.open-screentime.report`
  - monitor extension: `com.bevry.open-screentime.monitor`
  - App Group: `group.com.bevry.open-screentime`
  - HTTP API LaunchAgent: `com.bevry.open-screentime.server`
  - default HTTP port: 47129
- Keep all usage data on the device. Do not add upload, telemetry, analytics, or accounts. The macOS HTTP server binds loopback by default.
- Never grant Full Disk Access to a terminal, Ghostty, or an agent host. Grant it only to `Open Screen Time.app`.
- Never commit real usage data, device names, snapshots, or logs. Tests use temporary synthetic fixtures only.
- Keep App Intents in `Sources/OpenScreenTimeCore/Intents`. Keep the `AppShortcutsProvider` in each app target, because a static package library drops the provider metadata.
- Run `xcodegen generate` after adding or removing files in an app target. Commit `OpenScreenTime.xcodeproj` with `project.yml`.
- Unset `LIBRARY_PATH`, `LDFLAGS`, and `CPPFLAGS` for iOS `xcodebuild` calls. The Dorothy environment sets macOS SDK library paths that break iOS links.
- Read `DESIGN.md` before changing a data source, a usage rule, or an iOS data access path.
- `docs/` is tracked. The base `.gitignore` ignores it, so the custom section re-includes it.
