import Foundation

// What Xcode shows only in its windows, read from where Xcode keeps it.
// Nothing here reads Xcode's tokens or passwords.

/// One crash of an app, from the list Xcode's Organizer saved in
/// `<bundle id>/Crashes/ListablePoints.json`. The list names every crash; the logs are on disk
/// only for the ones Xcode downloaded (`Crashes/Points/<id>.xccrashpoint`).
public struct XcodeCrashPoint: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    /// Devices that crashed here in the list's time period, and in its last 24 hours.
    public let devices: Int
    public let devicesLastDay: Int
    public let platformSDK: String
    /// The `.crash` files Xcode downloaded for this crash, newest name first.
    public let logs: [URL]

    public static func all(folder: String, root: URL = XcodeProducts.root) -> [XcodeCrashPoint] {
        let crashes = root.appendingPathComponent(folder, isDirectory: true).appendingPathComponent("Crashes", isDirectory: true)
        let listed = (try? Data(contentsOf: crashes.appendingPathComponent("ListablePoints.json"))).map(points(fromList:)) ?? []
        var result: [XcodeCrashPoint] = []
        var seen = Set<String>()
        for point in listed {
            seen.insert(point.id)
            result.append(point.with(logs: logs(of: point.id, in: crashes)))
        }
        // Points on disk that the saved list no longer names.
        let onDisk = (try? FileManager.default.contentsOfDirectory(at: crashes.appendingPathComponent("Points"), includingPropertiesForKeys: nil)) ?? []
        for url in onDisk where url.pathExtension == "xccrashpoint" {
            let id = url.deletingPathExtension().lastPathComponent
            guard !seen.contains(id) else { continue }
            let info = (try? FileManager.default.contentsOfDirectory(at: url.appendingPathComponent("Filters"), includingPropertiesForKeys: nil))?
                .first.map { XcodeProducts.json($0.appendingPathComponent("PointInfo.json")) } ?? [:]
            result.append(XcodeCrashPoint(id: id, name: info["analyticsPointName"] as? String ?? id, devices: 0, devicesLastDay: 0,
                                          platformSDK: "", logs: logs(of: id, in: crashes)))
        }
        return result.sorted { ($0.devices, $0.logs.count) > ($1.devices, $1.logs.count) }
    }

    /// Xcode saves the list as alternating requests and answers; a crash in several answers
    /// (pages, time periods) keeps the newest answer's numbers.
    static func points(fromList data: Data) -> [XcodeCrashPoint] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        let answers = (object["recentItems"] as? [[String: Any]] ?? [])
            .filter { $0["value"] != nil }
            .sorted { ($0["lastAccess"] as? String ?? "") < ($1["lastAccess"] as? String ?? "") }
        var byId: [String: XcodeCrashPoint] = [:]
        var order: [String] = []
        for answer in answers {
            for point in (answer["value"] as? [String: Any])?["crashPoints"] as? [[String: Any]] ?? [] {
                guard let id = point["analyticsPointIdentifier"] as? String else { continue }
                if byId[id] == nil { order.append(id) }
                byId[id] = XcodeCrashPoint(id: id, name: point["analyticsPointName"] as? String ?? id,
                                           devices: point["uniqueDeviceCountFilteredWithTimePeriod"] as? Int ?? 0,
                                           devicesLastDay: point["uniqueDeviceCountFilteredForLast24Hours"] as? Int ?? 0,
                                           platformSDK: point["platformSDKIdentifier"] as? String ?? "", logs: [])
            }
        }
        return order.compactMap { byId[$0] }
    }

    static func logs(of id: String, in crashes: URL) -> [URL] {
        let point = crashes.appendingPathComponent("Points/\(id).xccrashpoint", isDirectory: true)
        guard let enumerator = FileManager.default.enumerator(at: point, includingPropertiesForKeys: nil) else { return [] }
        var found: [URL] = []
        for case let url as URL in enumerator where url.pathExtension == "crash" { found.append(url) }
        return found.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    func with(logs: [URL]) -> XcodeCrashPoint {
        XcodeCrashPoint(id: id, name: name, devices: devices, devicesLastDay: devicesLastDay, platformSDK: platformSDK, logs: logs)
    }
}

/// A development team of an account in Xcode (Settings → Accounts).
public struct XcodeTeam: Sendable, Equatable {
    public let id: String
    public let name: String
    public let type: String
    public let isFree: Bool

