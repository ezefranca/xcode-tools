import XCTest

/// Runs the built `xcode-tools` against a made-up home folder (`XCODE_TOOLS_HOME`), so what
/// is checked is the command itself: its arguments, exit codes, tables and JSON.
final class CommandTests: XCTestCase {
    static let home = FileManager.default.temporaryDirectory.appendingPathComponent("xcode-tools-home-\(UUID().uuidString)", isDirectory: true)

    override class func setUp() {
        super.setUp()
        try? makeHome()
    }

    override class func tearDown() {
        try? FileManager.default.removeItem(at: home)
        super.tearDown()
    }

    static func write(_ object: Any, _ path: String) throws {
        let url = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let text = object as? String {
            try Data(text.utf8).write(to: url)
        } else if path.hasSuffix(".plist") {
            try PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0).write(to: url)
        } else {
            try JSONSerialization.data(withJSONObject: object).write(to: url)
        }
    }

    static func makeHome() throws {
        let products = "Library/Developer/Xcode/Products"
        for (bundle, name, id) in [("com.example.chess", "Chess Clash", "111"), ("com.example.pool", "Pool Stars", "222"), ("com.example.poolside", "Poolside", "333")] {
            try write(["name": name, "identifier": ["bundleIdentifier": bundle],
                       "productVersions": [["version": "8.18.0", "adamId": id, "platformSDKIdentifier": "com.apple.platform.iphoneos"]]],
                      "\(products)/\(bundle)/Info.json")
        }
        try write(["lastRefresh": "2026-12-22T11:46:00Z"], "\(products)/com.example.chess/EnabledRedistributionPlatforms.json")
        try write(["recentItems": [["page": ["pageIndex": 0]], ["lastAccess": "2026-12-22T10:00:00Z", "value": ["crashPoints": [
            ["analyticsPointIdentifier": "AAA", "analyticsPointName": "Chess: main", "uniqueDeviceCountFilteredWithTimePeriod": 383],
            ["analyticsPointIdentifier": "BBB", "analyticsPointName": "CoreFoundation: __exceptionPreprocess", "uniqueDeviceCountFilteredWithTimePeriod": 203]]]]]],
                  "\(products)/com.example.chess/Crashes/ListablePoints.json")
        try write("Incident Identifier: OLD", "\(products)/com.example.chess/Crashes/Points/AAA.xccrashpoint/Filters/F/Logs/2026-12-18.crash")
        try write("Incident Identifier: NEW", "\(products)/com.example.chess/Crashes/Points/AAA.xccrashpoint/Filters/F/Logs/2026-12-19.crash")
        let hang = "\(products)/com.example.chess/8.18.0 (237)/Hangs/AppStore/h1.xchangpoint"
        try write(["hangPointName": "Chess: load()", "sourceFileName": "Queue.m", "sourceFileLineNumber": 12,
                   "identifier": ["version": "8.18.0", "build": "237"]], "\(hang)/Info.json")
        try write(["hangPercentage": 21, "occurrenceCount": 8], "\(hang)/DistributionInfos/all/Info.json")
        try write("{}", "\(hang)/DistributionInfos/all/Logs/a.xchanglog")
        try write(["Name": "Chess", "CreationDate": Date(timeIntervalSince1970: 1_800_000_000),
                   "ApplicationProperties": ["CFBundleIdentifier": "com.example.chess", "CFBundleShortVersionString": "8.18.0", "CFBundleVersion": "237"]],
                  "Library/Developer/Xcode/Archives/2026-12-01/Chess.xcarchive/Info.plist")
        func profile(_ name: String, _ uuid: String, _ appId: String, expires: String) -> String {
            "\u{30}\u{01}<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict><key>Name</key><string>\(name)</string>"
                + "<key>UUID</key><string>\(uuid)</string><key>TeamIdentifier</key><array><string>TEAM000001</string></array>"
                + "<key>ExpirationDate</key><date>\(expires)</date><key>Entitlements</key><dict><key>application-identifier</key>"
                + "<string>TEAM000001.\(appId)</string></dict></dict></plist>\u{02}"
        }
        let profiles = "Library/Developer/Xcode/UserData/Provisioning Profiles"
        try write(profile("Chess AppStore", "u-1", "com.example.chess", expires: "2099-01-01T00:00:00Z"), "\(profiles)/u-1.mobileprovision")
        try write(profile("Wildcard", "u-2", "com.example.*", expires: "2020-01-01T00:00:00Z"), "\(profiles)/u-2.mobileprovision")
        try write(profile("Other", "u-3", "org.other.app", expires: "2099-01-01T00:00:00Z"), "\(profiles)/u-3.mobileprovision")
        try write(["WorkspacePath": "/src/Chess.xcworkspace", "LastAccessedDate": Date(timeIntervalSince1970: 1_800_000_000)],
                  "Library/Developer/Xcode/DerivedData/Chess-abc/info.plist")
        try write("log", "Library/Developer/Xcode/DeviceLogs/Test phone/Chess-2026-12-01.ips")
    }

    struct Result {
        var status: Int32
        var output: String
        var errors: String

        func rows(file: StaticString = #filePath, line: UInt = #line) throws -> [[String: Any]] {
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data(output.utf8)) as? [[String: Any]], "not a JSON list: \(output)", file: file, line: line)
        }
    }

    func run(_ arguments: String...) throws -> Result {
        let process = Process()
        process.executableURL = Bundle(for: CommandTests.self).bundleURL.deletingLastPathComponent().appendingPathComponent("xcode-tools")
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["XCODE_TOOLS_HOME"] = Self.home.path
        process.environment = environment
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        try process.run()
        let output = out.fileHandleForReading.readDataToEndOfFile(), errors = err.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Result(status: process.terminationStatus, output: String(decoding: output, as: UTF8.self), errors: String(decoding: errors, as: UTF8.self))
    }

    func testHelpNamesEveryCommandAndVersionMatches() throws {
        let help = try run("help")
        XCTAssertEqual(help.status, 0)
        for command in ["status", "account", "login", "teams", "apps", "sync", "crashes", "logs", "hangs", "launches", "disk-writes", "link",
                        "archives", "profiles", "identities", "devices", "simulators", "device-logs", "xcodes", "runtimes", "derived-data"] {
            XCTAssertTrue(help.output.contains("\n  \(command) ") || help.output.contains("  \(command) <app>"), "help doesn't list \(command)")
        }
        XCTAssertEqual(try run().output, help.output)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let version = try String(contentsOf: root.appendingPathComponent("VERSION"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(try run("--version").output, version + "\n")
        XCTAssertTrue(try run("skill").output.hasPrefix("---\nname: xcode-tools\n"))
    }

    func testUnknownCommandAndMissingAppExitWithTwo() throws {
        let unknown = try run("nope")
        XCTAssertEqual(unknown.status, 2)
        XCTAssertTrue(unknown.errors.contains("unknown command \"nope\""))
        XCTAssertEqual(unknown.output, "")
        XCTAssertEqual(try run("crashes").status, 2)
        XCTAssertEqual(try run("sync", "--dry-run").status, 2)
    }

    func testAppsAndFindingOneByName() throws {
        let apps = try run("apps", "--json").rows()
        XCTAssertEqual(apps.map { $0["bundleId"] as? String }, ["com.example.chess", "com.example.pool", "com.example.poolside"])
        XCTAssertEqual(apps[0]["crashes"] as? Int, 2)
        XCTAssertEqual(apps[0]["crashLogs"] as? Int, 2)
        XCTAssertEqual(apps[0]["refreshed"] as? String, "2026-12-22 11:46")
        XCTAssertTrue(try run("apps").output.hasPrefix("NAME "))
        // A part of the name finds one app; a bundle id is exact even when another one starts with it.
        XCTAssertEqual(try run("link", "chess").output, "xcode://organizer/crashes/listPoints?adamId=111&platformId=iOS&bundleId=com.example.chess\n")
        XCTAssertEqual(try run("link", "com.example.pool").output, "xcode://organizer/crashes/listPoints?adamId=222&platformId=iOS&bundleId=com.example.pool\n")
        let ambiguous = try run("link", "pool")
        XCTAssertEqual(ambiguous.status, 1)
        XCTAssertTrue(ambiguous.errors.contains("matches 2 apps"))
        let missing = try run("link", "tetris")
        XCTAssertEqual(missing.status, 1)
        XCTAssertTrue(missing.errors.contains("no app matches"))
    }

    func testCrashesLogsAndHangs() throws {
        let crashes = try run("crashes", "chess", "--json").rows()
        XCTAssertEqual(crashes.map { $0["id"] as? String }, ["AAA", "BBB"])
        XCTAssertEqual(crashes.map { $0["devices"] as? Int }, [383, 203])
        XCTAssertEqual(crashes.map { $0["logs"] as? Int }, [2, 0])
        XCTAssertTrue(try run("crashes", "pool stars").output.contains("no crash list"))
        let logs = try run("logs", "chess", "--json").rows()
        XCTAssertEqual(logs.map { ($0["path"] as? String).map { URL(fileURLWithPath: $0).lastPathComponent } }, ["2026-12-19.crash", "2026-12-18.crash"])
        XCTAssertEqual(try run("logs", "chess", "--print").output, "Incident Identifier: NEW\n")
        XCTAssertEqual(try run("logs", "chess", "BBB", "--json").rows().count, 0)
        XCTAssertEqual(try run("logs", "chess", "BBB", "--print").status, 1)
        let hangs = try run("hangs", "chess", "--json").rows()
        XCTAssertEqual(hangs.count, 1)
        XCTAssertEqual(hangs[0]["name"] as? String, "Chess: load()")
        XCTAssertEqual(hangs[0]["share"] as? String, "21.0%")
        XCTAssertEqual(hangs[0]["occurrences"] as? Int, 8)
        XCTAssertEqual(hangs[0]["source"] as? String, "Queue.m:12")
        XCTAssertEqual(try run("launches", "chess", "--json").rows().count, 0)
        XCTAssertTrue(try run("disk-writes", "chess").output.contains("Xcode has none on disk"))
    }

    func testSyncDryRunPrintsLinksWithoutOpeningThem() throws {
        let one = try run("sync", "chess", "--dry-run", "--json").rows()
        XCTAssertEqual(one.map { $0["link"] as? String }, ["xcode://organizer/crashes/listPoints?adamId=111&platformId=iOS&bundleId=com.example.chess"])
        XCTAssertEqual(try run("sync", "--all", "--force", "--dry-run", "--json").rows().count, 3)
    }

    func testArchivesProfilesBuildFoldersAndDeviceLogs() throws {
        let archives = try run("archives", "--json").rows()
        XCTAssertEqual(archives.map { $0["name"] as? String }, ["Chess"])
        XCTAssertEqual(archives[0]["version"] as? String, "8.18.0")
        XCTAssertEqual(try run("profiles", "--json").rows().count, 3)
        // The app's own profile and the wildcard that covers it.
        XCTAssertEqual(try run("profiles", "--app", "com.example.chess", "--json").rows().compactMap { $0["uuid"] as? String }.sorted(), ["u-1", "u-2"])
        XCTAssertEqual(try run("profiles", "--expired", "--json").rows().compactMap { $0["uuid"] as? String }, ["u-2"])
        let folders = try run("derived-data", "--json").rows()
        XCTAssertEqual(folders.map { $0["project"] as? String }, ["/src/Chess.xcworkspace"])
        let logs = try run("device-logs", "--json").rows()
        XCTAssertEqual(logs.map { $0["device"] as? String }, ["Test phone"])
    }
}
