import Foundation

/// The Apple account signed in under Xcode → Settings → Accounts. Nothing here reads Xcode's
/// tokens: it only checks that an account is there, then asks Xcode to do the downloading.
public enum XcodeAccount {
    public static let xcodeBundleId = "com.apple.dt.Xcode"

    /// The accounts Xcode lists in its preferences; empty when nobody is signed in.
    public static func appleIDs() -> [String] {
        let lists = CFPreferencesCopyAppValue("DVTDeveloperAccountManagerAppleIDLists" as CFString, xcodeBundleId as CFString)
        return appleIDs(fromLists: lists as? [String: Any] ?? [:])
    }

    /// `["IDE.Identifiers.Prod": [["identifier": …]], "IDE.Prod": [["username": …]]]` → the
    /// accounts, an email first when Xcode saved one.
    static func appleIDs(fromLists lists: [String: Any]) -> [String] {
        var found: [String] = []
        for key in lists.keys.sorted() {
            for entry in lists[key] as? [Any] ?? [] {
                let name: String?
                if let text = entry as? String {
                    name = text
                } else if let fields = entry as? [String: Any] {
                    name = fields["username"] as? String ?? fields["identifier"] as? String
                        ?? fields.values.compactMap { $0 as? String }.first ?? "Apple account"
                } else {
                    name = nil
                }
                if let name, !name.isEmpty, !found.contains(name) { found.append(name) }
            }
        }
        return found.sorted { $0.contains("@") && !$1.contains("@") }
    }

    public static var isSignedIn: Bool { !appleIDs().isEmpty }
}

/// Where Xcode's Organizer keeps what it downloaded, one folder per app.
public enum XcodeProducts {
    public static var root: URL { xcodeFolder.appendingPathComponent("Products", isDirectory: true) }

    /// The home folder everything is read from. `XCODE_TOOLS_HOME` replaces it, which is how
    /// the tests point the command at made-up data.
    public static var home: URL {
        if let other = ProcessInfo.processInfo.environment["XCODE_TOOLS_HOME"], !other.isEmpty {
            return URL(fileURLWithPath: other, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    /// `~/Library/Developer/Xcode`.
    public static var xcodeFolder: URL { home.appendingPathComponent("Library/Developer/Xcode", isDirectory: true) }

    /// A JSON file as a dictionary; empty when missing or not an object.
    static func json(_ url: URL) -> [String: Any] {
        (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    }

    static func number(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init)
    }
}

/// One app of the account, as Xcode's Organizer saved it in
/// `~/Library/Developer/Xcode/Products/<bundle id>/Info.json`. Xcode writes one folder per app
/// the signed-in account can see, each time the Organizer loads its list.
public struct XcodeApp: Sendable, Equatable, Identifiable {
    /// The folder name: the bundle id, sometimes followed by a platform, as in `… (tvOS)`.
    public let folder: String
    public let bundleId: String
    public let name: String
    /// The App Store id, which Xcode's Organizer links need.
    public let adamId: String
    /// `com.apple.platform.iphoneos` and the like.
    public let platformSDK: String
    /// Marketing versions Xcode knows, newest first.
    public let versions: [String]

    public var id: String { folder }

    public init(folder: String, bundleId: String, name: String, adamId: String, platformSDK: String, versions: [String] = []) {
        self.folder = folder
        self.bundleId = bundleId
        self.name = name
        self.adamId = adamId
        self.platformSDK = platformSDK
        self.versions = versions
    }

    /// The platform name Organizer links use.
    public var platformId: String {
        switch platformSDK {
        case "com.apple.platform.appletvos": "tvOS"
        case "com.apple.platform.macosx": "macOS"
        case "com.apple.platform.watchos": "watchOS"
        case "com.apple.platform.xros": "visionOS"
        default: "iOS"
        }
    }

    /// Every app Xcode's Organizer knows, by name.
    public static func all(root: URL = XcodeProducts.root) -> [XcodeApp] {
        let manager = FileManager.default
        guard let folders = try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil,
                                                             options: [.skipsHiddenFiles]) else { return [] }
        return folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("Info.json")) else { return nil }
            return app(folder: folder.lastPathComponent, info: data)
        }
        .sorted { ($0.name.lowercased(), $0.folder) < ($1.name.lowercased(), $1.folder) }
    }