    public static func all() -> [XcodeTeam] {
        let value = CFPreferencesCopyAppValue("IDEProvisioningTeamByIdentifier" as CFString, XcodeAccount.xcodeBundleId as CFString)
        return teams(fromPreference: value as? [String: Any] ?? [:])
    }

    /// `[<account id>: [[teamID, teamName, teamType, isFreeProvisioningTeam]]]` → teams, each once.
    static func teams(fromPreference accounts: [String: Any]) -> [XcodeTeam] {
        var found: [XcodeTeam] = []
        for key in accounts.keys.sorted() {
            for entry in accounts[key] as? [[String: Any]] ?? [] {
                guard let id = entry["teamID"] as? String, !found.contains(where: { $0.id == id }) else { continue }
                found.append(XcodeTeam(id: id, name: entry["teamName"] as? String ?? "", type: entry["teamType"] as? String ?? "",
                                       isFree: (entry["isFreeProvisioningTeam"] as? NSNumber)?.boolValue ?? false))
            }
        }
        return found
    }
}

/// An archive, as the Organizer's Archives tab lists it.
public struct XcodeArchive: Sendable, Equatable {
    public let url: URL
    public let name: String
    public let bundleId: String
    public let version: String
    public let build: String
    public let created: Date?
    public let team: String
    public let dSYMs: Int

    /// Where Xcode puts archives: the place chosen under Settings → Locations, or the default.
    public static var defaultRoot: URL {
        if let custom = CFPreferencesCopyAppValue("IDECustomDistributionArchivesLocation" as CFString, XcodeAccount.xcodeBundleId as CFString) as? String,
           !custom.isEmpty {
            return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Developer/Xcode/Archives", isDirectory: true)
    }

    /// Every archive under the root, newest first.
    public static func all(root: URL = XcodeArchive.defaultRoot) -> [XcodeArchive] {
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
        var found: [XcodeArchive] = []
        for case let url as URL in enumerator where url.pathExtension == "xcarchive" {
            enumerator.skipDescendants()
            guard let data = try? Data(contentsOf: url.appendingPathComponent("Info.plist")),
                  let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { continue }
            let app = info["ApplicationProperties"] as? [String: Any] ?? [:]
            let symbols = (try? FileManager.default.contentsOfDirectory(atPath: url.appendingPathComponent("dSYMs").path)) ?? []
            found.append(XcodeArchive(url: url, name: info["Name"] as? String ?? url.deletingPathExtension().lastPathComponent,
                                      bundleId: app["CFBundleIdentifier"] as? String ?? "",
                                      version: app["CFBundleShortVersionString"] as? String ?? "",
                                      build: app["CFBundleVersion"] as? String ?? "",
                                      created: info["CreationDate"] as? Date, team: app["Team"] as? String ?? "",
                                      dSYMs: symbols.filter { $0.hasSuffix(".dSYM") }.count))
        }
        return found.sorted { ($0.created ?? .distantPast) > ($1.created ?? .distantPast) }
    }
}

/// A provisioning profile on this Mac (Xcode → Settings → Accounts → Download Manual Profiles
/// puts them there; so does automatic signing).
public struct ProvisioningProfile: Sendable, Equatable {
    public let url: URL
    public let name: String
    public let uuid: String
    public let teamId: String
    public let teamName: String
    /// The app id without the team prefix; `*` for a wildcard profile.
    public let appId: String
    public let platforms: [String]
    public let expires: Date?
    /// Development, Ad Hoc, App Store or Enterprise.
    public let kind: String
    public let devices: Int

    public var isExpired: Bool { expires.map { $0 < Date() } ?? false }

