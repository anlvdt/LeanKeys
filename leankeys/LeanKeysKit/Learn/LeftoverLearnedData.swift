import Foundation

/// Data removed features left behind, deleted at launch. Nothing reads them any more, and the settings cards that
/// could erase them are gone, so they would otherwise stay forever with no way to delete them from the app:
/// - the name learner's `learned-names.bin` (removed on 2026-12-06);
/// - "Từ giữ nguyên", the pinned words in `undo-rules.bin` (removed on 2026-12-07 with every automatic fix);
/// - the switches of the features removed on 2026-12-07.
public enum LeftoverLearnedData {
    private static var supportFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/LeanKeys")
    }

    /// The phrase learner's old `learn.bin` and its key files.
    static var learnURL: URL { KeychainEncryptedFileStore.defaultURL }
    /// `learned-names.bin` and its key files (`<file>.aes-gcm.key`, `<file>.hmac-sha256.key`).
    static var namesURL: URL { supportFolder.appendingPathComponent("learned-names.bin") }
    /// The pinned words ("Từ giữ nguyên") and their key files.
    static var pinnedWordsURL: URL { supportFolder.appendingPathComponent("undo-rules.bin") }

    /// UserDefaults keys of removed switches. "LeanKeys.autoFix" is not here: it now stores "Kiểm tra chính tả".
    static let removedSettingKeys = [
        "LeanKeys.engine", "LeanKeys.autoSwitch", "LeanKeys.advancedTelex", "LeanKeys.doubleKeyFix",
    ]

    /// Deletes the leftovers off the calling thread. Idempotent: nothing to do once they are gone.
    public static func removeInBackground() {
        forgetRemovedSettings(in: .standard)
        DispatchQueue.global(qos: .utility).async {
            removeStore(at: learnURL, keychainService: "io.github.anlvdt.leankeys.learn")
            removeStore(at: namesURL, keychainService: "io.github.anlvdt.leankeys.names")
            removeStore(at: pinnedWordsURL, keychainService: "io.github.anlvdt.leankeys.undo")
            let fm = FileManager.default
            if let contents = try? fm.contentsOfDirectory(atPath: supportFolder.path), contents.isEmpty {
                try? fm.removeItem(at: supportFolder)
            }
        }
    }

    static func forgetRemovedSettings(in defaults: UserDefaults) {
        for key in removedSettingKeys { defaults.removeObject(forKey: key) }
    }

    /// Deletes the store at `url`, its key files and its legacy keychain items. Returns false if something could not
    /// be removed (tried again at the next launch).
    @discardableResult
    static func removeStore(at url: URL, keychainService: String) -> Bool {
        do {
            try KeychainEncryptedFileStore(url: url, keychainService: keychainService).erase()
            return true
        } catch {
            NSLog("[LeanKeys] leftover \(url.lastPathComponent) not removed, will retry next launch: \(error)")
            return false
        }
    }
}
