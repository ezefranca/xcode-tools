---
name: xcode-tools
description: Read what Xcode shows only in its windows, with the `xcode-tools` command - the Apple account and teams signed in to Xcode, the App Store apps in the Organizer with their crashes, crash logs, hangs, slow launches and disk writes, archives, provisioning profiles, signing certificates, devices, simulators, installed Xcodes and build folders. Use when a task needs App Store crash data for an iOS app, needs to know whether Xcode is signed in, which profile or certificate covers a bundle id, or which devices and simulators exist. Not for building, testing or archiving; use xcodebuild for that.
---

# xcode-tools

`xcode-tools` reads the files and preferences Xcode keeps on this Mac, and can ask Xcode to download crash data in the background. It exists so an agent does not have to open Xcode's windows or ask the person to click through them.

It does not build, test, archive, sign or upload. Use `xcodebuild`, `xcrun simctl` and `xcrun devicectl` for those.

## Before anything else

```sh
xcode-tools status          # Xcode, account, and how much is on this Mac
xcode-tools account         # exits 1 when Xcode has no Apple account
```

If `xcode-tools` is not found, install it:

```sh
brew tap ezefranca/xcode-tools https://github.com/ezefranca/xcode-tools
brew trust ezefranca/xcode-tools   # Homebrew asks this once for a tap that is not its own
brew install xcode-tools
```

If there is no account, stop and tell the person to sign in under Xcode → Settings → Accounts (`xcode-tools login` opens Xcode). Signing in is theirs to do: never type an Apple password. Without an account the Organizer commands only show what was downloaded earlier.

## Rules

- Pass `--json` and parse it. The tables are for people and cut long values.
- `<app>` is a bundle id, or part of the app's name when only one app matches. Get exact ids from `xcode-tools apps --json`.
- Every command only reads, except `sync` and `login`, which talk to Xcode.
- `sync` changes what the person's Organizer window shows, about 8 seconds per app. Sync the apps the task needs. Use `--all` only when asked for every app.
- Do not open `xcode://` links yourself other than through `sync`. A link Xcode does not understand opens an alert that blocks Xcode until someone presses OK.
- Crash logs and device logs can hold user and device details. Quote the frames needed; do not paste whole logs elsewhere.

## Crashes of an App Store app

```sh
xcode-tools apps --json                      # find the app
xcode-tools sync com.example.game            # ask Xcode for the current crash list; needs an account
xcode-tools crashes com.example.game --json  # every crash: id, name, devices, logs on disk
xcode-tools logs com.example.game --json     # paths of the downloaded .crash files
xcode-tools logs com.example.game <crash id> --print   # the newest log of one crash
```

- `devices` is how many devices hit the crash in the list's time period (a year by default); `devicesLastDay` in its last 24 hours.
- Xcode downloads logs only for the top crash of each app. A crash with `"logs": 0` has a name and a count but no stack. To get its logs, ask the person to select it once in Xcode → Window → Organizer → Crashes, then run `logs` again.
- `sync` asks for every app you name; `sync --all` skips apps asked in the last 6 hours unless `--force`. `sync --dry-run` prints the links and opens nothing.
- An Xcode that `sync` had to start is quit again. One the person had open is left alone.

## Hangs, slow launches, disk writes

```sh
xcode-tools hangs com.example.game --json
xcode-tools launches com.example.game --json
xcode-tools disk-writes com.example.game --json
```

`share` is the largest share of that kind in any one version; `logPaths` are JSON reports with the sampled stacks. These are read, not refreshed: they are as new as the last time the person opened that page of the Organizer. An empty list means Xcode has not downloaded any, not that the app has none.

## Signing

```sh
xcode-tools teams --json
xcode-tools profiles --app com.example.game --json   # the app's profiles and wildcards that cover it
xcode-tools profiles --expired --json
xcode-tools identities --json                        # "problem" is empty for a usable certificate
```

To explain a signing failure, compare the profile's `teamId`, `kind` and `expires` with the usable identities. The tool does not download or renew profiles; `xcodebuild -allowProvisioningUpdates` does.

## Devices and this Mac

```sh
xcode-tools devices --json        # state is connected, disconnected or unavailable
xcode-tools simulators --booted --json
xcode-tools device-logs --json    # crash logs Xcode copied from devices
xcode-tools xcodes --json         # installed copies, and which one is selected
xcode-tools runtimes --json
xcode-tools derived-data --json   # add --sizes to measure; slow
xcode-tools archives --json       # with version, build and dSYM count
```

## What it cannot do

- Download the logs of a crash other than the top one.
- Refresh hangs, launches or disk writes; read Energy, Feedback, Regressions or Metrics. Xcode keeps none of those where the tool can ask for or read them.
- Anything on App Store Connect that Xcode's Organizer does not show.

Exit codes: 0 done, 1 could not (no account, no such app, nothing on disk for `--print`), 2 wrong arguments.
