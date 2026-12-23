<p align="center">
  <img src="assets/logo.svg" width="96" height="96" alt="xcode-tools logo">
</p>

<h1 align="center">xcode-tools</h1>

<p align="center">
  Lets agents and scripts reach what Xcode shows only in its windows.
</p>

<p align="center">
  <a href="https://github.com/ezefranca/xcode-tools/actions/workflows/ci.yml"><img src="https://github.com/ezefranca/xcode-tools/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
  <a href="https://github.com/ezefranca/xcode-tools/tags"><img src="https://img.shields.io/github/v/tag/ezefranca/xcode-tools?label=version" alt="Latest version"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-blue" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6">
  <img src="https://img.shields.io/badge/install-Homebrew-yellow" alt="Installs with Homebrew">
</p>

---

<p align="center">
  <img src="assets/demo.gif" width="862" alt="xcode-tools listing the Organizer's apps, the crashes and hangs of one app, a crash log, expired profiles and a sync link as JSON">
</p>

<p align="center"><sub>Drawn from the command's real output on made-up data: the apps, crashes and profiles in it are not real.</sub></p>

## What it is, and what it is not

`xcode-tools` gives an agent the things a person would open Xcode and click for: the Apple account and its teams, the Organizer's apps with their crashes, hangs, slow launches and disk writes, archives, provisioning profiles, signing certificates, devices, simulators and build folders.

> [!IMPORTANT]
> **It is not a replacement for `xcodebuild`.** It does not build, test, archive, sign or upload, and it does not try to do what `xcodebuild`, `xcrun simctl` or `xcrun devicectl` already do. Where Apple already has a command, `xcode-tools` only calls it and gives the answer in one consistent shape.

- **No key, no token.** You sign in once under Xcode → Settings → Accounts. The tool never reads your Apple password or Xcode's tokens.
- **Reads, mostly.** It reads the files and preferences Xcode keeps on this Mac. Only `sync` and `login` talk to Xcode.
- **Background.** `sync` asks Xcode to download crashes while it stays hidden.
- **Made for agents.** Every command takes `--json`, and exit codes say what happened.

## Install

**Homebrew** (this repository is its own tap):

```sh
brew tap ezefranca/xcode-tools https://github.com/ezefranca/xcode-tools
brew trust ezefranca/xcode-tools   # Homebrew asks this once for a tap that is not its own
brew install xcode-tools
```

**From source:**

```sh
make install                      # to /usr/local/bin
make install PREFIX=$HOME/.local  # somewhere else
```

**As a Swift package**, to read the same data from your own code:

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

| Exit code | Meaning |
|---|---|
| 0 | Done |
| 1 | Could not: no account, no such app, nothing on disk |
| 2 | Wrong arguments |

## Commands

`<app>` is a bundle id or part of the app's name. Every command takes `--json`.

### Account

| Command | What it gives | Instead of |
|---|---|---|
| `status` | Xcode, its account and what is on this Mac | |
| `account` | Apple accounts in Xcode; exits 1 when there is none | Settings → Accounts |
| `teams` | Teams of those accounts | Settings → Accounts |
| `login` | Opens Xcode and says where to sign in | |

### Organizer

| Command | What it gives | Instead of |
|---|---|---|
| `apps` | The account's apps Xcode has listed | Organizer's sidebar |
| `sync <app…>` | Asks Xcode, hidden, to download these apps' crashes | Clicking each app in the Organizer |
| `crashes <app>` | Every crash with its device count and logs on disk | Organizer → Crashes |
| `logs <app> [crash id]` | Paths of the crash logs; `--print` shows the newest | Show in Finder |
| `hangs <app>` | Hangs Xcode downloaded | Organizer → Hangs |
| `launches <app>` | Slow launches Xcode downloaded | Organizer → Launches |
| `disk-writes <app>` | Disk writes Xcode downloaded | Organizer → Disk Writes |
| `link <app>` | The Organizer link for an app | Share button |
| `archives` | Archives with version, build and dSYMs | Organizer → Archives |

`sync` takes `--all` for every app (skipping those asked in the last 6 hours unless `--force`), `--wait <seconds>` for the time Xcode gets per app (default 8) and `--dry-run` to print the links without opening them.

### Signing

| Command | What it gives | Instead of |
|---|---|---|
| `profiles` | Provisioning profiles; `--expired`, `--app <bundle id>` | Download Manual Profiles |
| `identities` | Code-signing certificates in the keychain | Manage Certificates |

### Devices and this Mac

| Command | What it gives | Instead of |
|---|---|---|
| `devices` | Devices Xcode knows | Devices and Simulators |
| `simulators` | Simulators; `--booted` | Devices and Simulators |
| `device-logs` | Crash logs Xcode copied from devices | Open Recent Logs |
| `xcodes` | Copies of Xcode installed, and the selected one | |
| `runtimes` | Simulator runtimes installed | Settings → Components |
| `derived-data` | Build folders per project; `--sizes` | Settings → Locations |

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
make demo      # draws assets/demo.gif again, from the command's output on made-up data
```

- `Sources/XcodeToolsCore` reads; `Sources/xcode-tools/main.swift` is the command.
- `Tests/XcodeToolsCoreTests` checks the reading against made-up files. `Tests/CommandTests` runs the built command against a made-up home folder (`XCODE_TOOLS_HOME`) and checks arguments, exit codes and JSON. Neither needs Xcode to be signed in, so both run in GitHub Actions on every push.
- `sync` opening links in a real Xcode, and the commands that call `security`, `devicectl` and `simctl`, are only checked by hand.
- The version lives in `VERSION`, `XcodeToolsVersion.number`, the formula's tag and the top entry of `CHANGELOG.md`; a test fails if they disagree.

## The family

Tools of the same shape, one for each thing Xcode keeps behind its windows: a native binary, `--json` on every command, and a skill for agents.

- [xcode-frameworks](https://github.com/ezefranca/xcode-frameworks) reads and sets how an Xcode project links and embeds its frameworks.
- [xcode-permissions](https://github.com/ezefranca/xcode-permissions) reads, checks and sets the permissions an Xcode project declares.
- [xcode-instruments](https://github.com/ezefranca/xcode-instruments) records Instruments traces and reads them as numbers.
- [xcode-tests](https://github.com/ezefranca/xcode-tests) says which tests run, turns code coverage on and off, and reads what a run measured.
- [xcode-assets](https://github.com/ezefranca/xcode-assets) finds the assets of an Xcode project that nothing uses, and eight other asset problems.
