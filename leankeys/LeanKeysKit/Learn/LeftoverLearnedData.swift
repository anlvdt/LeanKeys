import Foundation

/// Data a removed learner left on disk, deleted at launch. The name learner (spec 17.1.3) was removed on 2026-12-06
/// together with the settings card that could erase it, so the names it recorded would otherwise stay forever with no
/// way to delete them from the app. Nothing reads them any more.
public enum LeftoverLearnedData {
    /// `learned-names.bin` and its key files (`<file>.aes-gcm.key`, `<file>.hmac-sha256.key`).
    static var namesURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/LeanKeys/learned-names.bin")
    }

    /// Deletes the learned names off the calling thread. Idempotent: nothing to do once the files are gone.
    public static func removeInBackground() {
        DispatchQueue.global(qos: .utility).async { removeNames(at: namesURL) }
    }

    /// Deletes the store at `url` and its key files. Returns false if a file could not be removed (tried again at
    /// the next launch). Only the files: the names' keys never lived in the login keychain (they came after 1.3).
    @discardableResult
    static func removeNames(at url: URL) -> Bool {
        do {
            try KeychainEncryptedFileStore(url: url, keychainService: "io.github.anlvdt.leankeys.names").erase()
            return true
        } catch {
            NSLog("[LeanKeys] leftover learned names not removed, will retry next launch: \(error)")
            return false
        }
    }
}
