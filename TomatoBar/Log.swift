import Foundation

enum FocusStoreError: Error {
    /// A pre-v1.1 file is still the only copy of the user's history and its backup could
    /// not be written. Saving would overwrite that sole original, so the write is refused.
    case legacyBackupUnavailable
}

struct FocusStore {
    let url: URL
    /// Reference box so load()/save() stay non-mutating while sharing one flag across the
    /// copies TBTimer holds. Only a pre-v1.1 file whose backup failed ever sets it, so
    /// v1.1+ databases pay no extra I/O on save().
    private final class BackupGuard { var pendingLegacyBackup = false }
    private let backupGuard = BackupGuard()

    init(url: URL? = nil) {
        self.url = url ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TomatoBarPersonal", isDirectory: true)
            .appendingPathComponent("sessions.json")
    }

    var legacyBackupURL: URL {
        url.deletingLastPathComponent().appendingPathComponent("sessions.pre-v1.1.json")
    }

    /// True while a loaded pre-v1.1 file still lacks a valid backup; save() must create
    /// one before it may overwrite `url`.
    var pendingLegacyBackup: Bool { backupGuard.pendingLegacyBackup }

    /// A backup counts only as a non-empty regular file: a missing path, a 0-byte leftover
    /// or a directory squatting on the name would all leave the original unprotected.
    private func hasValidLegacyBackup() -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: legacyBackupURL.path, isDirectory: &isDir),
              !isDir.boolValue,
              let attributes = try? FileManager.default.attributesOfItem(atPath: legacyBackupURL.path),
              let size = attributes[.size] as? NSNumber
        else { return false }
        return size.int64Value > 0
    }

    func load() throws -> FocusState {
        guard FileManager.default.fileExists(atPath: url.path) else {
            backupGuard.pendingLegacyBackup = false
            return FocusState()
        }
        let data = try Data(contentsOf: url)
        let needsBackupCheck = !hasValidLegacyBackup()
        let decoder = JSONDecoder()
        let tracker = LegacyDecodeTracker()
        if needsBackupCheck {
            decoder.userInfo[.legacyDecodeTracker] = tracker
        }
        let state = try decoder.decode(FocusState.self, from: data)
        // Keep an untouched copy before the first tagged-format save. A failed backup must
        // not block reading (the file itself is fine), but it arms save() to retry the
        // backup first and refuse to overwrite the sole original until one exists.
        if needsBackupCheck && tracker.sawUntaggedRecord {
            do {
                try data.write(to: legacyBackupURL, options: .atomic)
                backupGuard.pendingLegacyBackup = !hasValidLegacyBackup()
            } catch {
                backupGuard.pendingLegacyBackup = true
            }
        } else {
            backupGuard.pendingLegacyBackup = false
        }
        return state
    }

    func save(_ state: FocusState) throws {
        if backupGuard.pendingLegacyBackup {
            if !hasValidLegacyBackup() && FileManager.default.fileExists(atPath: url.path) {
                let originalData = try Data(contentsOf: url)
                try originalData.write(to: legacyBackupURL, options: .atomic)
                guard hasValidLegacyBackup() else { throw FocusStoreError.legacyBackupUnavailable }
            }
            backupGuard.pendingLegacyBackup = false
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(state).write(to: url, options: .atomic)
    }
}
