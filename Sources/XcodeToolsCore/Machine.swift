import Foundation

/// A simulator (Window → Devices and Simulators → Simulators).
public struct XcodeSimulator: Sendable, Equatable {
    public let name: String
    public let udid: String
    /// `iOS 26.5`, from the runtime it belongs to.
    public let runtime: String
    /// `Booted` or `Shutdown`.
    public let state: String
    public let isAvailable: Bool

    public static func all() -> [XcodeSimulator] {
        simulators(fromSimctl: Data((XcodeCommand.output("/usr/bin/xcrun", ["simctl", "list", "devices", "--json"]) ?? "").utf8))
    }

    /// `{"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-26-5": [{name, udid, state, isAvailable}]}}`
    static func simulators(fromSimctl data: Data) -> [XcodeSimulator] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let runtimes = object["devices"] as? [String: [[String: Any]]] else { return [] }
        return runtimes.flatMap { runtime, devices in
            devices.map { device in
                XcodeSimulator(name: device["name"] as? String ?? "", udid: device["udid"] as? String ?? "",
                               runtime: runtimeName(runtime), state: device["state"] as? String ?? "",
                               isAvailable: device["isAvailable"] as? Bool ?? false)
            }
        }
        .sorted { ($0.runtime, $0.name) < ($1.runtime, $1.name) }
    }

    /// `com.apple.CoreSimulator.SimRuntime.iOS-26-5` → `iOS 26.5`.
    static func runtimeName(_ identifier: String) -> String {
        let last = identifier.split(separator: ".").last.map(String.init) ?? identifier
        guard let dash = last.firstIndex(of: "-") else { return last }
        return last[..<dash] + " " + last[last.index(after: dash)...].replacingOccurrences(of: "-", with: ".")
    }
}

/// An installed simulator runtime (Settings → Components).
public struct XcodeRuntime: Sendable, Equatable {
    public let name: String
    public let version: String
    public let build: String
    public let isAvailable: Bool

    public static func all() -> [XcodeRuntime] {
        runtimes(fromSimctl: Data((XcodeCommand.output("/usr/bin/xcrun", ["simctl", "list", "runtimes", "--json"]) ?? "").utf8))
    }

    static func runtimes(fromSimctl data: Data) -> [XcodeRuntime] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = object["runtimes"] as? [[String: Any]] else { return [] }
        return list.map {
            XcodeRuntime(name: $0["name"] as? String ?? "\($0["platform"] as? String ?? "") \($0["version"] as? String ?? "")",
                         version: $0["version"] as? String ?? "", build: $0["buildversion"] as? String ?? "",
                         isAvailable: $0["isAvailable"] as? Bool ?? false)
        }
        .sorted { $0.name.compare($1.name, options: .numeric) == .orderedAscending }
    }
}

/// One project's build folder (Settings → Locations → Derived Data).
public struct DerivedData: Sendable, Equatable {
    public let url: URL
    /// The project or workspace it was built from.
    public let project: String
    public let lastUsed: Date?

    public static var defaultRoot: URL { XcodeProducts.xcodeFolder.appendingPathComponent("DerivedData", isDirectory: true) }

    /// Every project folder, most recently used first.
    public static func all(root: URL = DerivedData.defaultRoot) -> [DerivedData] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return folders.compactMap { folder -> DerivedData? in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("info.plist")),
                  let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
            return DerivedData(url: folder, project: info["WorkspacePath"] as? String ?? "", lastUsed: info["LastAccessedDate"] as? Date)
        }
        .sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) }
    }

    /// Disk space the folder takes, in bytes. Slow for a big build folder.
    public var size: Int64 {
        let kilobytes = XcodeCommand.output("/usr/bin/du", ["-sk", url.path])?.split(separator: "\t").first.flatMap { Int64($0) } ?? 0
        return kilobytes * 1024
    }
}

/// A copy of Xcode on this Mac.
public struct XcodeInstall: Sendable, Equatable {
    public let url: URL
    public let version: String
    public let build: String
    /// The one `xcode-select` points the command line tools at.
    public let isSelected: Bool

    public static func all() -> [XcodeInstall] {
        let found = (XcodeCommand.output("/usr/bin/mdfind", ["kMDItemCFBundleIdentifier == '\(XcodeAccount.xcodeBundleId)'"]) ?? "")
            .split(separator: "\n").map { URL(fileURLWithPath: String($0), isDirectory: true) }
        let selected = XcodeCommand.output("/usr/bin/xcode-select", ["-p"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return found.compactMap { install(at: $0, selectedDeveloperDirectory: selected) }
            .sorted { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
    }

    static func install(at url: URL, selectedDeveloperDirectory: String) -> XcodeInstall? {
        guard let data = try? Data(contentsOf: url.appendingPathComponent("Contents/version.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return XcodeInstall(url: url, version: info["CFBundleShortVersionString"] as? String ?? "",
                            build: info["ProductBuildVersion"] as? String ?? "",
                            isSelected: selectedDeveloperDirectory.hasPrefix(url.path + "/"))
    }
}

/// Crash logs Xcode copied from a connected device (Devices and Simulators → Open Recent Logs).
public struct DeviceLog: Sendable, Equatable {
    public let url: URL
    /// The folder Xcode made for the device.
    public let device: String
    public let modified: Date?

    public static var defaultRoot: URL { XcodeProducts.xcodeFolder.appendingPathComponent("DeviceLogs", isDirectory: true) }

    /// Every log file, newest first.
    public static func all(root: URL = DeviceLog.defaultRoot) -> [DeviceLog] {
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey]) else { return [] }
        var found: [DeviceLog] = []
        let depth = root.standardizedFileURL.pathComponents.count
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
            guard values?.isRegularFile == true, ["crash", "ips", "log", "diag"].contains(url.pathExtension) else { continue }
            let parts = url.standardizedFileURL.pathComponents
            found.append(DeviceLog(url: url, device: parts.count > depth ? parts[depth] : "", modified: values?.contentModificationDate))
        }
        return found.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
    }
}