    /// Xcode 16 and later, then the older place.
    public static var defaultRoots: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.appendingPathComponent("Library/Developer/Xcode/UserData/Provisioning Profiles", isDirectory: true),
                home.appendingPathComponent("Library/MobileDevice/Provisioning Profiles", isDirectory: true)]
    }

    public static func all(roots: [URL] = ProvisioningProfile.defaultRoots) -> [ProvisioningProfile] {
        var found: [ProvisioningProfile] = []
        for root in roots {
            let files = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
            for file in files where ["mobileprovision", "provisionprofile"].contains(file.pathExtension) {
                guard let data = try? Data(contentsOf: file), let profile = profile(at: file, data: data),
                      !found.contains(where: { $0.uuid == profile.uuid }) else { continue }
                found.append(profile)
            }
        }
        return found.sorted { ($0.name.lowercased(), $0.uuid) < ($1.name.lowercased(), $1.uuid) }
    }

    /// A profile is a signed envelope around a property list; the list is in it as plain text.
    static func profile(at url: URL, data: Data) -> ProvisioningProfile? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let list = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any]
        else { return nil }
        let entitlements = list["Entitlements"] as? [String: Any] ?? [:]
        let teamId = (list["TeamIdentifier"] as? [String])?.first ?? ""
        let fullAppId = entitlements["application-identifier"] as? String ?? entitlements["com.apple.application-identifier"] as? String ?? ""
        let devices = (list["ProvisionedDevices"] as? [Any])?.count ?? 0
        let kind: String
        if (list["ProvisionsAllDevices"] as? Bool) == true {
            kind = "Enterprise"
        } else if (entitlements["get-task-allow"] as? Bool) == true {
            kind = "Development"
        } else {
            kind = devices > 0 ? "Ad Hoc" : "App Store"
        }
        return ProvisioningProfile(url: url, name: list["Name"] as? String ?? "", uuid: list["UUID"] as? String ?? "",
                                   teamId: teamId, teamName: list["TeamName"] as? String ?? "",
                                   appId: fullAppId.hasPrefix(teamId + ".") ? String(fullAppId.dropFirst(teamId.count + 1)) : fullAppId,
                                   platforms: list["Platform"] as? [String] ?? [], expires: list["ExpirationDate"] as? Date,
                                   kind: kind, devices: devices)
    }
}

/// A code-signing certificate with its private key in the keychain (Xcode → Settings →
/// Accounts → Manage Certificates).
public struct SigningIdentity: Sendable, Equatable {
    public let hash: String
    public let name: String
    /// Set when the keychain says why it can't be used, as in `CSSMERR_TP_CERT_EXPIRED`.
    public let problem: String

    public static func all() -> [SigningIdentity] {
        identities(fromSecurity: XcodeCommand.output("/usr/bin/security", ["find-identity", "-p", "codesigning"]) ?? "")
    }

    /// Lines like `  1) 0123…ABCD "Apple Development: Name (TEAMID)" (CSSMERR_TP_CERT_EXPIRED)`.
    static func identities(fromSecurity text: String) -> [SigningIdentity] {
        var found: [SigningIdentity] = []
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\"", omittingEmptySubsequences: false)
            guard parts.count >= 3, let hash = parts[0].split(separator: " ").last, hash.count == 40,
                  !found.contains(where: { $0.hash == hash }) else { continue }
            found.append(SigningIdentity(hash: String(hash), name: String(parts[1]),
                                         problem: parts[2].trimmingCharacters(in: CharacterSet(charactersIn: " ()"))))
        }
        return found
    }
}

/// A device Xcode knows (Window → Devices and Simulators).
public struct XcodeDevice: Sendable, Equatable {
    public let name: String
    public let model: String
    public let platform: String
    public let osVersion: String
    public let udid: String
    /// `connected`, `disconnected` or `unavailable`.
    public let state: String
    public let paired: Bool

    public static func all() -> [XcodeDevice] {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("xcode-tools-devices-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        _ = XcodeCommand.output("/usr/bin/xcrun", ["devicectl", "list", "devices", "--json-output", file.path])
        return (try? Data(contentsOf: file)).map(devices(fromDeviceCtl:)) ?? []
    }

    static func devices(fromDeviceCtl data: Data) -> [XcodeDevice] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = (object["result"] as? [String: Any])?["devices"] as? [[String: Any]] else { return [] }
        return list.map { device in
            let hardware = device["hardwareProperties"] as? [String: Any] ?? [:]
            let properties = device["deviceProperties"] as? [String: Any] ?? [:]
            let connection = device["connectionProperties"] as? [String: Any] ?? [:]
            return XcodeDevice(name: properties["name"] as? String ?? "",
                               model: hardware["marketingName"] as? String ?? hardware["productType"] as? String ?? "",
                               platform: hardware["platform"] as? String ?? "",
                               osVersion: properties["osVersionNumber"] as? String ?? "",
                               udid: hardware["udid"] as? String ?? "",
                               state: connection["tunnelState"] as? String ?? "",
                               paired: (connection["pairingState"] as? String) == "paired")
        }
        .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }
}

public enum XcodeCommand {
    /// Runs a command and returns what it printed; nil when it could not start.
    public static func output(_ path: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }
}
