# xcode-tools

A command line tool that lets agents (and scripts) reach what Xcode shows only in its windows: the Apple account and its teams, the Organizer's apps with their crashes, hangs, slow launches and disk writes, archives, provisioning profiles, signing certificates, devices, simulators and build folders.

**It is not a replacement for `xcodebuild`**, and it does not try to do what `xcodebuild`, `xcrun simctl` or `xcrun devicectl` already do. It does not build, test, archive, sign or upload. It covers the other part: things you would otherwise open Xcode and click for, which an agent cannot do. Where Apple already has a command (`simctl`, `devicectl`, `security`), `xcode-tools` only calls it and gives the answer in one consistent shape.

It reads the files and preferences Xcode keeps on this Mac, and asks Xcode to download in the background. It never reads your Apple password or Xcode's tokens. You sign in once under Xcode → Settings → Accounts; there is no key or token to set up.

## Install

With Homebrew (this repository is its own tap):

```sh
brew tap ezefranca/xcode-tools https://github.com/ezefranca/xcode-tools
brew trust ezefranca/xcode-tools   # Homebrew asks this once for a tap that is not its own
brew install xcode-tools
```

Without Homebrew:

```sh
make install                      # to /usr/local/bin
make install PREFIX=$HOME/.local  # somewhere else
```

As a Swift package, to read the same data from your own code:

```swift
.package(url: "https://github.com/ezefranca/xcode-tools.git", from: "0.1.0")
// then depend on the product "XcodeToolsCore"
```

Needs macOS 14 or later and Xcode 16 or later.

## For agents

`skills/xcode-tools/SKILL.md` is a skill for Claude Code: when to use the tool, which commands answer which question, and what it cannot do.

```sh
make install-skill        # copies it to ~/.claude/skills/xcode-tools
xcode-tools skill         # prints it, from a Homebrew install too
```

Every command takes `--json`. Exit codes: 0 done, 1 could not (no account, no such app), 2 wrong arguments.

## Commands

`<app>` is a bundle id or part of the app's name.

| Command | What it gives | Instead of |
|---|---|---|
| `status` | Xcode, its account and what is on this Mac | |
| `account` | Apple accounts in Xcode; exits 1 when there is none | Settings → Accounts |
| `teams` | Teams of those accounts | Settings → Accounts |
| `login` | Opens Xcode and says where to sign in | |
| `apps` | The account's apps Xcode has listed | Organizer's sidebar |
| `sync <app…>` | Asks Xcode, hidden, to download these apps' crashes | Clicking each app in the Organizer |
| `crashes <app>` | Every crash with its device count and logs on disk | Organizer → Crashes |
| `logs <app> [crash id]` | Paths of the crash logs; `--print` shows the newest | Show in Finder |
| `hangs`, `launches`, `disk-writes <app>` | What Xcode downloaded of each | Organizer → Hangs, Launches, Disk Writes |
| `link <app>` | The Organizer link for an app | Share button |
| `archives` | Archives with version, build and dSYMs | Organizer → Archives |
| `profiles` | Provisioning profiles; `--expired`, `--app <bundle id>` | Download Manual Profiles |
| `identities` | Code-signing certificates in the keychain | Manage Certificates |
| `devices` | Devices Xcode knows | Devices and Simulators |
| `simulators` | Simulators; `--booted` | Devices and Simulators |
| `device-logs` | Crash logs Xcode copied from devices | Open Recent Logs |
| `xcodes` | Copies of Xcode installed, and the selected one | |
| `runtimes` | Simulator runtimes installed | Settings → Components |
| `derived-data` | Build folders per project; `--sizes` | Settings → Locations |

`sync` takes `--all` for every app (skipping those asked in the last 6 hours unless `--force`), `--wait <seconds>` for the time Xcode gets per app (default 8) and `--dry-run` to print the links without opening them.

## How it works

- **Account:** Xcode's preferences list its accounts (`DVTDeveloperAccountManagerAppleIDLists`) and teams (`IDEProvisioningTeamByIdentifier`).
- **Organizer:** Xcode keeps one folder per app under `~/Library/Developer/Xcode/Products`. `sync` opens `xcode://organizer/crashes/listPoints?adamId=…&platformId=iOS&bundleId=…` with `open -g -j`, so Xcode stays hidden, and Xcode downloads into that folder with its own account. An Xcode that `sync` had to start is quit afterwards, if it is still hidden.
- **Signing:** profiles are read from `~/Library/Developer/Xcode/UserData/Provisioning Profiles` and `~/Library/MobileDevice/Provisioning Profiles`; certificates through `security find-identity`.
- **Devices and simulators:** through `xcrun devicectl` and `xcrun simctl`.

## Limits

- Per app, Xcode downloads the crash list and the logs of the top crash only. Other crashes' logs download when you select them in the Organizer. A link for one crash exists in Xcode (`crashes/downloadPoint`), but its parameters are not worked out.
- Hangs, slow launches and disk writes are read, not refreshed: Xcode has no link that lists them.
- Energy, Feedback, Regressions and Metrics are not covered: Xcode keeps nothing of them on disk.
- `sync` does nothing without an account in Xcode, because Xcode would show a sign-in sheet.
- The Organizer link is not documented by Apple. It was found by testing against Xcode 26.6, and a link Xcode does not understand opens an alert that blocks Xcode until someone presses OK.

## Development

```sh
swift build
swift test
```

- `Sources/XcodeToolsCore` reads; `Sources/xcode-tools/main.swift` is the command.
- `Tests/XcodeToolsCoreTests` checks the reading against made-up files. `Tests/CommandTests` runs the built command against a made-up home folder (`XCODE_TOOLS_HOME`) and checks arguments, exit codes and JSON. Neither needs Xcode to be signed in. `sync` opening links in a real Xcode, and the commands that call `security`, `devicectl` and `simctl`, are only checked by hand.
- The version lives in `VERSION`, `XcodeToolsVersion.number`, the formula's tag and the top entry of `CHANGELOG.md`; a test fails if they disagree.
