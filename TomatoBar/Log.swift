import Darwin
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

    private enum BackupKind {
        case preV11
        case preV17
    }

    /// A backup counts only as a non-symlink regular file whose bytes match the unmigrated
    /// source bytes AND decode cleanly with the expected legacy provenance.
    private func hasValidBackup(
        at backupURL: URL,
        kind: BackupKind,
        matchingSourceBytes sourceBytes: Data
    ) -> Bool {
        guard !sourceBytes.isEmpty else { return false }
        let fd = open(backupURL.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }

        var st = stat()
        guard fstat(fd, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFREG,
              st.st_size > 0,
              st.st_size == Int64(sourceBytes.count) else {
            return false
        }

        var backupData = Data()
        backupData.reserveCapacity(sourceBytes.count)
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let bytesRead = read(fd, &buffer, buffer.count)
            if bytesRead > 0 {
                backupData.append(contentsOf: buffer[0..<bytesRead])
                if backupData.count > sourceBytes.count { return false }
            } else if bytesRead == 0 {
                break
            } else if errno == EINTR {
                continue
            } else {
                return false
            }
        }
        guard backupData == sourceBytes else { return false }

        let verifier = JSONDecoder()
        let tracker = LegacyDecodeTracker()
        verifier.userInfo[.legacyDecodeTracker] = tracker
        guard (try? verifier.decode(FocusState.self, from: backupData)) != nil else {
            return false
        }
        switch kind {
        case .preV11: return tracker.sawUntaggedRecord
        case .preV17: return tracker.sawPreV17Schema
        }
    }

    private func writeVerifiedBackup(
        _ sourceBytes: Data,
        to backupURL: URL,
        kind: BackupKind
    ) throws {
        var st = stat()
        if lstat(backupURL.path, &st) == 0, (st.st_mode & S_IFMT) != S_IFREG {
            throw NSError(domain: "FocusStore", code: 1)
        }
        try sourceBytes.write(to: backupURL, options: .atomic)
        guard hasValidBackup(at: backupURL, kind: kind, matchingSourceBytes: sourceBytes) else {
            throw NSError(domain: "FocusStore", code: 2)
        }
    }

    func load() throws -> FocusState {
        guard FileManager.default.fileExists(atPath: url.path) else {
            backupGuard.pendingLegacyBackup = false
            backupGuard.pendingPreV17Backup = false
            return FocusState()
        }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        let tracker = LegacyDecodeTracker()
        decoder.userInfo[.legacyDecodeTracker] = tracker
        let state = try decoder.decode(FocusState.self, from: data)
        // Keep an untouched copy before the first tagged-format save. A failed backup must
        // not block reading (the file itself is fine), but it arms save() to retry the
        // backup first and refuse to overwrite the sole original until one exists.
        if tracker.sawUntaggedRecord {
            if hasValidBackup(at: legacyBackupURL, kind: .preV11, matchingSourceBytes: data) {
                backupGuard.pendingLegacyBackup = false
            } else {
                do {
                    try writeVerifiedBackup(data, to: legacyBackupURL, kind: .preV11)
                    backupGuard.pendingLegacyBackup = false
                } catch {
                    backupGuard.pendingLegacyBackup = true
                }
            }
        } else {
            backupGuard.pendingLegacyBackup = false
        }
        if tracker.sawPreV17Schema {
            if hasValidBackup(at: preV17BackupURL, kind: .preV17, matchingSourceBytes: data) {
                backupGuard.pendingPreV17Backup = false
            } else {
                do {
                    try writeVerifiedBackup(data, to: preV17BackupURL, kind: .preV17)
                    backupGuard.pendingPreV17Backup = false
                } catch {
                    backupGuard.pendingPreV17Backup = true
                }
            }
        } else {
            backupGuard.pendingPreV17Backup = false
        }
        return state
    }

    private func ensureBackup(
        armed: inout Bool,
        at backupURL: URL,
        kind: BackupKind,
        error backupError: FocusStoreError
    ) throws {
        guard armed else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            let originalData = try Data(contentsOf: url)
            if !hasValidBackup(at: backupURL, kind: kind, matchingSourceBytes: originalData) {
                do {
                    try writeVerifiedBackup(originalData, to: backupURL, kind: kind)
                } catch {
                    throw backupError
                }
            }
        }
        armed = false
    }

    func save(_ state: FocusState) throws {
        try ensureBackup(armed: &backupGuard.pendingLegacyBackup, at: legacyBackupURL, kind: .preV11, error: .legacyBackupUnavailable)
        try ensureBackup(armed: &backupGuard.pendingPreV17Backup, at: preV17BackupURL, kind: .preV17, error: .preV17BackupUnavailable)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var normalized = state
        normalized.schemaVersion = max(state.schemaVersion, FocusState.currentSchemaVersion)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(normalized).write(to: url, options: .atomic)
    }
}
