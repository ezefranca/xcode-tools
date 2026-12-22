# Changelog

## 0.1.0 — 2026-12-22

- First version. It lets agents and scripts read what Xcode shows only in its windows; it is not a replacement for `xcodebuild`.
- Commands: `status`, `account`, `teams`, `login`, `apps`, `sync`, `crashes`, `logs`, `hangs`, `launches`, `disk-writes`, `link`, `archives`, `profiles`, `identities`, `devices`, `simulators`, `device-logs`, `xcodes`, `runtimes`, `derived-data`. Every command takes `--json`.
- Installs with Homebrew (the repository is its own tap) or `make install`; `XcodeToolsCore` is a library product for Swift packages.
- A skill for Claude Code in `skills/xcode-tools`; `xcode-tools skill` prints it.
