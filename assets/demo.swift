// Draws assets/demo.gif: runs the real command on a made-up home folder and renders what it
// printed as a terminal session.
//
//   swift build -c release
//   swift assets/demo.swift "$(swift build -c release --show-bin-path)" assets/demo.gif
//
// Nothing of this Mac is in the picture: XCODE_TOOLS_HOME points the command at a folder
// this script fills with made-up apps, crashes and profiles, in the layout Xcode uses. The
// only thing changed in the output is that folder's path, shown as ~.

import AppKit
import ImageIO
import UniformTypeIdentifiers

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    print("usage: swift assets/demo.swift <folder of the built command> <output.gif>")
    exit(2)
}
let binFolder = URL(fileURLWithPath: arguments[1]).standardizedFileURL.path
let output = URL(fileURLWithPath: arguments[2])

// MARK: The made-up home

let home = FileManager.default.temporaryDirectory.appendingPathComponent("xcode-tools-demo-\(UUID().uuidString)", isDirectory: true)
defer { try? FileManager.default.removeItem(at: home) }

func write(_ object: Any, _ path: String) throws {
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

let products = "Library/Developer/Xcode/Products"
for (bundle, name, id, version) in [("com.example.chess", "Chess Clash", "111", "8.18.0"),
                                    ("com.example.pool", "Pool Stars", "222", "3.2.1"),
                                    ("com.example.words", "Word Garden", "333", "1.4.0")] {
    try write(["name": name, "identifier": ["bundleIdentifier": bundle],
               "productVersions": [["version": version, "adamId": id, "platformSDKIdentifier": "com.apple.platform.iphoneos"]]],
              "\(products)/\(bundle)/Info.json")
}
try write(["lastRefresh": "2026-12-22T11:46:00Z"], "\(products)/com.example.chess/EnabledRedistributionPlatforms.json")
let points: [(id: String, name: String, devices: Int, logs: Int)] = [
    ("Aq3xT9LmPz7KdRw2VbNcY1", "ChessClash: BoardScene.update(_:) + 164", 412, 2),
    ("Bk8WnE4sHj2UoXf6ZtGqM5", "CoreFoundation: __exceptionPreprocess + 164", 187, 1),
    ("Cv1RyD7aLp0SiJe3NmKbT8", "ChessClash: MoveList.append(_:) + 52", 95, 0),
]
try write(["recentItems": [["page": ["pageIndex": 0]], ["lastAccess": "2026-12-22T10:00:00Z", "value": ["crashPoints": points.map {
    ["analyticsPointIdentifier": $0.id, "analyticsPointName": $0.name, "uniqueDeviceCountFilteredWithTimePeriod": $0.devices] as [String: Any]
}]]]], "\(products)/com.example.chess/Crashes/ListablePoints.json")
for point in points {
    for day in 0..<point.logs {
        try write("Incident Identifier: 00000000-0000-0000-0000-00000000000\(day)\nProcess: ChessClash\nException Type: EXC_BREAKPOINT (SIGTRAP)\n",
                  "\(products)/com.example.chess/Crashes/Points/\(point.id).xccrashpoint/Filters/Filter/Logs/2026-12-\(20 + day).crash")
    }
}
let hang = "\(products)/com.example.chess/8.18.0 (237)/Hangs/AppStore/h1.xchangpoint"
try write(["hangPointName": "ChessClash: OpeningBook.load()", "sourceFileName": "OpeningBook.swift", "sourceFileLineNumber": 48,
           "identifier": ["version": "8.18.0", "build": "237"]], "\(hang)/Info.json")
try write(["hangPercentage": 21, "occurrenceCount": 8], "\(hang)/DistributionInfos/all/Info.json")
try write("{}", "\(hang)/DistributionInfos/all/Logs/a.xchanglog")

func profile(_ name: String, _ uuid: String, _ appId: String, expires: String) -> String {
    "\u{30}\u{01}<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict><key>Name</key><string>\(name)</string>"
        + "<key>UUID</key><string>\(uuid)</string><key>TeamIdentifier</key><array><string>ABCDE12345</string></array>"
        + "<key>TeamName</key><string>Example Ltd</string><key>Platform</key><array><string>iOS</string></array>"
        + "<key>ExpirationDate</key><date>\(expires)</date><key>Entitlements</key><dict><key>application-identifier</key>"
        + "<string>ABCDE12345.\(appId)</string><key>get-task-allow</key><false/></dict></dict></plist>\u{02}"
}
let profiles = "Library/Developer/Xcode/UserData/Provisioning Profiles"
try write(profile("Chess Clash App Store", "11111111-aaaa-4bbb-8ccc-000000000001", "com.example.chess", expires: "2027-09-01T00:00:00Z"),
          "\(profiles)/11111111-aaaa-4bbb-8ccc-000000000001.mobileprovision")
try write(profile("Pool App Store", "11111111-aaaa-4bbb-8ccc-000000000002", "com.example.pool", expires: "2026-03-01T00:00:00Z"),
          "\(profiles)/11111111-aaaa-4bbb-8ccc-000000000002.mobileprovision")
let homePaths = ["/private" + home.resolvingSymlinksInPath().path, "/private" + home.path, home.resolvingSymlinksInPath().path, home.path]

func shell(_ command: String) -> [String] {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", command + " 2>&1"]
    process.currentDirectoryURL = home
    process.environment = ["PATH": "\(binFolder):/usr/bin:/bin", "XCODE_TOOLS_HOME": home.path]
    let pipe = Pipe()
    process.standardOutput = pipe
    try! process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    var text = String(decoding: data, as: UTF8.self)
    for path in homePaths { text = text.replacingOccurrences(of: path, with: "~") }
    var lines = text.components(separatedBy: "\n")
    if lines.last == "" { lines.removeLast() }
    return lines
}

let commands = [
    "xcode-tools apps",
    "xcode-tools crashes chess",
    "xcode-tools logs chess --print",
    "xcode-tools hangs chess",
    "xcode-tools profiles --expired",
    "xcode-tools sync chess --dry-run --json",
]

// MARK: Drawing

let columns = 106, rows = 31
let font = NSFont(name: "Menlo", size: 13) ?? .monospacedSystemFont(ofSize: 13, weight: .regular)
let cell = NSSize(width: ("M" as NSString).size(withAttributes: [.font: font]).width, height: 18)
let padding: CGFloat = 16, titleBar: CGFloat = 30
let size = NSSize(width: (CGFloat(columns) * cell.width + padding * 2).rounded(.up),
                  height: CGFloat(rows) * cell.height + padding * 2 + titleBar)

func colour(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
let background = colour(0x0D1117), bar = colour(0x161B22), plain = colour(0xC9D1D9)
let bright = colour(0xFFFFFF), green = colour(0x3FB950), blue = colour(0x79C0FF)

struct Line {
    var prompt = false
    var text: String
    var heading = false
}

func frame(_ lines: [Line], cursor: Bool) -> CGImage {
    let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    background.setFill()
    NSRect(origin: .zero, size: size).fill()
    bar.setFill()
    NSRect(x: 0, y: size.height - titleBar, width: size.width, height: titleBar).fill()
    for (index, dot) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
        colour(UInt32(dot)).setFill()
        NSBezierPath(ovalIn: NSRect(x: 14 + CGFloat(index) * 20, y: size.height - titleBar / 2 - 6, width: 12, height: 12)).fill()
    }

    let shown = Array(lines.suffix(rows))
    for (row, line) in shown.enumerated() {
        let y = size.height - titleBar - padding - CGFloat(row + 1) * cell.height + 3
        var x = padding
        if line.prompt {
            ("$ " as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: green])
            x += cell.width * 2
        }
        let text = String(line.text.prefix(columns - (line.prompt ? 2 : 0)))
        let ink = line.prompt ? bright : (line.heading ? blue : plain)
        (text as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: ink])
        if cursor, row == shown.count - 1 {
            plain.setFill()
            NSRect(x: x + CGFloat(text.count) * cell.width, y: y - 2, width: cell.width, height: cell.height - 2).fill()
        }
    }
    return context.makeImage()!
}

