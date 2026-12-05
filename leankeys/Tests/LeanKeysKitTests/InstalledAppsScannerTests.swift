import XCTest
@testable import LeanKeysKit

final class InstalledAppsScannerTests: XCTestCase {
    func testCollectMergesRunningAndDiskAppsDeduplicatesAndExcludes() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("InstalledAppsScannerTests.\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        try makeFakeApp(at: tmp.appendingPathComponent("Cursor.app"), bundleID: "com.todesktop.230313mzl4w4u92", name: "Cursor")
        try makeFakeApp(at: tmp.appendingPathComponent("Slack.app"), bundleID: "com.tinyspeck.slackmacgap", name: "Slack")
        try makeFakeApp(at: tmp.appendingPathComponent("LeanKeys.app"), bundleID: "io.github.anlvdt.leankeys", name: "LeanKeys")
        try makeFakeApp(at: tmp.appendingPathComponent("Excluded.app"), bundleID: "com.example.excluded", name: "Excluded")

        let running = [
            InstalledAppEntry(bundleID: "com.todesktop.230313mzl4w4u92", name: "Cursor", isRunning: true),
            InstalledAppEntry(bundleID: "com.apple.Notes", name: "Notes", isRunning: true),
        ]

        let result = InstalledAppsScanner.collect(
            excluding: ["com.example.excluded"],
            selfBundleID: "io.github.anlvdt.leankeys",
            runningApps: running,
            appDirectories: [tmp]
        )

        XCTAssertEqual(result.map(\.bundleID), [
            "com.todesktop.230313mzl4w4u92",
            "com.apple.Notes",
            "com.tinyspeck.slackmacgap",
        ])
        XCTAssertTrue(result[0].isRunning)
        XCTAssertTrue(result[1].isRunning)
        XCTAssertFalse(result[2].isRunning)
    }

    private func makeFakeApp(at url: URL, bundleID: String, name: String) throws {
        let contents = url.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": bundleID,
            "CFBundleDisplayName": name,
            "CFBundlePackageType": "APPL",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
    }
}
