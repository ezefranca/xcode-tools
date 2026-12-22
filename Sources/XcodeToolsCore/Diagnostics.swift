import Foundation

/// A hang, slow launch or disk write of an app, from the logs Xcode's Organizer keeps on disk:
///
///     <bundle id>/<version> (<build>)/Hangs/AppStore/<id>.xchangpoint/
///         Info.json                              the point: its name and source file
///         DistributionInfos/all/Info.json        occurrences and share
///         DistributionInfos/all/Logs/*.xchanglog one sampled report each, as JSON
///
/// Launches (`.xclaunchpoint`, `.xclaunchlog`) and DiskWrite (`.xcdiskwritepoint`,
/// `.xcdiskwritelog`) have the same shape. The same point in several versions is one entry.
public struct XcodeDiagnostic: Sendable, Equatable {
    public enum Kind: String, Sendable, CaseIterable {
        case hang, launch, diskWrite

        var pointExtension: String { ["xchangpoint", "xclaunchpoint", "xcdiskwritepoint"][index] }
        var logExtension: String { ["xchanglog", "xclaunchlog", "xcdiskwritelog"][index] }
        var nameKey: String { ["hangPointName", "launchPointName", "diskWritePointName"][index] }
        var shareKey: String { ["hangPercentage", "launchPercentage", "diskWritePercentage"][index] }
        private var index: Int { Kind.allCases.firstIndex(of: self)! }
    }

    public let kind: Kind
    public let name: String
    /// The largest share, in percent, this point has of its kind in any one version.
    public let share: Double
    /// Occurrences over all versions.
    public let occurrences: Int
    /// `8.15.1 (230)` and the like, newest first.
    public let versions: [String]
    /// `File.swift:12` when Xcode knows it.
    public let source: String
    public let logs: [URL]

    public static func all(_ kind: Kind, folder: String, root: URL = XcodeProducts.root) -> [XcodeDiagnostic] {
        let product = root.appendingPathComponent(folder, isDirectory: true)
        guard let enumerator = FileManager.default.enumerator(at: product, includingPropertiesForKeys: nil) else { return [] }
        var byName: [String: XcodeDiagnostic] = [:]
        for case let url as URL in enumerator where url.pathExtension == kind.pointExtension {
            enumerator.skipDescendants()
            guard let point = point(at: url, kind: kind) else { continue }
            if let existing = byName[point.name] {
                byName[point.name] = XcodeDiagnostic(
                    kind: kind, name: point.name, share: max(existing.share, point.share),
                    occurrences: existing.occurrences + point.occurrences,
                    versions: (existing.versions + point.versions).sorted { $0.compare($1, options: .numeric) == .orderedDescending },
                    source: existing.source.isEmpty ? point.source : existing.source, logs: existing.logs + point.logs)
            } else {
                byName[point.name] = point
            }
        }
        return byName.values.sorted { ($0.share, $0.occurrences, $1.name) > ($1.share, $1.occurrences, $0.name) }
    }

    static func point(at url: URL, kind: Kind) -> XcodeDiagnostic? {
        let info = XcodeProducts.json(url.appendingPathComponent("Info.json"))
        let identifier = info["identifier"] as? [String: Any] ?? [:]
        let version = [identifier["version"] as? String, (identifier["build"] as? String).map { "(\($0))" }]
            .compactMap { $0 }.joined(separator: " ")
        let distribution = XcodeProducts.json(url.appendingPathComponent("DistributionInfos/all/Info.json"))
        let logs = ((try? FileManager.default.contentsOfDirectory(
            at: url.appendingPathComponent("DistributionInfos/all/Logs", isDirectory: true), includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == kind.logExtension }
        let name = info[kind.nameKey] as? String ?? url.deletingPathExtension().lastPathComponent
        var source = info["sourceFileName"] as? String ?? ""
        if !source.isEmpty, let line = XcodeProducts.number(info["sourceFileLineNumber"]), line > 0 { source += ":\(Int(line))" }
        return XcodeDiagnostic(kind: kind, name: name, share: XcodeProducts.number(distribution[kind.shareKey]) ?? 0,
                               occurrences: XcodeProducts.number(distribution["occurrenceCount"]).map(Int.init) ?? logs.count,
                               versions: version.isEmpty ? [] : [version], source: source, logs: logs)
    }
}
