import CryptoKit
import Darwin
import Foundation

enum FocusStoreError: Error {
    /// A pre-v1.1 file is still the only copy of the user's history and its backup could
    /// not be written. Saving would overwrite that sole original, so the write is refused.
    case legacyBackupUnavailable
    /// A pre-v1.7 file is still the only copy of the user's history and its backup could
    /// not be written before schemaVersion 2 persistence.
    case preV17BackupUnavailable
    /// This version cannot preserve fields written by a newer schema.
    case unsupportedSchemaVersion(Int)
    case duplicateTodoIdentifiers
}

struct FocusStore {
    let url: URL
    /// Reference box so load()/save() stay non-mutating while sharing flags across the
    /// copies TBTimer holds. Modern files pay no extra I/O on save().
    private final class BackupGuard {
        var pendingLegacyBackup = false
        var pendingPreV17Backup = false
        var loadedNeedsLegacyMigration = false
        var loadedNeedsPreV17Migration = false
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

    private enum ExistingBackupStatus {
        case missing
        case nonRegular
        case validMatchingSource
        case emptyOrCorrupt
        case distinctRecoverableSnapshot
    }

    private struct SchemaEnvelope: Decodable {
        let schemaVersion: Int?
    }

    private func rejectFutureSchema(in data: Data) throws {
        // Missing schema is the supported legacy shape. The full load decoder
        // validates all other fields; a valid future envelope is protected even
        // if this app cannot understand its remaining fields.
        if let version = (try? JSONDecoder().decode(SchemaEnvelope.self, from: data))?.schemaVersion,
           version > FocusState.currentSchemaVersion {
            throw FocusStoreError.unsupportedSchemaVersion(version)
        }
    }

    private func checkExistingSchemaBeforeWrite() throws {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { return }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let reader = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? reader.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            throw POSIXError(.EINVAL)
        }
        try rejectFutureSchema(in: reader.readToEnd() ?? Data())
    }

    private func validateUniqueTodos(in state: FocusState) throws {
        guard Set(state.todos.map(\.id)).count == state.todos.count else {
            throw FocusStoreError.duplicateTodoIdentifiers
        }
    }

    private func sha256Prefix8(_ data: Data) -> String {
        SHA256.hash(data: data).prefix(4).map { String(format: "%02x", $0) }.joined()
    }

    private func versionedBackupURL(for primaryURL: URL, sourceBytes: Data) -> URL {
        let dir = primaryURL.deletingLastPathComponent()
        let ext = primaryURL.pathExtension
        let stem = primaryURL.deletingPathExtension().lastPathComponent
        let tag = sha256Prefix8(sourceBytes)
        if ext.isEmpty {
            return dir.appendingPathComponent("\(stem).\(tag)")
        }
        return dir.appendingPathComponent("\(stem).\(tag).\(ext)")
    }

    /// Classifies an existing backup path strictly without dereferencing symlinks or blocking on special files.
    private func inspectBackup(
        at backupURL: URL,
        kind: BackupKind,
        matchingSourceBytes sourceBytes: Data
    ) -> ExistingBackupStatus {
        var lstatBuf = stat()
        if lstat(backupURL.path, &lstatBuf) != 0 {
            return errno == ENOENT ? .missing : .nonRegular
        }
        guard (lstatBuf.st_mode & S_IFMT) == S_IFREG else {
            return .nonRegular
        }
        guard !sourceBytes.isEmpty else { return .emptyOrCorrupt }

        let fd = open(backupURL.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return .nonRegular }
        defer { close(fd) }

        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else {
            return .nonRegular
        }
        guard st.st_size > 0 else {
            return .emptyOrCorrupt
        }

        var backupData = Data()
        backupData.reserveCapacity(Int(st.st_size))
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let bytesRead = read(fd, &buffer, buffer.count)
            if bytesRead > 0 {
                backupData.append(contentsOf: buffer[0..<bytesRead])
            } else if bytesRead == 0 {
                break
            } else if errno == EINTR {
                continue
            } else {
                return .emptyOrCorrupt
            }
        }

        // Keep an opaque newer backup even if the old decoder would reject it.
        do { try rejectFutureSchema(in: backupData) }
        catch { return .distinctRecoverableSnapshot }

