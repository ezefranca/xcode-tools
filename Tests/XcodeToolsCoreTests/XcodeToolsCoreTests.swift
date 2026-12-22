import XCTest
@testable import XcodeToolsCore

final class XcodeAccountTests: XCTestCase {
    func testAccountsFromXcodePreferences() {
        XCTAssertEqual(XcodeAccount.appleIDs(fromLists: ["IDE.Identifiers.Prod": [Any]()]), [])
        XCTAssertEqual(XcodeAccount.appleIDs(fromLists: [:]), [])
        let lists: [String: Any] = ["IDE.Identifiers.Prod": [["identifier": "A8E1"]], "IDE.Prod": [["username": "dev@example.com"]]]
        XCTAssertEqual(XcodeAccount.appleIDs(fromLists: lists), ["dev@example.com", "A8E1"])
    }

    func testAppAndItsCrashesLink() throws {
        let info = """
        {"name": "Chess Clash", "identifier": {"bundleIdentifier": "com.example.chess"},
         "productVersions": [{"version": "8.16.0", "adamId": "1543399979", "platformSDKIdentifier": "com.apple.platform.iphoneos"},
                             {"version": "8.15.1", "adamId": "1543399979"}]}
        """
        let app = try XCTUnwrap(XcodeApp.app(folder: "com.example.chess", info: Data(info.utf8)))
        XCTAssertEqual(app.name, "Chess Clash")
        XCTAssertEqual(app.versions, ["8.16.0", "8.15.1"])
        XCTAssertEqual(app.crashesLink?.absoluteString,
                       "xcode://organizer/crashes/listPoints?adamId=1543399979&platformId=iOS&bundleId=com.example.chess")
        let noId = try XCTUnwrap(XcodeApp.app(folder: "com.example.tv (tvOS)", info: Data(#"{"productVersions": [{"platformSDKIdentifier": "com.apple.platform.appletvos"}]}"#.utf8)))
        XCTAssertEqual(noId.bundleId, "com.example.tv")
        XCTAssertEqual(noId.platformId, "tvOS")
        XCTAssertNil(noId.crashesLink)
    }

    func testOnlyAppsNotAskedLatelyAreDue() {
        let now = Date()
        let apps = ["a", "b", "c"].map { XcodeApp(folder: $0, bundleId: $0, name: $0, adamId: "1", platformSDK: "") }
            + [XcodeApp(folder: "d", bundleId: "d", name: "d", adamId: "", platformSDK: "")]
        let due = XcodeSync().due(apps, now: now, dates: ["a": now.addingTimeInterval(-3600), "b": now.addingTimeInterval(-7 * 3600)])
        XCTAssertEqual(due.map(\.folder), ["c", "b"])
    }

    /// The same hang in two versions is one entry: largest share, occurrences added up.
    func testHangsFromXcodeLogsOnDisk() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for (version, build, share, count) in [("1.0", "10", 12.0, 3), ("1.1", "11", 40.0, 5)] {
            let point = root.appendingPathComponent("com.example.game/\(version) (\(build))/Hangs/AppStore/h1.xchangpoint", isDirectory: true)
            let logs = point.appendingPathComponent("DistributionInfos/all/Logs", isDirectory: true)
            try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: ["hangPointName": "Game: load()", "sourceFileName": "Queue.m", "sourceFileLineNumber": 12,
                                                        "identifier": ["version": version, "build": build]])
                .write(to: point.appendingPathComponent("Info.json"))
            try JSONSerialization.data(withJSONObject: ["hangPercentage": share, "occurrenceCount": count])
                .write(to: point.appendingPathComponent("DistributionInfos/all/Info.json"))
            try Data("{}".utf8).write(to: logs.appendingPathComponent("a.xchanglog"))
        }
        let hangs = XcodeDiagnostic.all(.hang, folder: "com.example.game", root: root)
        XCTAssertEqual(hangs.count, 1)
        XCTAssertEqual(hangs[0].name, "Game: load()")
        XCTAssertEqual(hangs[0].share, 40)
        XCTAssertEqual(hangs[0].occurrences, 8)
        XCTAssertEqual(hangs[0].versions, ["1.1 (11)", "1.0 (10)"])
        XCTAssertEqual(hangs[0].source, "Queue.m:12")
        XCTAssertEqual(hangs[0].logs.count, 2)
        XCTAssertEqual(XcodeDiagnostic.all(.launch, folder: "com.example.game", root: root), [])
    }

    func testVersionIsTheSameEverywhere() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let version = try String(contentsOf: root.appendingPathComponent("VERSION"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(version, XcodeToolsVersion.number)
        let changelog = try String(contentsOf: root.appendingPathComponent("CHANGELOG.md"), encoding: .utf8)
        XCTAssertEqual(changelog.components(separatedBy: "\n").first { $0.hasPrefix("## ") }?.hasPrefix("## \(version) "), true)
        let formula = try String(contentsOf: root.appendingPathComponent("Formula/xcode-tools.rb"), encoding: .utf8)
        XCTAssertTrue(formula.contains("tag: \"v\(version)\""), "the formula installs another version")
    }
}

final class XcodeToolsTests: XCTestCase {
    func testCrashListWithLogsOnDisk() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("xcode-tools-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let crashes = root.appendingPathComponent("com.example.chess/Crashes", isDirectory: true)
        let logs = crashes.appendingPathComponent("Points/AAA.xccrashpoint/Filters/Filter_AAA/Logs", isDirectory: true)
        let stray = crashes.appendingPathComponent("Points/ZZZ.xccrashpoint/Filters/Filter_ZZZ", isDirectory: true)
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: stray, withIntermediateDirectories: true)
        try Data("log".utf8).write(to: logs.appendingPathComponent("2026-12-19.crash"))
        try Data(#"{"analyticsPointName": "Chess: old"}"#.utf8).write(to: stray.appendingPathComponent("PointInfo.json"))
        // Requests and answers alternate; the newer answer's numbers win.
        let list = """
        {"recentItems": [
          {"page": {"pageIndex": 0}},
          {"lastAccess": "2026-12-21T10:00:00Z", "value": {"crashPoints": [
            {"analyticsPointIdentifier": "AAA", "analyticsPointName": "Chess: main", "uniqueDeviceCountFilteredWithTimePeriod": 10}]}},
          {"lastAccess": "2026-12-22T10:00:00Z", "value": {"crashPoints": [
            {"analyticsPointIdentifier": "AAA", "analyticsPointName": "Chess: main", "uniqueDeviceCountFilteredWithTimePeriod": 383,
             "uniqueDeviceCountFilteredForLast24Hours": 4, "platformSDKIdentifier": "com.apple.platform.iphoneos"},
            {"analyticsPointIdentifier": "BBB", "analyticsPointName": "CoreFoundation: __exceptionPreprocess", "uniqueDeviceCountFilteredWithTimePeriod": 203}]}}
        ]}
        """
        try Data(list.utf8).write(to: crashes.appendingPathComponent("ListablePoints.json"))
        let points = XcodeCrashPoint.all(folder: "com.example.chess", root: root)
        XCTAssertEqual(points.map(\.id), ["AAA", "BBB", "ZZZ"])
        XCTAssertEqual(points.map(\.devices), [383, 203, 0])
        XCTAssertEqual(points[0].devicesLastDay, 4)
        XCTAssertEqual(points.map(\.logs.count), [1, 0, 0])
        XCTAssertEqual(points[2].name, "Chess: old")
        XCTAssertEqual(XcodeCrashPoint.all(folder: "com.example.none", root: root), [])
    }

    func testTeamsFromXcodePreferences() {
        let preference: [String: Any] = ["A8E1": [
            ["teamID": "ABCDE12345", "teamName": "Example Ltd", "teamType": "Company", "isFreeProvisioningTeam": 0],
            ["teamID": "ZYXWV98765", "teamName": "Dev (Personal Team)", "teamType": "Personal Team", "isFreeProvisioningTeam": 1]
        ], "B7": [["teamID": "ABCDE12345", "teamName": "Example Ltd", "teamType": "Company"]]]
        let teams = XcodeTeam.teams(fromPreference: preference)
        XCTAssertEqual(teams.map(\.id), ["ABCDE12345", "ZYXWV98765"])
        XCTAssertEqual(teams.map(\.isFree), [false, true])
        XCTAssertEqual(XcodeTeam.teams(fromPreference: [:]), [])
    }

    func testProvisioningProfileInsideItsEnvelope() throws {
        func profile(_ body: String) -> ProvisioningProfile? {
            let plist = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict>\(body)</dict></plist>"
            return ProvisioningProfile.profile(at: URL(fileURLWithPath: "/tmp/a.mobileprovision"),
                                               data: Data([0x30, 0x82, 0xff]) + Data(plist.utf8) + Data([0x00, 0xa0, 0x82]))
        }
        let common = """
        <key>Name</key><string>Chess AppStore</string><key>UUID</key><string>ac09</string>
        <key>TeamIdentifier</key><array><string>ABCDE12345</string></array><key>TeamName</key><string>Example Ltd</string>
        <key>Platform</key><array><string>iOS</string></array><key>ExpirationDate</key><date>2020-01-01T00:00:00Z</date>
        """
        let store = try XCTUnwrap(profile(common + "<key>Entitlements</key><dict><key>application-identifier</key><string>ABCDE12345.com.example.chess</string><key>get-task-allow</key><false/></dict>"))
        XCTAssertEqual(store.appId, "com.example.chess")
        XCTAssertEqual(store.kind, "App Store")
        XCTAssertEqual(store.teamId, "ABCDE12345")
        XCTAssertTrue(store.isExpired)
        let development = try XCTUnwrap(profile(common + "<key>ProvisionedDevices</key><array><string>d1</string></array><key>Entitlements</key><dict><key>application-identifier</key><string>ABCDE12345.*</string><key>get-task-allow</key><true/></dict>"))
        XCTAssertEqual([development.kind, development.appId], ["Development", "*"])
        XCTAssertEqual(development.devices, 1)
        XCTAssertEqual(profile(common + "<key>ProvisionedDevices</key><array><string>d1</string></array>")?.kind, "Ad Hoc")
        XCTAssertEqual(profile(common + "<key>ProvisionsAllDevices</key><true/>")?.kind, "Enterprise")
        XCTAssertNil(ProvisioningProfile.profile(at: URL(fileURLWithPath: "/tmp/b"), data: Data("not a profile".utf8)))
    }

    func testSigningIdentitiesFromSecurity() {
        let hash = String(repeating: "A1", count: 20)
        let text = """
        Policy: Code Signing
          Matching identities
          1) \(hash) "Apple Development: Dev Name (ABCDE12345)"
          2) \(String(repeating: "B2", count: 20)) "Apple Distribution: Example Ltd (ABCDE12345)" (CSSMERR_TP_CERT_EXPIRED)
             2 identities found

          Valid identities only
          1) \(hash) "Apple Development: Dev Name (ABCDE12345)"
             1 valid identities found
        """
        let identities = SigningIdentity.identities(fromSecurity: text)
        XCTAssertEqual(identities.map(\.name), ["Apple Development: Dev Name (ABCDE12345)", "Apple Distribution: Example Ltd (ABCDE12345)"])
        XCTAssertEqual(identities.map(\.problem), ["", "CSSMERR_TP_CERT_EXPIRED"])
    }

    func testArchivesAndDevices() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("xcode-archives-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = root.appendingPathComponent("2026-12-01/Chess 01-12-2026, 10.00.xcarchive", isDirectory: true)
        try FileManager.default.createDirectory(at: archive.appendingPathComponent("dSYMs/Chess.app.dSYM"), withIntermediateDirectories: true)
        let info: [String: Any] = ["Name": "Chess", "CreationDate": Date(timeIntervalSince1970: 1_800_000_000),
                                   "ApplicationProperties": ["CFBundleIdentifier": "com.example.chess", "CFBundleShortVersionString": "8.18.0",
                                                             "CFBundleVersion": "237", "Team": "ABCDE12345"]]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: archive.appendingPathComponent("Info.plist"))
        let archives = XcodeArchive.all(root: root)
        XCTAssertEqual(archives.map(\.name), ["Chess"])
        XCTAssertEqual([archives[0].bundleId, archives[0].version, archives[0].build], ["com.example.chess", "8.18.0", "237"])
        XCTAssertEqual(archives[0].dSYMs, 1)

        let json = """
        {"result": {"devices": [{"hardwareProperties": {"marketingName": "iPhone 13", "platform": "iOS", "udid": "0000-1"},
          "deviceProperties": {"name": "Test phone", "osVersionNumber": "26.3"},
          "connectionProperties": {"pairingState": "paired", "tunnelState": "unavailable"}}]}}
        """
        let devices = XcodeDevice.devices(fromDeviceCtl: Data(json.utf8))
        XCTAssertEqual(devices, [XcodeDevice(name: "Test phone", model: "iPhone 13", platform: "iOS", osVersion: "26.3", udid: "0000-1",
                                             state: "unavailable", paired: true)])
        XCTAssertEqual(XcodeDevice.devices(fromDeviceCtl: Data("{}".utf8)), [])
    }

    func testSimulatorsAndRuntimesFromSimctl() {
        let devices = """
        {"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-26-5": [
            {"name": "iPhone 17", "udid": "U-2", "state": "Booted", "isAvailable": true},
            {"name": "iPad (A16)", "udid": "U-1", "state": "Shutdown", "isAvailable": true}],
          "com.apple.CoreSimulator.SimRuntime.watchOS-26-5": [{"name": "Apple Watch", "udid": "U-3", "state": "Shutdown", "isAvailable": false}]}}
        """
        let simulators = XcodeSimulator.simulators(fromSimctl: Data(devices.utf8))
        XCTAssertEqual(simulators.map(\.name), ["iPad (A16)", "iPhone 17", "Apple Watch"])
        XCTAssertEqual(simulators.map(\.runtime), ["iOS 26.5", "iOS 26.5", "watchOS 26.5"])
        XCTAssertEqual(simulators.map(\.isAvailable), [true, true, false])
        XCTAssertEqual(XcodeSimulator.simulators(fromSimctl: Data()), [])
        let runtimes = #"{"runtimes": [{"name": "tvOS 26.5", "version": "26.5", "buildversion": "23L470", "isAvailable": true}, {"name": "iOS 26.5", "version": "26.5", "buildversion": "23F77", "isAvailable": true}]}"#
        XCTAssertEqual(XcodeRuntime.runtimes(fromSimctl: Data(runtimes.utf8)).map(\.name), ["iOS 26.5", "tvOS 26.5"])
    }

    func testInstalledXcodeAndWhichIsSelected() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("xcode-install-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = root.appendingPathComponent("Xcode.app", isDirectory: true)
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": "26.6", "ProductBuildVersion": "17F113"], format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/version.plist"))
        let selected = try XCTUnwrap(XcodeInstall.install(at: app, selectedDeveloperDirectory: app.path + "/Contents/Developer"))
        XCTAssertEqual([selected.version, selected.build], ["26.6", "17F113"])
        XCTAssertTrue(selected.isSelected)
        XCTAssertEqual(XcodeInstall.install(at: app, selectedDeveloperDirectory: "/Library/Developer/CommandLineTools")?.isSelected, false)
        XCTAssertNil(XcodeInstall.install(at: root, selectedDeveloperDirectory: ""))
    }
}