// MARK: The session

var frames: [(image: CGImage, seconds: Double)] = []
var lines: [Line] = []

for command in commands {
    lines.append(Line(prompt: true, text: ""))
    frames.append((frame(lines, cursor: true), 0.5))
    var typed = ""
    for character in command {
        typed.append(character)
        guard typed.count % 2 == 0 || typed.count == command.count else { continue }
        lines[lines.count - 1].text = typed
        frames.append((frame(lines, cursor: true), 0.05))
    }
    frames[frames.count - 1].seconds = 0.5
    let printed = shell(command)
    let isTable = !printed.isEmpty && printed[0] == printed[0].uppercased() && printed[0].contains("  ")
    for (index, text) in printed.enumerated() {
        lines.append(Line(text: text, heading: isTable && index == 0))
    }
    frames.append((frame(lines, cursor: false), 2.6))
}
lines.append(Line(prompt: true, text: ""))
frames.append((frame(lines, cursor: true), 4))

let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
for item in frames {
    CGImageDestinationAddImage(destination, item.image, [
        kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: item.seconds, kCGImagePropertyGIFDelayTime: item.seconds]
    ] as CFDictionary)
}
guard CGImageDestinationFinalize(destination) else {
    print("could not write \(output.path)")
    exit(1)
}
print("\(output.path): \(frames.count) frames, \(Int(size.width))x\(Int(size.height))")
