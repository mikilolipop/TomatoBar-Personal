import Foundation

enum FocusStoreError: Error {
    /// A pre-v1.1 file is still the only copy of the user's history and its backup could
    /// not be written. Saving would overwrite that sole original, so the write is refused.
    case legacyBackupUnavailable
    /// A pre-v1.7 file is still the only copy of the user's history and its backup could
    /// not be written before schemaVersion 2 persistence.
    case preV17BackupUnavailable
}

struct FocusStore {
    let url: URL
    /// Reference box so load()/save() stay non-mutating while sharing flags across the
    /// copies TBTimer holds. Modern files pay no extra I/O on save().
    private final class BackupGuard {
        var pendingLegacyBackup = false
        var pendingPreV17Backup = false
    }
    private let backupGuard = BackupGuard()

    init(url: URL? = nil) {
        self.url = url ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TomatoBarPersonal", isDirectory: true)
            .appendingPathComponent("sessions.json")
    }

    var legacyBackupURL: URL {
        url.deletingLastPathComponent().appendingPathComponent("sessions.pre-v1.1.json")
    }

    var preV17BackupURL: URL {
        url.deletingLastPathComponent().appendingPathComponent("sessions.pre-v1.7.json")
    }

    /// True while a loaded pre-v1.1 file still lacks a valid backup; save() must create
    /// one before it may overwrite `url`.
    var pendingLegacyBackup: Bool { backupGuard.pendingLegacyBackup }
    var pendingPreV17Backup: Bool { backupGuard.pendingPreV17Backup }

    /// A backup counts only as a non-empty regular file: a missing path, a 0-byte leftover
    /// or a directory squatting on the name would all leave the original unprotected.
    private func hasValidBackup(at backupURL: URL) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: backupURL.path, isDirectory: &isDir),
              !isDir.boolValue,
              let attributes = try? FileManager.default.attributesOfItem(atPath: backupURL.path),
              let size = attributes[.size] as? NSNumber
        else { return false }
        return size.int64Value > 0
    }

    func load() throws -> FocusState {
        guard FileManager.default.fileExists(atPath: url.path) else {
            backupGuard.pendingLegacyBackup = false
            backupGuard.pendingPreV17Backup = false
            return FocusState()
        }
        let data = try Data(contentsOf: url)
        let needsLegacyBackupCheck = !hasValidBackup(at: legacyBackupURL)
        let needsPreV17BackupCheck = !hasValidBackup(at: preV17BackupURL)
        let decoder = JSONDecoder()
        let tracker = LegacyDecodeTracker()
        if needsLegacyBackupCheck || needsPreV17BackupCheck {
            decoder.userInfo[.legacyDecodeTracker] = tracker
        }
        let state = try decoder.decode(FocusState.self, from: data)
        // Keep an untouched copy before the first tagged-format save. A failed backup must
        // not block reading (the file itself is fine), but it arms save() to retry the
        // backup first and refuse to overwrite the sole original until one exists.
        if needsLegacyBackupCheck && tracker.sawUntaggedRecord {
            do {
                try data.write(to: legacyBackupURL, options: .atomic)
                backupGuard.pendingLegacyBackup = !hasValidBackup(at: legacyBackupURL)
            } catch {
                backupGuard.pendingLegacyBackup = true
            }
        } else {
            backupGuard.pendingLegacyBackup = false
        }
        if needsPreV17BackupCheck && tracker.sawPreV17Schema {
            do {
                try data.write(to: preV17BackupURL, options: .atomic)
                backupGuard.pendingPreV17Backup = !hasValidBackup(at: preV17BackupURL)
            } catch {
                backupGuard.pendingPreV17Backup = true
            }
        } else {
            backupGuard.pendingPreV17Backup = false
        }
        return state
    }

    private func ensureBackup(armed: inout Bool, at backupURL: URL, error backupError: FocusStoreError) throws {
        guard armed else { return }
        if !hasValidBackup(at: backupURL) && FileManager.default.fileExists(atPath: url.path) {
            let originalData = try Data(contentsOf: url)
            do {
                try originalData.write(to: backupURL, options: .atomic)
            } catch {
                throw backupError
            }
            guard hasValidBackup(at: backupURL) else { throw backupError }
        }
        armed = false
    }

    func save(_ state: FocusState) throws {
        try ensureBackup(armed: &backupGuard.pendingLegacyBackup, at: legacyBackupURL, error: .legacyBackupUnavailable)
        try ensureBackup(armed: &backupGuard.pendingPreV17Backup, at: preV17BackupURL, error: .preV17BackupUnavailable)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var normalized = state
        normalized.schemaVersion = max(state.schemaVersion, FocusState.currentSchemaVersion)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(normalized).write(to: url, options: .atomic)
    }
}
