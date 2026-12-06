import AppKit
import Foundation

/// Scans both currently running regular apps and installed `.app` bundles on disk
/// so the Per-App compatibility picker works even for apps not currently open.
public struct InstalledAppEntry: Identifiable, Equatable {
    public let bundleID: String
    public let name: String
    public let isRunning: Bool
    public let bundleURL: URL?

    public var id: String { bundleID }

    public init(bundleID: String, name: String, isRunning: Bool, bundleURL: URL? = nil) {
        self.bundleID = bundleID
        self.name = name
        self.isRunning = isRunning
        self.bundleURL = bundleURL
    }
}

public enum InstalledAppsScanner {
    public static var defaultApplicationDirectories: [URL] {
        let homeApps = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        return [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            homeApps,
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
        ]
    }

    /// Collects selectable apps excluding `excludedBundleIDs` and `selfBundleID`.
    /// Running regular apps are included first-class, supplemented by installed `.app` bundles.
    public static func collect(
        excluding excludedBundleIDs: Set<String>,
        selfBundleID: String? = Bundle.main.bundleIdentifier,
        runningApps: [InstalledAppEntry] = runningRegularApps(),
        appDirectories: [URL] = defaultApplicationDirectories,
        fileManager: FileManager = .default
    ) -> [InstalledAppEntry] {
        var byID: [String: InstalledAppEntry] = [:]

        for app in runningApps {
            guard app.bundleID != selfBundleID, !excludedBundleIDs.contains(app.bundleID) else { continue }
            byID[app.bundleID] = app
        }

        for dir in appDirectories {
            scanDirectory(dir, maxDepth: 2, fileManager: fileManager) { url in
                guard let bundle = Bundle(url: url),
                      let bid = bundle.bundleIdentifier,
                      bid != selfBundleID,
                      !excludedBundleIDs.contains(bid),
                      byID[bid] == nil
                else { return }
                let info = bundle.infoDictionary
                let name = (info?["CFBundleDisplayName"] as? String)
                    ?? (info?["CFBundleName"] as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                byID[bid] = InstalledAppEntry(bundleID: bid, name: name, isRunning: false, bundleURL: url)
            }
        }

        return byID.values.sorted { lhs, rhs in
            if lhs.isRunning != rhs.isRunning { return lhs.isRunning }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    public static func runningRegularApps() -> [InstalledAppEntry] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
            .compactMap { app in
                guard let bid = app.bundleIdentifier else { return nil }
                let name = app.localizedName ?? bid.components(separatedBy: ".").last ?? bid
                return InstalledAppEntry(bundleID: bid, name: name, isRunning: true, bundleURL: app.bundleURL)
            }
    }

    private static func scanDirectory(
        _ dir: URL,
        maxDepth: Int,
        fileManager: FileManager,
        visitApp: (URL) -> Void
    ) {
        guard maxDepth > 0,
              let contents = try? fileManager.contentsOfDirectory(
                  at: dir,
                  includingPropertiesForKeys: [.isDirectoryKey],
                  options: [.skipsHiddenFiles]
              )
        else { return }

        for item in contents {
            if item.pathExtension.caseInsensitiveCompare("app") == .orderedSame {
                visitApp(item)
                continue
            }
            let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                scanDirectory(item, maxDepth: maxDepth - 1, fileManager: fileManager, visitApp: visitApp)
            }
        }
    }
}
