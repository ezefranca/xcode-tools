# xcode-tools

What Xcode shows only in its windows, from the terminal: the Apple account and its teams, the Organizer's apps, crashes, hangs, slow launches, disk writes and archives, provisioning profiles, signing certificates and devices.

It reads the files and preferences Xcode keeps on this Mac, and asks Xcode to download in the background. It never reads your Apple password or Xcode's tokens. You sign in once under Xcode → Settings → Accounts; there is no key or token to set up.

## Install

```sh
swift build -c release
cp "$(swift build -c release --show-bin-path)/xcode-tools" /usr/local/bin/
```

Needs macOS 14 or later and Xcode.

## Commands

Every command takes `--json`. `<app>` is a bundle id or part of the app's name.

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

`sync` takes `--all` for every app (skipping those asked in the last 6 hours unless `--force`) and `--wait <seconds>` for the time Xcode gets per app (default 8).

## How it works

- **Account:** Xcode's preferences list its accounts (`DVTDeveloperAccountManagerAppleIDLists`) and teams (`IDEProvisioningTeamByIdentifier`).
- **Organizer:** Xcode keeps one folder per app under `~/Library/Developer/Xcode/Products`. `sync` opens `xcode://organizer/crashes/listPoints?adamId=…&platformId=iOS&bundleId=…` with `open -g -j`, so Xcode stays hidden, and Xcode downloads into that folder with its own account. An Xcode that `sync` had to start is quit afterwards, if it is still hidden.
- **Signing:** profiles are read from `~/Library/Developer/Xcode/UserData/Provisioning Profiles` and `~/Library/MobileDevice/Provisioning Profiles`; certificates through `security find-identity`.
- **Devices:** through `xcrun devicectl`.

## Limits

- Per app, Xcode downloads the crash list and the logs of the top crash only. Other crashes' logs download when you select them in the Organizer.
- Hangs, slow launches and disk writes are read, not refreshed: Xcode has no link that lists them.
- `sync` does nothing without an account in Xcode, because Xcode would show a sign-in sheet.
- The Organizer link is not documented by Apple. It was found by testing against Xcode 26.6.

## Development

```sh
swift build
swift test
```

`Sources/XcodeToolsCore` reads; `Sources/xcode-tools/main.swift` is the command. The version lives in `VERSION`, `XcodeToolsVersion.number` and the top entry of `CHANGELOG.md`; a test fails if they disagree.
