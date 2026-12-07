import Foundation

/// The unattended update install (spec §13.2, §8 "never silently stop working"). Unlike Gõ Nhanh's
/// restartToUpdate it checks the update before quitting, and its swap script always relaunches an app.
///
/// Order: `prepare` mounts the DMG read-only and `verify`s it (LeanKeys.app at the root, same bundle ID as the
/// running app, `codesign --verify --deep --strict` passes; for a silent install also the running app's designated
/// requirement); on failure it detaches and reports why, and the caller keeps running. `launchSwap` then starts
/// swap-update.sh; the caller quits only if that process started.
public enum SafeInstaller {
    public enum Verdict: Equatable {
        case valid(URL)
        case missingApp
        case wrongBundleID(found: String?)
        case codesignFailed
        /// Silent install only: the candidate is signed with a different identity than the running app.
        case differentIdentity
        /// Popover install only (spec §16.3): the candidate is ad-hoc signed or unsigned.
        case unstableSignature
        /// The candidate's version is not newer than the running app's (security audit MEDIUM-5): no downgrade, no
        /// reinstall of the same build.
        case notNewer(found: String?)
    }

    /// Outcome of `prepare`. `rejected` and `unmounted` have already detached the image.
    public enum Preparation {
        case prepared(Prepared)
        case rejected(Verdict)
        case unmounted
    }

    /// The checks `verify` runs, injectable for tests.
    public struct Checks {
        public var appExists: (URL) -> Bool
        public var bundleIdentifier: (URL) -> String?
        public var codesignValid: (URL) -> Bool
        /// True when the app satisfies the running app's designated requirement (UpdateInstallPolicy).
        public var sameIdentity: (URL) -> Bool
        /// How the candidate is signed (UpdateInstallPolicy.signature(of:)).
        public var signature: (URL) -> UpdateInstallPolicy.SignatureKind
        /// The candidate's CFBundleShortVersionString.
        public var version: (URL) -> String? = { url in
            NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
        }

        public init(appExists: @escaping (URL) -> Bool, bundleIdentifier: @escaping (URL) -> String?,
                    codesignValid: @escaping (URL) -> Bool, sameIdentity: @escaping (URL) -> Bool,
                    signature: @escaping (URL) -> UpdateInstallPolicy.SignatureKind = { UpdateInstallPolicy.signature(of: $0) })
        {
            self.appExists = appExists
            self.bundleIdentifier = bundleIdentifier
            self.codesignValid = codesignValid
            self.sameIdentity = sameIdentity
            self.signature = signature
        }

