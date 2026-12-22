import AppKit
import Foundation
import XcodeToolsCore

// xcode-tools: what you would otherwise click through Xcode's windows for, from the terminal.
// It reads the files and preferences Xcode keeps, and asks Xcode to download in the background.

let usage = """
xcode-tools \(XcodeToolsVersion.number): what Xcode shows only in its windows, from the terminal.

Usage: xcode-tools <command> [arguments] [--json]

Account (Settings → Accounts)
  status                 Xcode, its Apple account and what is on this Mac, in one look
  account                Apple accounts signed in to Xcode; exit 1 when none
  login                  Open Xcode and say where to sign in

Organizer (Window → Organizer)
  apps                   Apps of the account that Xcode's Organizer has listed
  sync [app…]            Ask Xcode, hidden, to download the crashes of these apps
       --all             every app Xcode lists      --force   also apps asked in the last 6 hours
       --wait <seconds>  time Xcode gets per app (default 8)
       --dry-run         print the links without opening them
  crashes <app>          Crashes of an app, with how many logs are on disk
  logs <app> [crash id]  Paths of the downloaded crash logs (--print shows the newest one)
  hangs <app>            Hangs Xcode downloaded     launches <app>   Slow launches
  disk-writes <app>      Disk writes                link <app>       The Organizer link for an app
  archives               Archives (Organizer → Archives)

Signing (Settings → Accounts → Manage Certificates, Download Manual Profiles)
  teams                  Teams of the accounts in Xcode
  profiles               Provisioning profiles on this Mac (--expired, --app <bundle id>)
  identities             Code-signing certificates in the keychain

Devices (Window → Devices and Simulators)
  devices                Devices Xcode knows
  simulators             Simulators (--booted)
  device-logs            Crash logs Xcode copied from devices

This Mac (Settings → Components, Locations)
  xcodes                 Copies of Xcode installed, and the selected one
  runtimes               Simulator runtimes installed
  derived-data           Build folders per project (--sizes measures them, which is slow)

<app> is a bundle id or a part of the app's name. --json prints data for scripts.
--version prints the version. `xcode-tools skill` prints the agent skill.
"""

var arguments = Array(CommandLine.arguments.dropFirst())
@MainActor func flag(_ name: String) -> Bool {
    guard let index = arguments.firstIndex(of: name) else { return false }
    arguments.remove(at: index)
    return true
}
@MainActor func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    let value = arguments[index + 1]
    arguments.removeSubrange(index...(index + 1))
    return value
}
let asJSON = flag("--json")

@MainActor func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data("xcode-tools: \(message)\n".utf8))
    exit(code)
}

let dateFormatter = ISO8601DateFormatter()
@MainActor func text(_ date: Date?) -> String { date.map { String(dateFormatter.string(from: $0).prefix(16)).replacingOccurrences(of: "T", with: " ") } ?? "" }