        let verifier = JSONDecoder()
        let tracker = LegacyDecodeTracker()
        verifier.userInfo[.legacyDecodeTracker] = tracker
        guard (try? verifier.decode(FocusState.self, from: backupData)) != nil else {
            return .emptyOrCorrupt
        }
        if backupData == sourceBytes {
            let hasProvenance: Bool
            switch kind {
            case .preV11: hasProvenance = tracker.sawUntaggedRecord
            case .preV17: hasProvenance = tracker.sawPreV17Schema
            }
            return hasProvenance ? .validMatchingSource : .distinctRecoverableSnapshot
        }
        return .distinctRecoverableSnapshot
    }

    private func writeAndVerifyBackupCopy(
        _ sourceBytes: Data,
        to targetURL: URL,
        kind: BackupKind
    ) throws {
        var st = stat()
        if lstat(targetURL.path, &st) == 0, (st.st_mode & S_IFMT) != S_IFREG {
            throw NSError(domain: "FocusStore", code: 1)
        }
        try sourceBytes.write(to: targetURL, options: .atomic)
        guard inspectBackup(at: targetURL, kind: kind, matchingSourceBytes: sourceBytes) == .validMatchingSource else {
            throw NSError(domain: "FocusStore", code: 2)
        }
    }

    private func ensureVerifiedBackupCopy(
        _ sourceBytes: Data,
        primaryURL: URL,
        kind: BackupKind
    ) throws {
        switch inspectBackup(at: primaryURL, kind: kind, matchingSourceBytes: sourceBytes) {
        case .validMatchingSource:
            return
        case .missing, .emptyOrCorrupt:
            try writeAndVerifyBackupCopy(sourceBytes, to: primaryURL, kind: kind)
        case .nonRegular:
            throw NSError(domain: "FocusStore", code: 3)
        case .distinctRecoverableSnapshot:
            // Preserve existing distinct recoverable historical snapshot untouched; save content-addressed backup separately.
            let altURL = versionedBackupURL(for: primaryURL, sourceBytes: sourceBytes)
            switch inspectBackup(at: altURL, kind: kind, matchingSourceBytes: sourceBytes) {
            case .validMatchingSource:
                return
            case .missing, .emptyOrCorrupt:
                try writeAndVerifyBackupCopy(sourceBytes, to: altURL, kind: kind)
            case .nonRegular, .distinctRecoverableSnapshot:
                throw NSError(domain: "FocusStore", code: 4)
            }
        }
    }

    func load() throws -> FocusState {
        guard FileManager.default.fileExists(atPath: url.path) else {
            backupGuard.pendingLegacyBackup = false
            backupGuard.pendingPreV17Backup = false
            backupGuard.loadedNeedsLegacyMigration = false
            backupGuard.loadedNeedsPreV17Migration = false
            return FocusState()
        }
        let data = try Data(contentsOf: url)
        try rejectFutureSchema(in: data)
        let decoder = JSONDecoder()
        let tracker = LegacyDecodeTracker()
        decoder.userInfo[.legacyDecodeTracker] = tracker
        let state = try decoder.decode(FocusState.self, from: data)
        try validateUniqueTodos(in: state)
        // Keep an untouched copy before the first migrated save. A failed backup must not
        // block reading (the file itself is fine), and save() always re-verifies before overwriting.
        if tracker.sawUntaggedRecord {
            backupGuard.loadedNeedsLegacyMigration = true
            do {
                try ensureVerifiedBackupCopy(data, primaryURL: legacyBackupURL, kind: .preV11)
                backupGuard.pendingLegacyBackup = false
            } catch {
                backupGuard.pendingLegacyBackup = true
            }
        } else {
            backupGuard.loadedNeedsLegacyMigration = false
            backupGuard.pendingLegacyBackup = false
        }
        if tracker.sawPreV17Schema {
            backupGuard.loadedNeedsPreV17Migration = true
            do {
                try ensureVerifiedBackupCopy(data, primaryURL: preV17BackupURL, kind: .preV17)
                backupGuard.pendingPreV17Backup = false
            } catch {
                backupGuard.pendingPreV17Backup = true
            }
        } else {
            backupGuard.loadedNeedsPreV17Migration = false
            backupGuard.pendingPreV17Backup = false
        }
        return state
    }

    private func ensureBackup(
        needed: Bool,
        armed: inout Bool,
        primaryURL: URL,
        kind: BackupKind,
        error backupError: FocusStoreError
    ) throws {
        guard needed || armed else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            let originalData = try Data(contentsOf: url)
            do {
                try ensureVerifiedBackupCopy(originalData, primaryURL: primaryURL, kind: kind)
            } catch {
                armed = true
                throw backupError
            }
        }
        armed = false
    }

    func save(_ state: FocusState) throws {
        if state.schemaVersion > FocusState.currentSchemaVersion {
            throw FocusStoreError.unsupportedSchemaVersion(state.schemaVersion)
        }
        // A file opened by a newer version, then restored/replaced while this
        // app is running, must not be overwritten either. Avoid following a
        // special file here. This check is not an inter-process writer lock.
        try validateUniqueTodos(in: state)
        try checkExistingSchemaBeforeWrite()
        try ensureBackup(
            needed: backupGuard.loadedNeedsLegacyMigration,
            armed: &backupGuard.pendingLegacyBackup,
            primaryURL: legacyBackupURL,
            kind: .preV11,
            error: .legacyBackupUnavailable
        )
        try ensureBackup(
            needed: backupGuard.loadedNeedsPreV17Migration,
            armed: &backupGuard.pendingPreV17Backup,
            primaryURL: preV17BackupURL,
            kind: .preV17,
            error: .preV17BackupUnavailable
        )
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var normalized = state
        normalized.schemaVersion = max(state.schemaVersion, FocusState.currentSchemaVersion)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(normalized).write(to: url, options: .atomic)
        backupGuard.loadedNeedsLegacyMigration = false
        backupGuard.loadedNeedsPreV17Migration = false
    }
}