        public static let live = Checks(
            appExists: { url in
                var isDir: ObjCBool = false
                return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
            },
            bundleIdentifier: { url in
                NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))?["CFBundleIdentifier"] as? String
            },
            codesignValid: { url in
                SafeInstaller.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", url.path]).status == 0
            },
            sameIdentity: { url in UpdateInstallPolicy.candidateMatchesRunningIdentity(url) }
        )
    }

    /// A mounted, verified update.
    public struct Prepared {
        public let mountPoint: URL
        public let app: URL
    }

    /// Decides whether `<mountPoint>/<appName>.app` may replace the running app. Stops at the first failed check.
    /// A nil `expectedBundleID` (nothing to compare against) is a rejection. `requireSameIdentity` (silent installs)
    /// adds the designated-requirement check; `requireStableSignature` (popover installs) rejects an ad-hoc or unsigned
    /// candidate. Both run after codesign.
    /// `currentVersion` (the running app's), when given, requires a newer candidate.
    public static func verify(mountPoint: URL, appName: String, expectedBundleID: String?, checks: Checks,
                              requireSameIdentity: Bool = false, requireStableSignature: Bool = false,
                              currentVersion: String? = nil) -> Verdict
    {
        let app = mountPoint.appendingPathComponent("\(appName).app")
        guard checks.appExists(app) else { return .missingApp }
        let found = checks.bundleIdentifier(app)
        guard let expectedBundleID, found == expectedBundleID else { return .wrongBundleID(found: found) }
        guard checks.codesignValid(app) else { return .codesignFailed }
        if let currentVersion {
            let found = checks.version(app)
            guard let found, isNewer(found, than: currentVersion) else { return .notNewer(found: found) }
        }
        if requireStableSignature, !UpdateInstallPolicy.installsSilently(signature: checks.signature(app)) {
            return .unstableSignature
        }
        if requireSameIdentity, !checks.sameIdentity(app) { return .differentIdentity }
        return .valid(app)
    }

    /// Whether `candidate` is a higher semver version than `current` ("1.10" > "1.9", "1.2.0" == "1.2",
    /// "1.15.0-pre.2" > "1.15.0-pre.1", "1.15.0" > "1.15.0-pre.2"). A leading "v" and build metadata ("+...") are
    /// stripped; anything whose core is not made of non-negative integers is never newer.
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        struct Parsed {
            let core: [Int]
            let prerelease: [String]?
        }
        func parse(_ v: String) -> Parsed? {
            var trimmed = v
            if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") { trimmed = String(trimmed.dropFirst()) }
            if let plus = trimmed.firstIndex(of: "+") { trimmed = String(trimmed[..<plus]) }
            let corePart: Substring
            let prePart: [String]?
            if let dash = trimmed.firstIndex(of: "-") {
                corePart = trimmed[..<dash]
                let rest = trimmed[trimmed.index(after: dash)...]
                guard !rest.isEmpty else { return nil }
                let ids = rest.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
                guard !ids.contains(where: \.isEmpty) else { return nil }
                prePart = ids
            } else {
                corePart = trimmed[...]
                prePart = nil
            }
            let numbers = corePart.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
            guard !numbers.isEmpty, numbers.allSatisfy({ ($0 ?? -1) >= 0 }) else { return nil }
            return Parsed(core: numbers.map { $0! }, prerelease: prePart)
        }
        guard let a = parse(candidate), let b = parse(current) else { return false }
        for i in 0 ..< max(a.core.count, b.core.count) {
            let x = i < a.core.count ? a.core[i] : 0
            let y = i < b.core.count ? b.core[i] : 0
            if x != y { return x > y }
        }
        switch (a.prerelease, b.prerelease) {
        case (nil, nil): return false
        case (nil, .some): return true   // 1.15.0 > 1.15.0-pre.2
        case (.some, nil): return false  // 1.15.0-pre.2 < 1.15.0
        case let (.some(pa), .some(pb)):
            for i in 0 ..< min(pa.count, pb.count) {
                if pa[i] == pb[i] { continue }
                switch (Int(pa[i]), Int(pb[i])) {
                case let (.some(na), .some(nb)): return na > nb
                case (.some, nil): return false  // numeric < alphanumeric (SemVer §11.4.3)
                case (nil, .some): return true
                case (nil, nil): return pa[i] > pb[i]
                }
            }
            return pa.count > pb.count
        }
    }

    /// Current CPU architecture string used to prefer matching DMG assets.
    public static var currentArchitecture: String {
        #if arch(arm64)
            return "arm64"
        #elseif arch(x86_64)
            return "x86_64"
        #else
            return ""
        #endif
    }

    /// Picks the best trusted `.dmg` asset from a release: prefers an explicit match for `arch`, then a universal or
    /// arch-neutral DMG, and avoids assets explicitly built only for a different architecture.
    public static func preferredDMGAsset(from assets: [(name: String, url: URL)],
                                         arch: String = currentArchitecture) -> URL?
    {
        let valid = assets.filter {
            $0.name.lowercased().hasSuffix(".dmg") && isTrustedDownloadURL($0.url)
        }
        guard !valid.isEmpty else { return nil }
        let armTokens = ["arm64", "aarch64", "apple-silicon", "applesilicon"]
        let x86Tokens = ["x86_64", "x64", "amd64", "intel"]
        let ownTokens: [String]
        let otherTokens: [String]
        switch arch.lowercased() {
        case "arm64", "aarch64":
            ownTokens = armTokens
            otherTokens = x86Tokens
        case "x86_64", "x64", "intel":
            ownTokens = x86Tokens
            otherTokens = armTokens
        default:
            ownTokens = []
            otherTokens = []
        }
        func containsAny(_ lower: String, _ tokens: [String]) -> Bool {
            tokens.contains { lower.contains($0) }
        }
        if !ownTokens.isEmpty, let match = valid.first(where: {
            let lower = $0.name.lowercased()
            return containsAny(lower, ownTokens) && !containsAny(lower, otherTokens)
        }) {
            return match.url
        }
        if let universal = valid.first(where: { $0.name.lowercased().contains("universal") }) {
            return universal.url
        }
        if let neutral = valid.first(where: { !containsAny($0.name.lowercased(), otherTokens) }) {
            return neutral.url
        }
        return nil
    }

    /// Whether the folder containing `installedApp` can be written to (fails on mounted DMGs or read-only folders),
    /// checked before quitting to run `swap-update.sh`.
    public static func isParentDirectoryWritable(for installedApp: URL) -> Bool {
        let parent = installedApp.deletingLastPathComponent()
        return FileManager.default.isWritableFile(atPath: parent.path)
    }

    /// Hosts a release asset may come from: GitHub, and the storage it redirects downloads to.
    static let trustedDownloadHosts: Set<String> = [
        "github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com",
    ]

    /// Whether an update may be downloaded from `url` (security audit MEDIUM-5): HTTPS to a GitHub host, no user info.
    public static func isTrustedDownloadURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              let host = url.host?.lowercased() else { return false }
        return trustedDownloadHosts.contains(host)
    }

    /// The one place a downloaded update is kept. A pending path restored from the preferences (which any process of
    /// the same user can write) must be this file, or it is ignored.
    public static let updateSubdirectory = "io.github.anlvdt.leankeys"
    public static let updateFileName = "LeanKeys-update.dmg"

    public static func updateDirectory(in caches: URL) -> URL {
        caches.appendingPathComponent(updateSubdirectory, isDirectory: true)
    }

    public static func updateFileURL(in caches: URL) -> URL {
        updateDirectory(in: caches).appendingPathComponent(updateFileName)
    }

    @discardableResult
    public static func prepareUpdateDirectory(in caches: URL) throws -> URL {
        let dir = updateDirectory(in: caches)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        return dir
    }

    public static func isExpectedUpdatePath(_ path: String, caches: URL) -> Bool {
        let expected = updateFileURL(in: caches).standardizedFileURL.path
        return URL(fileURLWithPath: path).standardizedFileURL.path == expected
    }

    /// A 2xx HTTP response, or a non-HTTP one (nothing to reject). An error page saved as the DMG fails here.
    public static func isSuccessfulDownload(_ response: URLResponse?) -> Bool {
        guard let response else { return false }
        guard let http = response as? HTTPURLResponse else { return true }
        return (200 ..< 300).contains(http.statusCode)
    }

    /// The swap script shipped in the kit's resources.
    public static var swapScriptURL: URL? {
        Bundle.module.url(forResource: "swap-update", withExtension: "sh")
    }

    /// Mounts `dmg` read-only and verifies it. Blocking (hdiutil, codesign): call off the main thread.
    /// On any failure the image is detached, the reason is logged, and the outcome says which check failed.
    public static func prepare(dmg: URL, appName: String, expectedBundleID: String?, requireSameIdentity: Bool = false,
                               requireStableSignature: Bool = false, currentVersion: String? = nil,
                               checks: Checks = .live) -> Preparation
    {
        guard let mount = mount(dmg) else {
            log("could not mount \(dmg.path)")
            return .unmounted
        }
        let verdict = verify(mountPoint: mount, appName: appName, expectedBundleID: expectedBundleID, checks: checks,
                             requireSameIdentity: requireSameIdentity, requireStableSignature: requireStableSignature,
                             currentVersion: currentVersion)
        guard case let .valid(app) = verdict else {
            log("rejected update \(dmg.path): \(verdict)")
            detach(mount)
            return .rejected(verdict)
        }
        return .prepared(Prepared(mountPoint: mount, app: app))
    }

    /// Starts the swap script for `prepared` (it waits for `pid` to exit). Returns false, with the image detached,
    /// if the script could not be started; the caller must then keep running.
    public static func launchSwap(_ prepared: Prepared, dmg: URL, installedApp: URL,
                                  pid: Int32 = ProcessInfo.processInfo.processIdentifier) -> Bool
    {
        // Run a copy: the bundle holding the original is about to be replaced.
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("leankeys-swap-\(UUID().uuidString).sh")
        do {
            guard let source = swapScriptURL else { throw CocoaError(.fileNoSuchFile) }
            try? FileManager.default.removeItem(at: script)
            try FileManager.default.copyItem(at: source, to: script)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [script.path, prepared.app.path, installedApp.path, prepared.mountPoint.path, dmg.path, String(pid)]
            try process.run()
            return true
        } catch {
            log("could not start the swap script: \(error)")
            detach(prepared.mountPoint)
            return false
        }
    }

    public static func detach(_ mountPoint: URL) {
        _ = run("/usr/bin/hdiutil", ["detach", mountPoint.path, "-quiet"])
    }

    // MARK: - Private

    private static func mount(_ dmg: URL) -> URL? {
        let result = run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-noautoopen", "-plist"])
        guard result.status == 0,
              let plist = try? PropertyListSerialization.propertyList(from: result.output, format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]],
              let path = entities.compactMap({ $0["mount-point"] as? String }).first
        else { return nil }
        return URL(fileURLWithPath: path)
    }

    static func run(_ tool: String, _ arguments: [String]) -> (status: Int32, output: Data) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return (-1, Data()) }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, output)
    }

    private static func log(_ message: String) {
        NSLog("[LeanKeys] update: \(message)")
    }
}