/// Prints rows as JSON, or as a table with the given columns.
@MainActor func show(_ rows: [[String: Any]], columns: [String], empty: String) {
    if asJSON {
        let data = (try? JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data("[]".utf8)
        print(String(decoding: data, as: UTF8.self))
        return
    }
    guard !rows.isEmpty else { print(empty); return }
    let cells = rows.map { row in columns.map { "\(row[$0] ?? "")" } }
    // Every column but the last is cut at 60 characters; the last one (names, paths) is whole.
    let widths = columns.indices.map { index in
        let longest = max(columns[index].count, cells.map { $0[index].count }.max() ?? 0)
        return index == columns.count - 1 ? longest : min(60, longest)
    }
    func line(_ values: [String]) -> String {
        values.enumerated().map { index, value in
            let cut = value.count > widths[index] ? String(value.prefix(widths[index] - 1)) + "…" : value
            return index == values.count - 1 ? cut : cut.padding(toLength: widths[index], withPad: " ", startingAt: 0)
        }.joined(separator: "  ")
    }
    print(line(columns.map { $0.uppercased() }))
    cells.forEach { print(line($0)) }
}

/// The app an argument names: its bundle id or folder exactly, or the only app whose name contains it.
@MainActor func app(named name: String?) -> XcodeApp {
    guard let name else { fail("name an app: its bundle id or part of its name. `xcode-tools apps` lists them.", code: 2) }
    let apps = XcodeApp.all()
    if let exact = apps.first(where: { $0.folder == name }) ?? apps.first(where: { $0.bundleId == name }) { return exact }
    let matches = apps.filter { $0.name.localizedCaseInsensitiveContains(name) || $0.bundleId.localizedCaseInsensitiveContains(name) }
    if matches.count == 1 { return matches[0] }
    if matches.isEmpty {
        fail(apps.isEmpty ? "Xcode hasn't listed any app yet. Open Xcode → Window → Organizer once." : "no app matches \"\(name)\". `xcode-tools apps` lists them.")
    }
    fail("\"\(name)\" matches \(matches.count) apps: \(matches.map(\.folder).joined(separator: ", "))")
}

@MainActor func requireAccount() {
    guard XcodeAccount.isSignedIn else {
        fail("Xcode has no Apple account. Sign in under Xcode → Settings → Accounts (`xcode-tools login` opens it).")
    }
}

@MainActor func runningXcodes() -> [NSRunningApplication] {
    NSRunningApplication.runningApplications(withBundleIdentifier: XcodeAccount.xcodeBundleId)
}

@MainActor func diagnostics(_ kind: XcodeDiagnostic.Kind, of app: XcodeApp) {
    show(XcodeDiagnostic.all(kind, folder: app.folder).map {
        ["name": $0.name, "share": String(format: "%.1f%%", $0.share), "occurrences": $0.occurrences, "logs": $0.logs.count,
         "versions": $0.versions.joined(separator: ", "), "source": $0.source, "logPaths": $0.logs.map(\.path)]
    }, columns: ["share", "occurrences", "logs", "versions", "name"],
    empty: "Xcode has none on disk for \(app.name). Open it once under Xcode → Window → Organizer.")
}

let command = arguments.isEmpty ? "help" : arguments.removeFirst()
switch command {
case "help", "--help", "-h":
    print(usage)

case "status":
    let developerDir = XcodeCommand.output("/usr/bin/xcode-select", ["-p"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let version = XcodeCommand.output("/usr/bin/xcrun", ["xcodebuild", "-version"])?.split(separator: "\n").joined(separator: ", ") ?? ""
    let apps = XcodeApp.all()
    let accounts = XcodeAccount.appleIDs()
    let profiles = ProvisioningProfile.all()
    let row: [String: Any] = [
        "xcode": version, "developerDirectory": developerDir, "running": !runningXcodes().isEmpty,
        "accounts": accounts.count, "teams": XcodeTeam.all().count, "apps": apps.count,
        "appsWithCrashLogs": apps.filter { app in XcodeCrashPoint.all(folder: app.folder).contains { !$0.logs.isEmpty } }.count,
        "archives": XcodeArchive.all().count, "profiles": profiles.count, "expiredProfiles": profiles.filter(\.isExpired).count,
        "identities": SigningIdentity.all().filter { $0.problem.isEmpty }.count
    ]
    if asJSON {
        show([row], columns: [], empty: "")
    } else {
        print("Xcode:       \(version.isEmpty ? "not found" : version)\(runningXcodes().isEmpty ? "" : " (running)")")
        print("Account:     \(accounts.isEmpty ? "none: sign in with `xcode-tools login`" : "\(accounts.count) signed in, \(row["teams"]!) teams")")
        print("Organizer:   \(apps.count) apps listed, \(row["appsWithCrashLogs"]!) with crash logs on disk")
        print("Archives:    \(row["archives"]!)")
        print("Profiles:    \(profiles.count), \(row["expiredProfiles"]!) expired")
        print("Identities:  \(row["identities"]!) usable signing certificates")
    }

case "account":
    let accounts = XcodeAccount.appleIDs()
    show(accounts.map { ["account": $0] }, columns: ["account"],
         empty: "Xcode has no Apple account. Sign in under Xcode → Settings → Accounts (`xcode-tools login` opens it).")
    if accounts.isEmpty { exit(1) }

case "login":
    // Xcode has no link to its Accounts pane, so this brings Xcode forward and says where to go.
    guard XcodeCommand.output("/usr/bin/open", ["-b", XcodeAccount.xcodeBundleId]) != nil else { fail("couldn't open Xcode.") }
    print("Xcode is open. Choose Xcode → Settings → Accounts, press + and add your Apple account.")

case "teams":
    show(XcodeTeam.all().map { ["id": $0.id, "name": $0.name, "type": $0.type, "free": $0.isFree] },
         columns: ["id", "type", "name"], empty: "Xcode lists no team. Sign in under Xcode → Settings → Accounts.")

case "apps":
    let dates = XcodeSync.savedDates()
    show(XcodeApp.all().map { app in
        let points = XcodeCrashPoint.all(folder: app.folder)
        return ["name": app.name, "bundleId": app.bundleId, "folder": app.folder, "appStoreId": app.adamId, "platform": app.platformId,
                "version": app.versions.first ?? "", "crashes": points.count, "crashLogs": points.reduce(0) { $0 + $1.logs.count },
                "refreshed": text(app.lastRefresh()), "asked": text(dates[app.folder])]
    }, columns: ["name", "bundleId", "platform", "version", "crashes", "crashLogs", "refreshed"],
    empty: "Xcode hasn't listed any app yet. Sign in, then open Xcode → Window → Organizer once.")

case "link":
    guard let link = app(named: arguments.first).crashesLink else { fail("Xcode has no App Store id for this app, so it has no link.") }
    print(link.absoluteString)

case "sync":
    let all = flag("--all"), force = flag("--force"), dryRun = flag("--dry-run")
    let wait = option("--wait").flatMap(Double.init) ?? 8
    if !dryRun { requireAccount() }
    var apps = all ? XcodeApp.all() : arguments.map { app(named: $0) }
    guard !apps.isEmpty else { fail("name the apps to download, or pass --all.", code: 2) }
    // Named apps are always asked; with --all only those not asked in the last 6 hours, unless forced.
    if all && !force { apps = XcodeSync().due(apps) }
    apps = apps.filter { $0.crashesLink != nil }
    guard !apps.isEmpty else { print("Every app was asked in the last 6 hours. Pass --force to ask again."); exit(0) }
    if dryRun {
        show(apps.map { ["name": $0.name, "bundleId": $0.bundleId, "link": $0.crashesLink?.absoluteString ?? ""] },
             columns: ["name", "link"], empty: "")
        exit(0)
    }
    let before = Set(runningXcodes().map(\.processIdentifier))
    var asked: [XcodeApp] = []
    for (index, app) in apps.enumerated() {
        guard let link = app.crashesLink, XcodeSync.open(link) else {
            FileHandle.standardError.write(Data("xcode-tools: Xcode didn't open the link for \(app.name); stopping.\n".utf8))
            break
        }
        XcodeSync.markAsked(app)
        asked.append(app)
        if !asJSON { print("[\(index + 1)/\(apps.count)] asked Xcode for \(app.name)") }
        Thread.sleep(forTimeInterval: wait)
    }
    // Only the Xcode this run started, and only while it is still hidden, is quit again.
    for xcode in runningXcodes() where !before.contains(xcode.processIdentifier) && xcode.isHidden && !xcode.isActive { xcode.terminate() }
    let rows: [[String: Any]] = asked.map { app in
        let points = XcodeCrashPoint.all(folder: app.folder)
        return ["name": app.name, "bundleId": app.bundleId, "crashes": points.count, "crashLogs": points.reduce(0) { $0 + $1.logs.count }]
    }
    show(rows, columns: ["name", "bundleId", "crashes", "crashLogs"], empty: "Nothing was asked.")
    if asked.count < apps.count { exit(1) }

case "crashes":
    let app = app(named: arguments.first)
    show(XcodeCrashPoint.all(folder: app.folder).map {
        ["id": $0.id, "name": $0.name, "devices": $0.devices, "devicesLastDay": $0.devicesLastDay, "logs": $0.logs.count]
    }, columns: ["id", "devices", "logs", "name"],
    empty: "Xcode has no crash list for \(app.name) yet. Run `xcode-tools sync \(app.bundleId)`.")

case "logs":
    let printNewest = flag("--print")
    let app = app(named: arguments.first)
    var points = XcodeCrashPoint.all(folder: app.folder)
    if arguments.count > 1 { points = points.filter { $0.id == arguments[1] } }
    let logs = points.flatMap { point in point.logs.map { (point, $0) } }
    if printNewest {
        guard let newest = logs.first, let content = try? String(contentsOf: newest.1, encoding: .utf8) else { fail("no crash log on disk for that.") }
        print(content)
    } else {
        show(logs.map { ["crash": $0.0.id, "name": $0.0.name, "path": $0.1.path] }, columns: ["path"],
             empty: "No crash log on disk. Xcode downloads the top crash's logs on `xcode-tools sync`; the others when selected in the Organizer.")
    }

case "hangs": diagnostics(.hang, of: app(named: arguments.first))
case "launches": diagnostics(.launch, of: app(named: arguments.first))
case "disk-writes": diagnostics(.diskWrite, of: app(named: arguments.first))

case "archives":
    show(XcodeArchive.all().map {
        ["name": $0.name, "bundleId": $0.bundleId, "version": $0.version, "build": $0.build, "created": text($0.created),
         "team": $0.team, "dSYMs": $0.dSYMs, "path": $0.url.path]
    }, columns: ["created", "name", "version", "build", "dSYMs", "path"], empty: "No archives in \(XcodeArchive.defaultRoot.path).")

case "profiles":
    let onlyExpired = flag("--expired")
    let bundleId = option("--app")
    var profiles = ProvisioningProfile.all()
    if onlyExpired { profiles = profiles.filter(\.isExpired) }
    if let bundleId {
        // A wildcard profile (`*`, `com.example.*`) covers the app too.
        profiles = profiles.filter { $0.appId == bundleId || ($0.appId.hasSuffix("*") && bundleId.hasPrefix($0.appId.dropLast())) }
    }
    show(profiles.map {
        ["name": $0.name, "uuid": $0.uuid, "teamId": $0.teamId, "team": $0.teamName, "appId": $0.appId, "kind": $0.kind,
         "platforms": $0.platforms.joined(separator: ", "), "expires": text($0.expires), "expired": $0.isExpired,
         "devices": $0.devices, "path": $0.url.path]
    }, columns: ["kind", "expires", "appId", "name", "uuid"], empty: "No provisioning profile matches.")

case "identities":
    show(SigningIdentity.all().map { ["name": $0.name, "sha1": $0.hash, "problem": $0.problem] },
         columns: ["sha1", "name", "problem"], empty: "No code-signing certificate in the keychain.")

case "devices":
    show(XcodeDevice.all().map {
        ["name": $0.name, "model": $0.model, "platform": $0.platform, "os": $0.osVersion, "udid": $0.udid, "state": $0.state, "paired": $0.paired]
    }, columns: ["name", "model", "os", "state", "udid"], empty: "Xcode knows no device.")

case "simulators":
    let booted = flag("--booted")
    show(XcodeSimulator.all().filter { $0.isAvailable && (!booted || $0.state == "Booted") }.map {
        ["name": $0.name, "runtime": $0.runtime, "state": $0.state, "udid": $0.udid]
    }, columns: ["runtime", "state", "name", "udid"], empty: "No simulator matches.")

case "runtimes":
    show(XcodeRuntime.all().map { ["name": $0.name, "version": $0.version, "build": $0.build, "available": $0.isAvailable] },
         columns: ["name", "build", "available"], empty: "No simulator runtime is installed.")

case "xcodes":
    show(XcodeInstall.all().map { ["version": $0.version, "build": $0.build, "selected": $0.isSelected, "path": $0.url.path] },
         columns: ["version", "build", "selected", "path"], empty: "No copy of Xcode found.")

case "derived-data":
    let sizes = flag("--sizes")
    show(DerivedData.all().map { folder in
        var row: [String: Any] = ["name": folder.url.lastPathComponent, "project": folder.project, "lastUsed": text(folder.lastUsed), "path": folder.url.path]
        if sizes {
            let bytes = folder.size
            row["bytes"] = bytes
            row["size"] = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        }
        return row
    }, columns: sizes ? ["lastUsed", "size", "project"] : ["lastUsed", "name", "project"], empty: "No build folder in \(DerivedData.defaultRoot.path).")

case "device-logs":
    show(DeviceLog.all().map { ["device": $0.device, "modified": text($0.modified), "path": $0.url.path] },
         columns: ["modified", "device", "path"], empty: "Xcode has copied no log from a device.")

case "skill":
    // The skill file sits beside the binary in a checkout, or in Homebrew's share folder.
    // Not the first argument: run from the PATH, that is only the command's name.
    let binary = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath().deletingLastPathComponent()
    let places = [binary.appendingPathComponent("../share/xcode-tools/skills/xcode-tools/SKILL.md"),
                  binary.appendingPathComponent("../../skills/xcode-tools/SKILL.md"),
                  binary.appendingPathComponent("../../../skills/xcode-tools/SKILL.md")]
    guard let found = places.first(where: { FileManager.default.fileExists(atPath: $0.path) }),
          let content = try? String(contentsOf: found, encoding: .utf8) else {
        fail("the skill file isn't installed beside this copy. It is skills/xcode-tools/SKILL.md in the repository.")
    }
    print(content, terminator: "")

case "--version", "version":
    print(XcodeToolsVersion.number)

default:
    fail("unknown command \"\(command)\". Run `xcode-tools help`.", code: 2)
}