    static func app(folder: String, info: Data) -> XcodeApp? {
        guard let object = try? JSONSerialization.jsonObject(with: info) as? [String: Any] else { return nil }
        let versions = object["productVersions"] as? [[String: Any]] ?? []
        let identifier = object["identifier"] as? [String: Any] ?? [:]
        let first = versions.first ?? [:]
        let bundleId = identifier["bundleIdentifier"] as? String ?? first["bundleIdentifier"] as? String
            ?? folder.components(separatedBy: " (").first ?? folder
        let adamId = versions.lazy.compactMap { $0["adamId"] as? String }.first { !$0.isEmpty } ?? ""
        return XcodeApp(folder: folder, bundleId: bundleId,
                        name: object["name"] as? String ?? first["name"] as? String ?? bundleId,
                        adamId: adamId,
                        platformSDK: first["platformSDKIdentifier"] as? String ?? "com.apple.platform.iphoneos",
                        versions: versions.compactMap { $0["version"] as? String })
    }

    /// When Xcode last loaded this app from App Store Connect.
    public func lastRefresh(root: URL = XcodeProducts.root) -> Date? {
        let file = root.appendingPathComponent(folder, isDirectory: true).appendingPathComponent("EnabledRedistributionPlatforms.json")
        guard let data = try? Data(contentsOf: file),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = object["lastRefresh"] as? String else { return nil }
        return ISO8601DateFormatter().date(from: text)
    }

    /// The link that makes Xcode open the Organizer on this app's crashes and download their
    /// list, the same kind the Organizer's Share button makes. Nil without an App Store id.
    public var crashesLink: URL? {
        guard !adamId.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "xcode"
        components.host = "organizer"
        components.path = "/crashes/listPoints"
        components.queryItems = [URLQueryItem(name: "adamId", value: adamId), URLQueryItem(name: "platformId", value: platformId),
                                 URLQueryItem(name: "bundleId", value: bundleId)]
        return components.url
    }
}

/// Asks Xcode to download Organizer data in the background, by opening Organizer links with
/// `/usr/bin/open -g`, which never brings Xcode to the front. Xcode does the downloading with
/// its own account; the result lands in Xcode's Products folder.
public struct XcodeSync: Sendable {
    /// Don't ask again for an app within this long.
    public var minimumInterval: TimeInterval = 6 * 3600
    /// Time Xcode gets to load one app before the next link replaces it in the Organizer.
    public var pause: Duration = .seconds(8)

    public init() {}

    static let datesKey = "xcodeSyncDates"

    /// The apps it is time to ask for: those never asked, then the longest ago.
    public func due(_ apps: [XcodeApp], now: Date = Date(), dates: [String: Date] = XcodeSync.savedDates()) -> [XcodeApp] {
        apps.filter { app in
            guard app.crashesLink != nil else { return false }
            guard let last = dates[app.folder] else { return true }
            return now.timeIntervalSince(last) >= minimumInterval
        }
        .sorted { (dates[$0.folder] ?? .distantPast) < (dates[$1.folder] ?? .distantPast) }
    }

    public static func savedDates() -> [String: Date] {
        (UserDefaults.standard.dictionary(forKey: datesKey) as? [String: Date]) ?? [:]
    }

    public static func markAsked(_ app: XcodeApp, at date: Date = Date()) {
        var dates = savedDates()
        dates[app.folder] = date
        UserDefaults.standard.set(dates, forKey: datesKey)
    }

    public static func forgetDates() {
        UserDefaults.standard.removeObject(forKey: datesKey)
    }

    /// Opens one link in Xcode, hidden and in the background. False when `open` failed.
    @discardableResult
    public static func open(_ link: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        // -g: don't bring Xcode forward; -j: start it hidden when it isn't running.
        process.arguments = ["-g", "-j", "-b", XcodeAccount.xcodeBundleId, link.absoluteString]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}
