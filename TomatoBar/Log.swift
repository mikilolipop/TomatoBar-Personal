import CryptoKit
import Darwin
import Foundation

enum FocusStoreError: LocalizedError {
    /// A pre-v1.1 file is still the only copy of the user's history and its backup could
    /// not be written. Saving would overwrite that sole original, so the write is refused.
    case legacyBackupUnavailable
    /// A pre-v1.7 file is still the only copy of the user's history and its backup could
    /// not be written before schemaVersion 2 persistence.
    case preV17BackupUnavailable
    /// This version cannot preserve fields written by a newer schema.
    case unsupportedSchemaVersion(Int)
    case duplicateTodoIdentifiers
    /// The in-memory value no longer describes the bytes currently on disk.
    case staleSnapshot
    /// Another cooperating writer has the short-lived store transaction lock.
    case writeLockBusy
    case invalidWriteLock

    var errorDescription: String? {
        switch self {
        case .legacyBackupUnavailable, .preV17BackupUnavailable:
            return "无法备份旧版记录，未覆盖原文件。请检查存储目录权限。"
        case .unsupportedSchemaVersion:
            return "记录来自较新版本，未覆盖原文件。请使用兼容的新版本。"
        case .duplicateTodoIdentifiers:
            return "记录包含重复的待办标识，未覆盖原文件。"
        case .staleSnapshot:
            return "磁盘上的记录已被另一个实例修改或替换。本次未写入，不能直接重试覆盖。"
        case .writeLockBusy:
            return "另一个实例正在保存记录，本次未写入。请稍后重试。"
        case .invalidWriteLock:
            return "无法验证记录目录的保存锁，本次未写入。"
        }
    }
}

struct FocusStore {
    let url: URL
    /// Copied with each FocusState, never encoded. Each candidate retains its own
    /// parent revision; sharing a store or loading a fresh value cannot advance it.
    struct Snapshot {
        fileprivate let storePath: String
        fileprivate let digest: SHA256Digest?
        fileprivate let needsLegacyBackup: Bool
        fileprivate let needsPreV17Backup: Bool
    }

    /// Last observed migration status is diagnostic only. Authorization to write
    /// comes from the candidate's immutable lineage and the current disk bytes.
    private final class BackupStatus {
        private let lock = NSLock()
        private var flags = (legacy: false, preV17: false)

        func get() -> (legacy: Bool, preV17: Bool) {
            lock.lock()
            defer { lock.unlock() }
            return flags
        }

        func set(legacy: Bool, preV17: Bool) {
            lock.lock()
            defer { lock.unlock() }
            flags = (legacy, preV17)
        }
    }
    private let backupStatus = BackupStatus()

    init(url: URL? = nil) {
        self.url = url ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TomatoBarPersonal", isDirectory: true)
            .appendingPathComponent("sessions.json")
    }

    var legacyBackupURL: URL {
        migrationBackupURL(suffix: "pre-v1.1")
    }

    var preV17BackupURL: URL {
        migrationBackupURL(suffix: "pre-v1.7")
    }

    private func migrationBackupURL(suffix: String) -> URL {
        // Keep the existing production names without making stores at other
        // basenames share a migration backup protected by a different lock.
        let stem = url.lastPathComponent == "sessions.json" ? "sessions" : "custom-store-" + url.lastPathComponent
        return url.deletingLastPathComponent().appendingPathComponent("\(stem).\(suffix).json")
    }

    private var lockURL: URL {
        url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + ".lock")
    }

    private var canonicalStorePath: String {
        url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
            .appendingPathComponent(url.lastPathComponent).path
    }

    var pendingLegacyBackup: Bool { backupStatus.get().legacy }
    var pendingPreV17Backup: Bool { backupStatus.get().preV17 }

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

    private func readExistingPrimary() throws -> Data? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let reader = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? reader.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            throw POSIXError(.EINVAL)
        }
        return try reader.readToEnd() ?? Data()
    }

    private func withWriteLock<T>(_ body: (_ verifyLock: () throws -> Void) throws -> T) throws -> T {
        // Do not lock or delete the data inode: an atomic replacement gives it a
        // new inode. Keep this empty sidecar even after close; unlinking it can
        // give two writers distinct locks for the same store. A crash releases
        // flock via the kernel; the sidecar itself contains no data.
        let path = lockURL.path
        let fd = open(path, O_RDWR | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard fd >= 0 else {
            let code = errno
            if code == ELOOP || code == EISDIR || code == ENOTDIR {
                throw FocusStoreError.invalidWriteLock
            }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        defer { close(fd) }
        func verifyLock() throws {
            var held = stat()
            var named = stat()
            guard fstat(fd, &held) == 0, lstat(path, &named) == 0,
                  (held.st_mode & S_IFMT) == S_IFREG, held.st_uid == geteuid(),
                  held.st_nlink == 1, (held.st_mode & 0o077) == 0,
                  held.st_dev == named.st_dev, held.st_ino == named.st_ino else {
                throw FocusStoreError.invalidWriteLock
            }
        }
        try verifyLock()
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            let code = errno
            if code == EINTR { continue }
            if code == EWOULDBLOCK { throw FocusStoreError.writeLockBusy }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        try verifyLock()
        return try body(verifyLock)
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
        guard let data = try readExistingPrimary() else {
            var state = FocusState()
            state.storageSnapshot = Snapshot(
                storePath: canonicalStorePath, digest: nil,
                needsLegacyBackup: false, needsPreV17Backup: false
            )
            backupStatus.set(legacy: false, preV17: false)
            return state
        }
        try rejectFutureSchema(in: data)
        let decoder = JSONDecoder()
        let tracker = LegacyDecodeTracker()
        decoder.userInfo[.legacyDecodeTracker] = tracker
        var state = try decoder.decode(FocusState.self, from: data)
        try validateUniqueTodos(in: state)
        state.storageSnapshot = Snapshot(
            storePath: canonicalStorePath, digest: SHA256.hash(data: data),
            needsLegacyBackup: tracker.sawUntaggedRecord, needsPreV17Backup: tracker.sawPreV17Schema
        )
        var legacyPending = tracker.sawUntaggedRecord
        var preV17Pending = tracker.sawPreV17Schema
        if legacyPending || preV17Pending {
            // Reading a valid legacy file remains possible when the sidecar or
            // backup cannot be created (e.g. a read-only directory). No migration
            // backup is written outside the lock, or for bytes that are now stale.
            try? withWriteLock { verify in
                guard try readExistingPrimary() == data else { return }
                if legacyPending {
                    do {
                        try verify()
                        try ensureVerifiedBackupCopy(data, primaryURL: legacyBackupURL, kind: .preV11)
                        legacyPending = false
                    } catch { /* Keep the save-time safeguard armed. */ }
                }
                if preV17Pending {
                    do {
                        try verify()
                        try ensureVerifiedBackupCopy(data, primaryURL: preV17BackupURL, kind: .preV17)
                        preV17Pending = false
                    } catch { /* Keep the save-time safeguard armed. */ }
                }
            }
        }
        backupStatus.set(legacy: legacyPending, preV17: preV17Pending)
        return state
    }

    /// Save returns the committed snapshot. Any further changes must derive
    /// from that value (or a fresh load), never from the old input snapshot.
    @discardableResult
    func save(_ state: FocusState) throws -> FocusState {
        if state.schemaVersion > FocusState.currentSchemaVersion {
            throw FocusStoreError.unsupportedSchemaVersion(state.schemaVersion)
        }
        try validateUniqueTodos(in: state)
        let parent = url.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: parent.path) {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        let snapshot = state.storageSnapshot
        let path = canonicalStorePath
        guard snapshot.map({ $0.storePath == path }) ?? true else {
            throw FocusStoreError.staleSnapshot
        }
        var normalized = state
        normalized.schemaVersion = max(state.schemaVersion, FocusState.currentSchemaVersion)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let newBytes = try encoder.encode(normalized)
        let nextDigest = SHA256.hash(data: newBytes)
        do {
            try withWriteLock { verify in
                let original = try readExistingPrimary()
                let currentDigest = original.map { SHA256.hash(data: $0) }
                guard currentDigest == snapshot?.digest else {
                    if let original { try rejectFutureSchema(in: original) }
                    throw FocusStoreError.staleSnapshot
                }

                var legacyPending = snapshot?.needsLegacyBackup ?? false
                var preV17Pending = snapshot?.needsPreV17Backup ?? false
                defer { backupStatus.set(legacy: legacyPending, preV17: preV17Pending) }
                if let original, legacyPending {
                    try verify()
                    do {
                        try ensureVerifiedBackupCopy(original, primaryURL: legacyBackupURL, kind: .preV11)
                        legacyPending = false
                    } catch { throw FocusStoreError.legacyBackupUnavailable }
                }
                if let original, preV17Pending {
                    try verify()
                    do {
                        try ensureVerifiedBackupCopy(original, primaryURL: preV17BackupURL, kind: .preV17)
                        preV17Pending = false
                    } catch { throw FocusStoreError.preV17BackupUnavailable }
                }
                try verify()
                // For an unchanged value the source is already durable. Updating
                // the inode is unnecessary and would create extra observer churn.
                if currentDigest != nextDigest {
                    try newBytes.write(to: url, options: .atomic)
                }
            }
        } catch let error as POSIXError where error.code == .EACCES || error.code == .EPERM || error.code == .EROFS {
            // Preserve the actionable legacy failure when the parent is unwritable
            // before even acquiring the lock. This never weakens the CAS check.
            let legacy = snapshot?.needsLegacyBackup ?? false
            let preV17 = snapshot?.needsPreV17Backup ?? false
            backupStatus.set(legacy: legacy, preV17: preV17)
            if legacy { throw FocusStoreError.legacyBackupUnavailable }
            if preV17 { throw FocusStoreError.preV17BackupUnavailable }
            throw error
        }
        normalized.storageSnapshot = Snapshot(
            storePath: path, digest: nextDigest, needsLegacyBackup: false, needsPreV17Backup: false
        )
        return normalized
    }
}
