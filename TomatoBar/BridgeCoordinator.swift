import AppKit
import CryptoKit
import Darwin
import Foundation
import SwiftUI

struct BridgeDirectoryIdentity: Codable, Equatable {
    let device: dev_t
    let inode: ino_t

    init(_ info: stat) {
        device = info.st_dev
        inode = info.st_ino
    }

    init(selected url: URL) throws {
        var info = stat()
        guard lstat(url.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR else {
            throw POSIXError(.ENOTDIR)
        }
        self.init(info)
    }
}

struct BridgeTransportConfig: Codable, Equatable {
    // A new schema deliberately omits the old decoder's required bridgeEnabled
    // key. Neither binary may silently import an active grant from the other.
    private enum CodingKeys: String, CodingKey {
        case schemaVersion, authorizationID, generation, directoryIdentity, cleanupPending
        case bridgeEnabled = "enabledInCurrentGeneration"
        case exportRecentSessions, bookmarkData, displayFolderPath
        case authorizedScopes, privacyDisclosureAcknowledged
        // Scan/export times are process-local telemetry, never an authorization write.
    }
    // The first generation-aware build had no version field. Its required
    // authorization keys still distinguish it from pre-generation clients.
    static let currentSchema = 1
    var schemaVersion: Int?
    var cleanupPending: Bool?
    var authorizationID = UUID()
    var generation = UUID()
    var directoryIdentity: BridgeDirectoryIdentity?

    var bridgeEnabled: Bool = false
    var exportRecentSessions: Bool = false
    var bookmarkData: Data?
    var displayFolderPath: String?
    var authorizedScopes: [String] = ["daily_study_plan"]
    var lastExportedAt: Date?
    var lastScannedAt: Date?
    var privacyDisclosureAcknowledged: Bool = false
}

struct BridgeFileIdentity: Equatable {
    let dev: dev_t
    let ino: ino_t
    let rawSHA256: String
}

struct PendingBridgeItem: Identifiable, Equatable {
    var id: UUID { proposal.id }
    var proposal: BridgePendingProposal
    let sourceFileURL: URL
    let fileName: String
    let generation: UUID
    let authorizedDirectoryPath: String
    let fileIdentity: BridgeFileIdentity
    var staleRefreshNotice: String?

    var sourceFileRawSHA256: String { fileIdentity.rawSHA256 }
}

enum BridgeConfirmOutcome: Equatable {
    case applied(BridgeReceipt)
    case previewStaleRefreshed
    case authorizationInvalidated
    case fileChanged
    case rejected(BridgeErrorCode)
    case storageLocked
    case missingItem
}

/// One ephemeral review bound to the explicitly selected source and current draft.
final class ManualBridgeReview: ObservableObject {
    let timer: TBTimer
    @Published private(set) var provider: ManualBridgeProvider = .chatgpt
    @Published var draft = "" {
        didSet {
            if oldValue != draft { clearReview() }
        }
    }
    @Published private(set) var pending: BridgePendingProposal?
    @Published private(set) var receipt: ManualBridgeReceipt?
    @Published private(set) var message: String?

    init(timer: TBTimer) {
        self.timer = timer
    }

    func selectProvider(_ next: ManualBridgeProvider) {
        guard next != provider else { return }
        provider = next
        draft = ""
        clearReview()
    }

    private func clearReview() {
        pending = nil
        receipt = nil
        message = nil
    }

    func discard() { clearReview() }

    func preview(at now: Date = Date()) {
        clearReview()
        guard timer.storageError == nil else {
            message = "本地存储不可写，未生成预览。"
            return
        }
        guard !draft.isEmpty, draft.utf8.count <= BridgeContract.maxRequestBytes else {
            message = "请粘贴一条 JSON 提案（不超过 1 MiB）。"
            return
        }
        switch BridgeContract.evaluateIncomingRequest(
            rawJSONData: Data(draft.utf8), against: timer.state,
            authorizedScopes: ManualBridgeProvider.supportedScopes, at: now, channel: .manual(provider)
        ) {
        case let .pendingConfirmation(proposal):
            pending = proposal
        case let .duplicateIgnored(existing), let .previouslyRejected(existing):
            receipt = ManualBridgeReceipt(existing)
            message = "这一请求已有处理结果，未重复写入。"
        case .alreadyQueued:
            message = "这一请求已在等待，未重复写入。"
        case let .rejected(code, _):
            message = "无法生成预览（\(code.rawValue)）。请检查 JSON、有效期及来源是否与上方选择一致。"
        }
    }

    func confirm(
        id: UUID, choices: [String: BridgeConflictChoice] = [:],
        clock: () -> Date = Date.init
    ) {
        guard let proposal = pending, proposal.id == id,
              proposal.envelope.taskSource == provider.taskSource else { return }
        // One explicit action consumes this preview, including on failure.
        pending = nil
        switch timer.applyConfirmedBridgeProposal(proposal, userChoices: choices, clock: clock) {
        case let .success(applied):
            receipt = ManualBridgeReceipt(applied)
            message = applied.status == "duplicate_ignored"
                ? "这一请求已有处理结果，未重复写入。"
                : "已确认并保存。只有你主动复制回执时才会输出。"
        case .failure(.PREVIEW_STALE):
            message = "本地内容已变化，未写入。请重新生成预览并确认。"
        case let .failure(code):
            message = "未写入（\(code.rawValue)）。请检查后重新生成预览。"
        }
    }

    /// Read only the file chosen by the user in the system picker. Always release
    /// the temporary grant; the draft holds text, not the file or a bookmark.
    func loadSelectedFile(_ url: URL) {
        clearReview()
        draft = ""
        guard url.isFileURL, url.pathExtension.lowercased() == "json",
              url.startAccessingSecurityScopedResource() else {
            message = "无法读取所选的 JSON 文件。"
            return
        }
        defer { url.stopAccessingSecurityScopedResource() }

        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            message = "无法读取所选的普通 JSON 文件。"
            return
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size > 0, info.st_size <= Int64(BridgeContract.maxRequestBytes),
              let bytes = try? handle.read(upToCount: BridgeContract.maxRequestBytes + 1),
              !bytes.isEmpty, bytes.count <= BridgeContract.maxRequestBytes,
              let value = String(data: bytes, encoding: .utf8) else {
            message = "仅接受不超过 1 MiB 的普通 UTF-8 JSON 文件。"
            return
        }
        draft = value
        message = "已读取所选文件。请生成预览，确认前不会写入。"
    }

    func tasksExport() -> ManualBridgeTasksExport? {
        guard timer.storageError == nil else { return nil }
        return BridgeContract.buildManualTasksExport(state: timer.state, provider: provider)
    }
}


struct BridgeStopAndClearResult: Equatable {
    let inMemoryStopped: Bool
    let persistedDisabled: Bool
    let deletedFiles: [String]
    let failedFiles: [String]
    let directoryError: String?

    var isFullyClean: Bool {
        inMemoryStopped && persistedDisabled && failedFiles.isEmpty && directoryError == nil
    }
}

final class BridgeCoordinator: ObservableObject {
    @Published private(set) var config = BridgeTransportConfig()
    @Published private(set) var pendingProposals: [PendingBridgeItem] = []
    @Published private(set) var isMetadataCorrupt = false

    // Channel-separated errors so unrelated export/scan successes cannot silently wipe outbox/quarantine/residual notices.
    @Published private(set) var metadataError: String?
    @Published private var restrictionPersistenceError: String?
    @Published private var authorizationError: String?
    @Published private(set) var exportError: String?
    @Published private(set) var receiptError: String?
    @Published private(set) var quarantineError: String?
    @Published private(set) var scanError: String?
    @Published private(set) var stopClearError: String?
    @Published var statusNotice: String?

    var bridgeError: String? {
        let cleanup = stopClearError ?? (config.cleanupPending == true
            ? "发布已停用，但上次清理未确认完成，可能仍有残留。请核查目录并重试“停止发布并清理本地 exports/”。" : nil)
        let parts = [authorizationError, metadataError, restrictionPersistenceError, cleanup, receiptError, quarantineError, exportError, scanError]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: "；")
    }

    let timer: TBTimer
    let metadataURL: URL
    private var testDirectoryOverrideURL: URL?
    private let confirmationClock: () -> Date

    /// Test-only hook triggered during genuine PREVIEW_STALE refresh before descriptor-pinned re-read.
    var onBeforeStaleRefreshForTesting: (() -> Void)? = nil

    static let maxIncomingRequestBytes = BridgeContract.maxRequestBytes
    static let ownedExportFilenames: [String] = [
        "summary.json",
        "tasks.json",
        "recent_sessions.json",
        "reflections_shared.json"
    ]

    private enum BridgeRoleDirectory: String, CaseIterable {
        case exports
        case inbox
        case outbox
        case rejected
    }

    private enum BridgeFileBoundaryError: Error {
        case missingAuthorization
        case unconfirmedWrite
        case securityScopeDenied
        case unsafeDirectoryBoundary(String)
        case unsafeFileType(String)
        case fileTooLarge(String, Int64)
        case fileMissing(String)
        case readFailed(String)
        case writeFailed(String)
        case moveFailed(String)
        case deleteFailed(String)
    }

    private struct ValidatedIncomingFile {
        let data: Data
        let identity: BridgeFileIdentity
    }

    private enum QuarantineMoveResult: Equatable {
        case movedWithSidecar(destName: String)
        case movedWithoutSidecar(destName: String)
        case skippedFileChanged
    }

    private enum RecentSessionsRemovalResult: Equatable {
        case deleted
        case confirmedAbsent
    }

    private enum PendingPrecheckOutcome {
        case ok
        case expired(String)
        case authorizationInvalidated(String)
        case unauthorizedScope(String)
        case fileChanged(String)
    }

    private final class AuthorizedDirectoryHandle {
        let rootFD: Int32
        let canonicalRootPath: String

        init(rootFD: Int32, canonicalRootPath: String) {
            self.rootFD = rootFD
            self.canonicalRootPath = canonicalRootPath
        }

        deinit {
            if rootFD >= 0 { close(rootFD) }
        }

        func openRoleFD(_ role: BridgeRoleDirectory, createIfMissing: Bool) throws -> Int32 {
            var fd = openat(rootFD, role.rawValue, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            if fd < 0 && errno == ENOENT && createIfMissing {
                guard mkdirat(rootFD, role.rawValue, 0o755) == 0 || errno == EEXIST else {
                    throw BridgeFileBoundaryError.unsafeDirectoryBoundary(role.rawValue)
                }
                fd = openat(rootFD, role.rawValue, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            }
            guard fd >= 0 else {
                throw BridgeFileBoundaryError.unsafeDirectoryBoundary(role.rawValue)
            }
            var st = stat()
            guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else {
                close(fd)
                throw BridgeFileBoundaryError.unsafeDirectoryBoundary(role.rawValue)
            }
            return fd
        }

        func openRoleFDIfExists(_ role: BridgeRoleDirectory) throws -> Int32? {
            let fd = openat(rootFD, role.rawValue, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            if fd >= 0 {
                var st = stat()
                guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else {
                    close(fd)
                    throw BridgeFileBoundaryError.unsafeDirectoryBoundary(role.rawValue)
                }
                return fd
            }
            if errno == ENOENT {
                return nil
            }
            throw BridgeFileBoundaryError.unsafeDirectoryBoundary(role.rawValue)
        }
    }

    static var recommendedSyncDirectoryURL: URL {
        let realHome: URL
        if let pw = getpwuid(getuid()), let homeCStr = pw.pointee.pw_dir {
            realHome = URL(fileURLWithPath: String(cString: homeCStr), isDirectory: true)
        } else {
            realHome = FileManager.default.homeDirectoryForCurrentUser
        }
        return realHome
            .appendingPathComponent("Documents", isDirectory: true)
            .appendingPathComponent("TomatoBar-Muse-Sync", isDirectory: true)
    }

    init(
        timer: TBTimer,
        metadataURL: URL? = nil,
        testDirectoryOverrideURL: URL? = nil,
        confirmationClock: @escaping () -> Date = Date.init
    ) {
        self.timer = timer
        self.confirmationClock = confirmationClock
        self.testDirectoryOverrideURL = testDirectoryOverrideURL
        self.metadataURL = metadataURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TomatoBarPersonal", isDirectory: true)
            .appendingPathComponent("bridge-state.json")
        loadMetadata()
    }

    // Cooperative process boundary, separate from the main store. Only the
    // synchronous proposal commit takes a nested lock: authorization -> store.
    // FocusStore.save returns (and releases its lock) before any export callback.
    private var observedDigest: SHA256Digest?
    private var inTransaction = false
    private var queuedExport: Date?

    private func withConsentLock<T>(_ body: () throws -> T) throws -> T {
        guard !inTransaction else { throw POSIXError(.EBUSY) }
        try FileManager.default.createDirectory(at: metadataURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        // Never lock the replaceable JSON inode or unlink a live sidecar.
        let path = metadataURL.appendingPathExtension("lock").path
        let fd = open(path, O_RDWR | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw POSIXError(.EACCES) }
        defer { close(fd) }
        var held = stat()
        var named = stat()
        guard fstat(fd, &held) == 0, (held.st_mode & S_IFMT) == S_IFREG,
              held.st_uid == geteuid(), held.st_nlink == 1, held.st_mode & 0o077 == 0,
              flock(fd, LOCK_EX | LOCK_NB) == 0,
              lstat(path, &named) == 0, held.st_dev == named.st_dev, held.st_ino == named.st_ino else {
            throw POSIXError(.EBUSY)
        }
        inTransaction = true
        defer { inTransaction = false }
        return try body()
    }

    private func readMetadata() throws -> Data? {
        let fd = open(metadataURL.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw POSIXError(.EACCES)
        }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size > 0, info.st_size <= 1_048_576,
              let data = try file.read(upToCount: 1_048_577), data.count == info.st_size else {
            throw POSIXError(.EINVAL)
        }
        return data
    }

    private func loadMetadata() {
        do {
            guard let data = try readMetadata() else { return }
            observedDigest = SHA256.hash(data: data)
            let decoded = try JSONDecoder().decode(BridgeTransportConfig.self, from: data)
            guard decoded.schemaVersion == nil || decoded.schemaVersion == BridgeTransportConfig.currentSchema,
                  !decoded.bridgeEnabled || (decoded.cleanupPending != true && decoded.directoryIdentity != nil &&
                  decoded.privacyDisclosureAcknowledged && decoded.displayFolderPath != nil) else {
                throw POSIXError(.EINVAL)
            }
            config = decoded
        } catch {
            // Retain the original bytes. Only explicit directory selection may
            // replace a readable legacy/corrupt file, always starting disabled.
            isMetadataCorrupt = true
            metadataError = "桥接配置不可读、损坏或版本不兼容，已暂停共享。请退出所有旧实例，核查旧目录的残留快照后重新选择目录并确认授权。主库防重账本未受影响。"
        }
    }

    /// Compare the complete authorization snapshot, including generation, folder
    /// identity, bookmark and scopes. Even an off/on cycle gets a new generation.
    private func verifySnapshot() throws {
        guard inTransaction else { throw POSIXError(.EBUSY) }
        let digest = try readMetadata().map { SHA256.hash(data: $0) }
        guard digest == observedDigest else {
            authorizationError = "同步授权或目录已变更，本实例已暂停。请退出所有旧实例，重新打开应用核对授权后再操作。"
            config.bridgeEnabled = false
            pendingProposals = []
            statusNotice = nil
            throw POSIXError(.ESTALE)
        }
    }

    private func withActiveConsent<T>(otherwise fallback: T, _ operation: () -> T) -> T {
        guard config.bridgeEnabled, !isMetadataCorrupt, timer.storageError == nil else { return fallback }
        defer {
            // A synchronous onStateCommitted during confirm/reject is deferred
            // until after unlock; the refresh must obtain a fresh grant.
            if !inTransaction, let time = queuedExport {
                queuedExport = nil
                refreshExports(now: time)
            }
        }
        do {
            return try withConsentLock {
                try verifySnapshot()
                guard observedDigest != nil, config.directoryIdentity != nil,
                      config.privacyDisclosureAcknowledged else { throw POSIXError(.EINVAL) }
                authorizationError = nil
                return operation()
            }
        } catch {
            pendingProposals = []
            statusNotice = nil
            if authorizationError == nil {
                authorizationError = "无法核实当前桥接授权，本次未操作。请检查配置或稍后重试。"
            }
            return fallback
        }
    }

    private func saveConsentLocked(_ candidate: BridgeTransportConfig) throws {
        var next = candidate
        if next.directoryIdentity == nil, let directory = testDirectoryOverrideURL {
            next.displayFolderPath = directory.path
            next.directoryIdentity = try BridgeDirectoryIdentity(selected: directory)
        }
        next.schemaVersion = BridgeTransportConfig.currentSchema
        if next.bridgeEnabled || next.directoryIdentity != config.directoryIdentity {
            next.cleanupPending = nil
        }
        next.generation = UUID()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(next)
        guard data.count <= 1_048_576 else { throw POSIXError(.EFBIG) }
        try data.write(to: metadataURL, options: .atomic)
        guard (try? readMetadata()) == data else {
            // Never pair an unconfirmed new digest with the old live grant.
            config.bridgeEnabled = false
            pendingProposals = []
            statusNotice = nil
            metadataError = nil
            authorizationError = "授权配置写入后无法核实，本实例已暂停。新状态未确认，请退出所有实例，重新打开后核对授权和本地残留快照。"
            throw BridgeFileBoundaryError.unconfirmedWrite
        }
        observedDigest = SHA256.hash(data: data)
        config = next
        pendingProposals = []
        restrictionPersistenceError = nil
        authorizationError = nil
    }

    private func commitMetadata(_ candidate: BridgeTransportConfig, afterSave: () -> Void = {}) throws {
        try withConsentLock {
            try verifySnapshot()
            try saveConsentLocked(candidate)
            afterSave()
        }
    }

    /// Do not restore wider live permissions when persisting a restriction fails.
    /// Existing exports are not affected by a failed config write.
    private func suspendAfterFailedRestriction(_ restricted: BridgeTransportConfig, reason: String) {
        var paused = restricted
        paused.bridgeEnabled = false
        config = paused
        pendingProposals = []
        statusNotice = nil
        restrictionPersistenceError = "\(reason)；当前进程已暂停导出与接收。重启后可能恢复旧授权，本机旧快照仍可能残留，已同步的副本也不会被收回。请重试保存停用或使用「停止发布并清理本地 exports/」。"
    }

    var hasDirectoryConfigured: Bool {
        testDirectoryOverrideURL != nil || (config.bookmarkData != nil && config.displayFolderPath != nil)
    }

    // MARK: - User Configuration Actions

    @MainActor
    func chooseSyncDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择 TomatoBar × Muse 同步目录"
        panel.message = "推荐新建或选择「TomatoBar-Muse-Sync」专属目录。TomatoBar 仅读写您选定的此目录。"
        panel.prompt = "授权此目录"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = Self.recommendedSyncDirectoryURL.deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            let bookmark = try url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            var candidate = config
            candidate.directoryIdentity = try BridgeDirectoryIdentity(selected: url)
            candidate.bookmarkData = bookmark
            candidate.displayFolderPath = url.path
            try commitMetadata(candidate)
            pendingProposals = []
            isMetadataCorrupt = false
            metadataError = nil
            stopClearError = nil
            scanError = nil
            statusNotice = "已授权同步目录：\(url.lastPathComponent)。旧目录的快照可能仍在，请自行核查。"
        } catch BridgeFileBoundaryError.unconfirmedWrite {
            return
        } catch {
            if config.bridgeEnabled {
                // A failed directory switch never exports to the new destination, nor keeps
                // publishing to the old one after the user has tried to replace it.
                metadataError = nil
                suspendAfterFailedRestriction(config, reason: "无法保存新目录授权")
            } else {
                metadataError = "无法创建目录持久化授权，请重试选择目录。"
                statusNotice = nil
            }
        }
    }

    func configureDirectoryForTesting(_ url: URL) {
        var candidate = config
        candidate.displayFolderPath = url.path
        do {
            candidate.directoryIdentity = try BridgeDirectoryIdentity(selected: url)
            try commitMetadata(candidate)
            testDirectoryOverrideURL = url
            pendingProposals = []
            isMetadataCorrupt = false
            metadataError = nil
            stopClearError = nil
            scanError = nil
        } catch BridgeFileBoundaryError.unconfirmedWrite {
            return
        } catch {
            if config.bridgeEnabled {
                metadataError = nil
                suspendAfterFailedRestriction(config, reason: "无法保存新目录授权")
            } else {
                metadataError = "无法保存测试同步目录。"
            }
        }
    }

    func setBridgeEnabled(_ enabled: Bool, acknowledgeDisclosure: Bool = false) {
        guard !isMetadataCorrupt else {
            pendingProposals = []
            metadataError = "桥接配置已损坏，请先重新选择同步目录恢复。"
            return
        }
        var candidate = config
        if enabled {
            guard hasDirectoryConfigured else {
                metadataError = "请先选择专属同步目录后再启用桥接。"
                return
            }
            if acknowledgeDisclosure {
                candidate.privacyDisclosureAcknowledged = true
            }
            guard candidate.privacyDisclosureAcknowledged else {
                metadataError = "启用前请确认已知悉云端数据披露边界。"
                return
            }
            candidate.bridgeEnabled = true
            do {
                try commitMetadata(candidate)
                metadataError = nil
                stopClearError = nil
                statusNotice = "Muse 受控目录桥接已启用（所有写入仍需应用内确认）"
                refreshExports(now: Date())
                if exportError == nil {
                    scanInbox(now: Date())
                }
            } catch BridgeFileBoundaryError.unconfirmedWrite {
                return
            } catch {
                metadataError = "无法保存桥接配置，启用请求未生效。"
                statusNotice = nil
            }
        } else {
            candidate.bridgeEnabled = false
            do {
                try commitMetadata(candidate)
                pendingProposals = []
                metadataError = nil
                statusNotice = "已暂停 Muse 桥接发布，本机已有快照保留。"
            } catch BridgeFileBoundaryError.unconfirmedWrite {
                return
            } catch {
                metadataError = nil
                suspendAfterFailedRestriction(candidate, reason: "无法保存停用状态")
            }
        }
    }

    func setExportRecentSessions(_ enabled: Bool) {
        guard !isMetadataCorrupt else { return }
        var candidate = config
        candidate.exportRecentSessions = enabled
        var cleanupFailed = false
        do {
            try commitMetadata(candidate) {
                metadataError = nil
                guard !enabled, hasDirectoryConfigured else { return }
                do {
                    let removed = try withAuthorizedDirectory(createSubdirs: false) { handle in
                        try removeRecentSessionsExport(in: handle)
                    }
                    exportError = nil
                    if removed == .deleted {
                        statusNotice = "已关闭近期会话导出并删除本机 exports/recent_sessions.json。"
                    }
                } catch {
                    cleanupFailed = true
                    exportError = "已关闭近期会话导出选项，但无法删除本机 exports/recent_sessions.json（文件可能仍残留于磁盘，请检查权限或手动清理）。"
                    statusNotice = nil
                }
            }
        } catch BridgeFileBoundaryError.unconfirmedWrite {
            return
        } catch {
            if !enabled {
                metadataError = nil
                suspendAfterFailedRestriction(candidate, reason: "无法保存近期会话导出停用设置")
            } else {
                metadataError = "无法保存近期会话导出设置，未扩大导出范围。"
                statusNotice = nil
            }
            return
        }
        if !cleanupFailed && config.bridgeEnabled { refreshExports(now: Date()) }
    }

    func setAuthorizedScopes(_ scopes: [String]) {
        guard !isMetadataCorrupt else { return }
        let clean = Array(Set(scopes.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
        var candidate = config
        candidate.authorizedScopes = clean.isEmpty ? ["daily_study_plan"] : clean
        do {
            try commitMetadata(candidate)
            pendingProposals = []
            metadataError = nil
            if config.bridgeEnabled {
                refreshExports(now: Date())
            }
        } catch BridgeFileBoundaryError.unconfirmedWrite {
            return
        } catch {
            let previous = Set(config.authorizedScopes)
            let requested = Set(candidate.authorizedScopes)
            if !previous.isSubset(of: requested) {
                // Mixed narrowing/expansion may retain only the intersection, never the
                // unsaved additions. The bridge stays paused until the user retries.
                var restricted = config
                restricted.authorizedScopes = previous.intersection(requested).sorted()
                metadataError = nil
                suspendAfterFailedRestriction(restricted, reason: "无法保存缩小后的授权计划范围")
            } else {
                metadataError = "无法保存授权计划范围，未扩大导出范围。"
                statusNotice = nil
            }
        }
    }

    func openDirectoryInFinder() {
        do {
            _ = try withAuthorizedDirectory(createSubdirs: false) { handle in
                _ = NSWorkspace.shared.open(URL(fileURLWithPath: handle.canonicalRootPath, isDirectory: true))
            }
        } catch {
            if let path = config.displayFolderPath {
                _ = NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true))
            }
        }
    }

    // MARK: - Descriptor-Pinned POSIX File Boundary Helpers (R1)

    private func trimmedPath(_ url: URL) -> String {
        let p = url.path
        return (p.count > 1 && p.hasSuffix("/")) ? String(p.dropLast()) : p
    }

    private func isSafeSingleFileName(_ fileName: String) -> Bool {
        !fileName.isEmpty && !fileName.contains("/") && fileName != "." && fileName != ".."
    }

    private func withAuthorizedDirectory<T>(createSubdirs: Bool = true, _ work: (AuthorizedDirectoryHandle) throws -> T) throws -> T {
        let rawDirURL: URL
        var needsStop = false
        if let override = testDirectoryOverrideURL {
            rawDirURL = override
        } else {
            guard let bookmark = config.bookmarkData else {
                throw BridgeFileBoundaryError.missingAuthorization
            }
            var isStale = false
            let resolved = try URL(
                resolvingBookmarkData: bookmark,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            guard resolved.startAccessingSecurityScopedResource() else {
                throw BridgeFileBoundaryError.securityScopeDenied
            }
            needsStop = true
            guard !isStale else {
                resolved.stopAccessingSecurityScopedResource()
                throw BridgeFileBoundaryError.missingAuthorization
            }
            rawDirURL = resolved
        }
        defer {
            if needsStop { rawDirURL.stopAccessingSecurityScopedResource() }
        }

        let rawPath = trimmedPath(rawDirURL)
        let rootFD = open(rawPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard rootFD >= 0 else {
            throw BridgeFileBoundaryError.unsafeDirectoryBoundary("(root)")
        }
        var rootStat = stat()
        guard fstat(rootFD, &rootStat) == 0, (rootStat.st_mode & S_IFMT) == S_IFDIR,
              config.directoryIdentity == BridgeDirectoryIdentity(rootStat) else {
            close(rootFD)
            throw BridgeFileBoundaryError.unsafeDirectoryBoundary("(root)")
        }

        let canonicalPath = trimmedPath(rawDirURL.resolvingSymlinksInPath().standardizedFileURL)
        let handle = AuthorizedDirectoryHandle(rootFD: rootFD, canonicalRootPath: canonicalPath)

        if createSubdirs {
            for role in BridgeRoleDirectory.allCases {
                let roleFD = try handle.openRoleFD(role, createIfMissing: true)
                close(roleFD)
            }
        }
        return try work(handle)
    }

    private func listRequestFilenames(inInboxFD inboxFD: Int32) throws -> [String] {
        let dupFD = dup(inboxFD)
        guard dupFD >= 0 else {
            throw BridgeFileBoundaryError.unsafeDirectoryBoundary("inbox")
        }
        guard let dir = fdopendir(dupFD) else {
            close(dupFD)
            throw BridgeFileBoundaryError.unsafeDirectoryBoundary("inbox")
        }
        defer { closedir(dir) }

        var names: [String] = []
        while let entryPtr = readdir(dir) {
            var entry = entryPtr.pointee
            let name = withUnsafePointer(to: &entry.d_name) { ptr -> String in
                ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { cStr in
                    String(cString: cStr)
                }
            }
            guard !name.isEmpty, !name.hasPrefix("."), name.hasSuffix(".req.json") else { continue }
            names.append(name)
        }
        return names.sorted()
    }

    private func readValidatedIncomingFile(named fileName: String, inInboxFD inboxFD: Int32) throws -> ValidatedIncomingFile {
        guard isSafeSingleFileName(fileName), fileName.hasSuffix(".req.json") else {
            throw BridgeFileBoundaryError.unsafeFileType(fileName)
        }

        var preStat = stat()
        guard fstatat(inboxFD, fileName, &preStat, AT_SYMLINK_NOFOLLOW) == 0 else {
            if errno == ENOENT {
                throw BridgeFileBoundaryError.fileMissing(fileName)
            }
            throw BridgeFileBoundaryError.readFailed(fileName)
        }
        guard (preStat.st_mode & S_IFMT) == S_IFREG else {
            throw BridgeFileBoundaryError.unsafeFileType(fileName)
        }
        guard preStat.st_size >= 0 && preStat.st_size <= Int64(Self.maxIncomingRequestBytes) else {
            throw BridgeFileBoundaryError.fileTooLarge(fileName, preStat.st_size)
        }

        // O_NONBLOCK protects against opening a non-regular special node swapped after fstatat.
        let fileFD = openat(inboxFD, fileName, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if fileFD < 0 {
            if errno == ELOOP || errno == EISDIR {
                throw BridgeFileBoundaryError.unsafeFileType(fileName)
            }
            if errno == ENOENT {
                throw BridgeFileBoundaryError.fileMissing(fileName)
            }
            throw BridgeFileBoundaryError.readFailed(fileName)
        }
        defer { close(fileFD) }

        var st = stat()
        guard fstat(fileFD, &st) == 0 else {
            throw BridgeFileBoundaryError.readFailed(fileName)
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            throw BridgeFileBoundaryError.unsafeFileType(fileName)
        }
        guard st.st_size >= 0 && st.st_size <= Int64(Self.maxIncomingRequestBytes) else {
            throw BridgeFileBoundaryError.fileTooLarge(fileName, st.st_size)
        }

        var data = Data()
        data.reserveCapacity(Int(st.st_size))
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let n = read(fileFD, &buffer, buffer.count)
            if n > 0 {
                if data.count + n > Self.maxIncomingRequestBytes {
                    throw BridgeFileBoundaryError.fileTooLarge(fileName, Int64(data.count + n))
                }
                data.append(contentsOf: buffer[0..<n])
            } else if n == 0 {
                break
            } else if errno == EINTR {
                continue
            } else {
                throw BridgeFileBoundaryError.readFailed(fileName)
            }
        }
        let rawSHA = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return ValidatedIncomingFile(
            data: data,
            identity: BridgeFileIdentity(dev: st.st_dev, ino: st.st_ino, rawSHA256: rawSHA)
        )
    }

    private func writeDataAtomicSafely(_ data: Data, named fileName: String, inDirFD dirFD: Int32) throws {
        guard isSafeSingleFileName(fileName) else {
            throw BridgeFileBoundaryError.unsafeFileType(fileName)
        }
        var st = stat()
        if fstatat(dirFD, fileName, &st, AT_SYMLINK_NOFOLLOW) == 0,
           (st.st_mode & S_IFMT) != S_IFREG {
            throw BridgeFileBoundaryError.unsafeFileType(fileName)
        }

        let tempName = ".\(fileName).tmp.\(UUID().uuidString.prefix(8))"
        let tmpFD = openat(dirFD, tempName, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard tmpFD >= 0 else {
            throw BridgeFileBoundaryError.writeFailed(fileName)
        }

        var writeOK = true
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var offset = 0
            while offset < rawBuf.count {
                let written = write(tmpFD, base.advanced(by: offset), rawBuf.count - offset)
                if written > 0 {
                    offset += written
                } else if written < 0 && errno == EINTR {
                    continue
                } else {
                    writeOK = false
                    break
                }
            }
        }
        close(tmpFD)
        guard writeOK else {
            _ = unlinkat(dirFD, tempName, 0)
            throw BridgeFileBoundaryError.writeFailed(fileName)
        }

        if fstatat(dirFD, fileName, &st, AT_SYMLINK_NOFOLLOW) == 0,
           (st.st_mode & S_IFMT) != S_IFREG {
            _ = unlinkat(dirFD, tempName, 0)
            throw BridgeFileBoundaryError.unsafeFileType(fileName)
        }
        guard renameat(dirFD, tempName, dirFD, fileName) == 0 else {
            _ = unlinkat(dirFD, tempName, 0)
            throw BridgeFileBoundaryError.writeFailed(fileName)
        }
    }

    private func writeJSONAtomicSafely<T: Encodable>(_ value: T, named fileName: String, inDirFD dirFD: Int32) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(value)
        try writeDataAtomicSafely(data, named: fileName, inDirFD: dirFD)
    }

    private func withInboxClaims<T>(
        in inboxFD: Int32, _ work: (Int32) throws -> T
    ) throws -> T {
        // Only TomatoBar disposers use this private directory; the producer writes
        // to inbox/. Keep the directory locked through staging, checking and disposition.
        let directory = ".tomatobar-claims"
        guard mkdirat(inboxFD, directory, 0o700) == 0 || errno == EEXIST else {
            throw BridgeFileBoundaryError.unsafeDirectoryBoundary(directory)
        }
        let fd = openat(inboxFD, directory, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw BridgeFileBoundaryError.unsafeDirectoryBoundary(directory) }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(),
              (info.st_mode & 0o077) == 0,
              flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            throw BridgeFileBoundaryError.unsafeDirectoryBoundary(directory)
        }
        return try work(fd)
    }

    private func requeueClaim(_ name: String, from claimsFD: Int32, to inboxFD: Int32, preferred: String) throws {
        if renameatx_np(claimsFD, name, inboxFD, preferred, UInt32(RENAME_EXCL)) == 0 { return }
        if errno == EEXIST {
            let alternative = "recovered-\(UUID().uuidString).req.json"
            if renameatx_np(claimsFD, name, inboxFD, alternative, UInt32(RENAME_EXCL)) == 0 { return }
        }
        // Leave the staged entry intact; the next scan can retry.
        throw BridgeFileBoundaryError.moveFailed(name)
    }

    private func withClaimedInboxEntry<T>(
        named fileName: String,
        in inboxFD: Int32,
        _ work: (String, Int32) throws -> T?
    ) throws -> T? {
        guard isSafeSingleFileName(fileName), fileName.hasSuffix(".req.json") else {
            throw BridgeFileBoundaryError.unsafeFileType(fileName)
        }
        return try withInboxClaims(in: inboxFD) { claimsFD in
            let claim = "\(UUID().uuidString).req.json"
            guard renameatx_np(inboxFD, fileName, claimsFD, claim, UInt32(RENAME_EXCL)) == 0 else {
                if errno == ENOENT { return nil }
                throw BridgeFileBoundaryError.moveFailed(fileName)
            }
            let result: T?
            do {
                result = try work(claim, claimsFD)
            } catch {
                let dispositionError = error
                try requeueClaim(claim, from: claimsFD, to: inboxFD, preferred: fileName)
                throw dispositionError
            }
            if result == nil {
                try requeueClaim(claim, from: claimsFD, to: inboxFD, preferred: fileName)
            }
            return result
        }
    }

    private func recoverInboxClaims(in inboxFD: Int32) throws {
        try withInboxClaims(in: inboxFD) { claimsFD in
            for claim in try listRequestFilenames(inInboxFD: claimsFD) {
                guard UUID(uuidString: String(claim.dropLast(".req.json".count))) != nil else { continue }
                try requeueClaim(claim, from: claimsFD, to: inboxFD, preferred: "recovered-\(claim)")
            }
        }
    }

    private func removeVerifiedInboxFile(
        named fileName: String,
        expectedIdentity: BridgeFileIdentity,
        inInboxFD inboxFD: Int32
    ) throws -> Bool {
        try withClaimedInboxEntry(named: fileName, in: inboxFD) { claim, claimsFD -> Bool? in
            guard let current = try? readValidatedIncomingFile(named: claim, inInboxFD: claimsFD),
                  current.identity == expectedIdentity else { return nil }
            guard unlinkat(claimsFD, claim, 0) == 0 else {
                throw BridgeFileBoundaryError.deleteFailed(fileName)
            }
            return true
        } ?? false
    }

    private func uniqueRejectedName(for fileName: String, inRejectedFD rejectedFD: Int32) -> String {
        var destName = fileName
        var st = stat()
        if fstatat(rejectedFD, destName, &st, AT_SYMLINK_NOFOLLOW) == 0 || errno != ENOENT {
            let baseURL = URL(fileURLWithPath: fileName)
            let stem = baseURL.deletingPathExtension().lastPathComponent
            let ext = baseURL.pathExtension
            repeat {
                destName = ext.isEmpty
                    ? "\(stem)-\(UUID().uuidString.prefix(8))"
                    : "\(stem)-\(UUID().uuidString.prefix(8)).\(ext)"
            } while fstatat(rejectedFD, destName, &st, AT_SYMLINK_NOFOLLOW) == 0
        }
        return destName
    }

    private func quarantineUnsafeInboxEntry(
        named fileName: String,
        errorCode: BridgeErrorCode,
        reason: String,
        observedEntry: stat?,
        inInboxFD inboxFD: Int32,
        rejectedFD: Int32
    ) throws -> QuarantineMoveResult {
        guard let observedEntry else { return .skippedFileChanged }
        let destination = try withClaimedInboxEntry(named: fileName, in: inboxFD) { claim, claimsFD -> String? in
            var current = stat()
            guard fstatat(claimsFD, claim, &current, AT_SYMLINK_NOFOLLOW) == 0,
                  current.st_dev == observedEntry.st_dev, current.st_ino == observedEntry.st_ino,
                  (current.st_mode & S_IFMT) != S_IFREG ||
                    current.st_size < 0 || current.st_size > Int64(Self.maxIncomingRequestBytes) else {
                return nil
            }
            let name = uniqueRejectedName(for: fileName, inRejectedFD: rejectedFD)
            guard renameatx_np(claimsFD, claim, rejectedFD, name, UInt32(RENAME_EXCL)) == 0 else {
                throw BridgeFileBoundaryError.moveFailed(fileName)
            }
            return name
        }
        guard let destName = destination else { return .skippedFileChanged }
        do {
            let errObj: [String: String] = ["error_code": errorCode.rawValue, "reason": reason]
            let data = try JSONSerialization.data(withJSONObject: errObj, options: [.prettyPrinted, .sortedKeys])
            try writeDataAtomicSafely(data, named: "\(destName).error.json", inDirFD: rejectedFD)
            return .movedWithSidecar(destName: destName)
        } catch {
            return .movedWithoutSidecar(destName: destName)
        }
    }

    private func moveVerifiedInboxFileToRejected(
        named fileName: String,
        expectedIdentity: BridgeFileIdentity,
        errorCode: BridgeErrorCode? = nil,
        receipt: BridgeReceipt? = nil,
        inInboxFD inboxFD: Int32,
        rejectedFD: Int32
    ) throws -> QuarantineMoveResult {
        let destination = try withClaimedInboxEntry(named: fileName, in: inboxFD) { claim, claimsFD -> String? in
            guard let current = try? readValidatedIncomingFile(named: claim, inInboxFD: claimsFD),
                  current.identity == expectedIdentity else { return nil }
            let name = uniqueRejectedName(for: fileName, inRejectedFD: rejectedFD)
            guard renameatx_np(claimsFD, claim, rejectedFD, name, UInt32(RENAME_EXCL)) == 0 else {
                throw BridgeFileBoundaryError.moveFailed(fileName)
            }
            return name
        }
        guard let destName = destination else { return .skippedFileChanged }

        do {
            if let receipt {
                try writeJSONAtomicSafely(receipt, named: "\(destName).error.json", inDirFD: rejectedFD)
            } else if let errorCode {
                let errObj = ["error_code": errorCode.rawValue]
                let data = try JSONSerialization.data(withJSONObject: errObj, options: [.prettyPrinted])
                try writeDataAtomicSafely(data, named: "\(destName).error.json", inDirFD: rejectedFD)
            }
            return .movedWithSidecar(destName: destName)
        } catch {
            return .movedWithoutSidecar(destName: destName)
        }
    }

    private func safeReceiptFilename(for idempotencyKey: String, source: String) -> String {
        let raw = "\(source)-\(idempotencyKey)"
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-")
        var sanitized = ""
        for scalar in raw.unicodeScalars {
            sanitized.append(allowed.contains(scalar) ? Character(scalar) : "_")
        }
        sanitized = sanitized.replacingOccurrences(of: "..", with: "_")
        while sanitized.hasPrefix(".") {
            sanitized.removeFirst()
        }
        if sanitized.isEmpty { sanitized = "request" }
        if sanitized.count > 64 {
            sanitized = String(sanitized.prefix(64))
        }
        let digest = SHA256.hash(data: Data("\(source)|\(idempotencyKey)".utf8))
        let shortHash = digest.prefix(4).map { String(format: "%02x", $0) }.joined()
        return "\(sanitized)_\(shortHash).receipt.json"
    }

    private func writeReceipt(_ receipt: BridgeReceipt, inOutboxFD outboxFD: Int32) throws {
        let key = receipt.request_idempotency_key.isEmpty ? UUID().uuidString : receipt.request_idempotency_key
        let source = receipt.source.isEmpty ? "unknown" : receipt.source
        let fileName = safeReceiptFilename(for: key, source: source)
        try writeJSONAtomicSafely(receipt, named: fileName, inDirFD: outboxFD)
    }

    // MARK: - Shared Identity & Authorization Precheck (R2)

    private func precheckPendingItem(_ item: PendingBridgeItem, now: Date) -> PendingPrecheckOutcome {
        guard config.bridgeEnabled, !isMetadataCorrupt, item.generation == config.generation else {
            return .authorizationInvalidated("桥接未启用或配置已损坏，待确认提案已作废。")
        }
        let scopes = Set(config.authorizedScopes)
        if let scope = item.proposal.scope, !scopes.contains(scope) {
            return .unauthorizedScope("作用域「\(scope)」已撤销授权，原提案已作废。")
        }
        guard BridgeContract.isWithinAcceptanceWindow(createdAt: item.proposal.envelope.createdAt, at: now) else {
            return .expired("提案已超过有效时间，本次操作未改变记录或发送回执。")
        }
        do {
            return try withAuthorizedDirectory(createSubdirs: false) { handle in
                guard handle.canonicalRootPath == item.authorizedDirectoryPath else {
                    return .authorizationInvalidated("同步目录授权已变更，原待确认提案已作废。")
                }
                let inboxFD = try handle.openRoleFD(.inbox, createIfMissing: false)
                defer { close(inboxFD) }
                let current = try readValidatedIncomingFile(named: item.fileName, inInboxFD: inboxFD)
                guard current.identity == item.fileIdentity else {
                    return .fileChanged("原提案文件已变更（磁盘存在新版或不同文件），已取消本次操作且保留磁盘文件，请重新扫描预览。")
                }
                return .ok
            }
        } catch {
            return .fileChanged("原提案文件不可读、已移除或目录边界不合规，已取消本次操作且未删除磁盘文件，请重新扫描预览。")
        }
    }

    // MARK: - Inbox Scanning & Preview-Confirm Workflow

    func scanInboxIfEnabled() {
        guard config.bridgeEnabled, !isMetadataCorrupt, timer.storageError == nil else { return }
        scanInbox(now: Date())
    }

    func scanInbox(now: Date = Date()) {
        withActiveConsent(otherwise: ()) { scanInboxLocked(now: now) }
    }

    private func scanInboxLocked(now: Date) {
        guard config.bridgeEnabled else { return }
        guard !isMetadataCorrupt else {
            pendingProposals = []
            metadataError = "桥接配置已损坏，已暂停读取 inbox/。"
            return
        }
        guard timer.storageError == nil else {
            // REQ-A2: pause inbox consumption during storage error / lock without touching files.
            return
        }
        do {
            try withAuthorizedDirectory { handle in
                let inboxFD = try handle.openRoleFD(.inbox, createIfMissing: true)
                defer { close(inboxFD) }
                let rejectedFD = try handle.openRoleFD(.rejected, createIfMissing: true)
                defer { close(rejectedFD) }
                let outboxFD = try handle.openRoleFD(.outbox, createIfMissing: true)
                defer { close(outboxFD) }

                let inboxURL = URL(fileURLWithPath: handle.canonicalRootPath, isDirectory: true)
                    .appendingPathComponent("inbox", isDirectory: true)
                // Requeue an interrupted claim before enumerating; never replace a producer's entry.
                try recoverInboxClaims(in: inboxFD)
                let entryNames = try listRequestFilenames(inInboxFD: inboxFD)
                let scopes = Set(config.authorizedScopes)

                pendingProposals.removeAll { item in
                    guard item.authorizedDirectoryPath == handle.canonicalRootPath else { return true }
                    if let scope = item.proposal.scope, !scopes.contains(scope) { return true }
                    guard let validated = try? readValidatedIncomingFile(named: item.fileName, inInboxFD: inboxFD),
                          validated.identity == item.fileIdentity else {
                        return true
                    }
                    return false
                }

                var receiptErrs: [String] = []
                var quarantineErrs: [String] = []
                var scanErrs: [String] = []

                for fileName in entryNames {
                    var observedStat = stat()
                    let observedEntry = fstatat(inboxFD, fileName, &observedStat, AT_SYMLINK_NOFOLLOW) == 0
                        ? observedStat : nil
                    let validated: ValidatedIncomingFile
                    do {
                        validated = try readValidatedIncomingFile(named: fileName, inInboxFD: inboxFD)
                    } catch BridgeFileBoundaryError.unsafeFileType {
                        pendingProposals.removeAll { $0.fileName == fileName }
                        do {
                            let moveRes = try quarantineUnsafeInboxEntry(
                                named: fileName,
                                errorCode: .INVALID_SCHEMA,
                                reason: "unsafe_non_regular_inbox_entry",
                                observedEntry: observedEntry,
                                inInboxFD: inboxFD,
                                rejectedFD: rejectedFD
                            )
                            switch moveRes {
                            case .movedWithSidecar(let dest):
                                quarantineErrs.append("已安全隔离非普通文件 \(fileName) 至 rejected/\(dest)（未读取内容）")
                            case .movedWithoutSidecar(let dest):
                                quarantineErrs.append("非普通文件 \(fileName) 已移入 rejected/\(dest)（未读取内容），但错误诊断文件写入失败")
                            case .skippedFileChanged:
                                break
                            }
                        } catch {
                            quarantineErrs.append("无法隔离非普通文件 \(fileName)，未读取内容；请重新扫描以恢复待处理文件")
                        }
                        continue
                    } catch BridgeFileBoundaryError.fileTooLarge {
                        pendingProposals.removeAll { $0.fileName == fileName }
                        do {
                            let moveRes = try quarantineUnsafeInboxEntry(
                                named: fileName,
                                errorCode: .INVALID_SCHEMA,
                                reason: "incoming_request_exceeds_1mb_limit",
                                observedEntry: observedEntry,
                                inInboxFD: inboxFD,
                                rejectedFD: rejectedFD
                            )
                            switch moveRes {
                            case .movedWithSidecar(let dest):
                                quarantineErrs.append("已安全隔离超限文件 \(fileName) 至 rejected/\(dest)（未读取内容）")
                            case .movedWithoutSidecar(let dest):
                                quarantineErrs.append("超限文件 \(fileName) 已移入 rejected/\(dest)（未读取内容），但错误诊断文件写入失败")
                            case .skippedFileChanged:
                                break
                            }
                        } catch {
                            quarantineErrs.append("无法隔离超限文件 \(fileName)，未读取内容；请重新扫描以恢复待处理文件")
                        }
                        continue
                    } catch {
                        scanErrs.append("读取收件箱文件失败：\(fileName)")
                        continue
                    }

                    pendingProposals.removeAll {
                        $0.fileName == fileName && $0.fileIdentity != validated.identity
                    }

                    let eval = BridgeContract.evaluateIncomingRequest(
                        rawJSONData: validated.data,
                        against: timer.state,
                        authorizedScopes: scopes,
                        at: now
                    )
                    switch eval {
                    case let .pendingConfirmation(proposal):
                        let dupIndex = pendingProposals.firstIndex {
                            $0.proposal.envelope.source == proposal.envelope.source &&
                            $0.proposal.envelope.idempotencyKey == proposal.envelope.idempotencyKey
                        }
                        if let dupIndex {
                            let existingHash = pendingProposals[dupIndex].proposal.localComputedContentHash
                            if existingHash != proposal.localComputedContentHash {
                                let conflictReceipt = BridgeReceipt(
                                    schema_version: BridgeContract.supportedSchemaVersion,
                                    request_idempotency_key: proposal.envelope.idempotencyKey,
                                    source: proposal.envelope.source,
                                    op: proposal.envelope.op.rawValue,
                                    status: "rejected",
                                    error_code: BridgeErrorCode.IDEMPOTENCY_CONFLICT.rawValue,
                                    processed_at: BridgeContract.formatISO8601UTC(now),
                                    target_id: nil,
                                    local_payload_sha256: proposal.localComputedContentHash
                                )
                                do {
                                    try writeReceipt(conflictReceipt, inOutboxFD: outboxFD)
                                } catch {
                                    receiptErrs.append("写入幂等冲突回执失败（\(fileName) 已保留在 inbox/ 待重试）")
                                    continue
                                }
                                do {
                                    let moveRes = try moveVerifiedInboxFileToRejected(
                                        named: fileName,
                                        expectedIdentity: validated.identity,
                                        errorCode: .IDEMPOTENCY_CONFLICT,
                                        receipt: conflictReceipt,
                                        inInboxFD: inboxFD,
                                        rejectedFD: rejectedFD
                                    )
                                    if case let .movedWithoutSidecar(dest) = moveRes {
                                        quarantineErrs.append("幂等冲突文件已移入 rejected/\(dest)，但错误诊断文件写入失败（未留在 inbox/）")
                                    }
                                } catch {
                                    quarantineErrs.append("幂等冲突回执已写入 outbox/，但移入 rejected/ 失败（\(fileName) 仍在 inbox/）")
                                }
                            } else {
                                continue
                            }
                        } else {
                            pendingProposals.append(PendingBridgeItem(
                                proposal: proposal,
                                sourceFileURL: inboxURL.appendingPathComponent(fileName),
                                fileName: fileName,
                                generation: config.generation,
                                authorizedDirectoryPath: handle.canonicalRootPath,
                                fileIdentity: validated.identity,
                                staleRefreshNotice: nil
                            ))
                        }

                    case let .duplicateIgnored(receipt):
                        do {
                            try writeReceipt(receipt, inOutboxFD: outboxFD)
                        } catch {
                            receiptErrs.append("写入重复请求回执失败（\(fileName) 已保留在 inbox/ 待重试）")
                            continue
                        }
                        do {
                            _ = try removeVerifiedInboxFile(
                                named: fileName,
                                expectedIdentity: validated.identity,
                                inInboxFD: inboxFD
                            )
                            pendingProposals.removeAll { $0.fileName == fileName }
                        } catch {
                            quarantineErrs.append("重复请求回执已写入 outbox/，但清理 inbox/\(fileName) 失败（仍在 inbox/）")
                        }

                    case let .previouslyRejected(receipt):
                        do {
                            try writeReceipt(receipt, inOutboxFD: outboxFD)
                        } catch {
                            receiptErrs.append("写入已拒绝回执失败（\(fileName) 已保留在 inbox/ 待重试）")
                            continue
                        }
                        do {
                            let moveRes = try moveVerifiedInboxFileToRejected(
                                named: fileName,
                                expectedIdentity: validated.identity,
                                receipt: receipt,
                                inInboxFD: inboxFD,
                                rejectedFD: rejectedFD
                            )
                            pendingProposals.removeAll { $0.fileName == fileName }
                            if case let .movedWithoutSidecar(dest) = moveRes {
                                quarantineErrs.append("已拒绝重投已移入 rejected/\(dest)，但错误诊断文件写入失败（未留在 inbox/）")
                            }
                        } catch {
                            quarantineErrs.append("已拒绝回执已写入 outbox/，但移入 rejected/ 失败（\(fileName) 仍在 inbox/）")
                        }

                    case .alreadyQueued:
                        continue

                    case let .rejected(code, receipt):
                        if code == .SOURCE_MISMATCH {
                            // This input is outside Muse's lane. Leave it in place without
                            // copying payload, filename, key or hash to any delivery output.
                            let notice = "Muse 收件箱含其他来源的文件。请自行移出，使用「助手提案」导入。"
                            if !scanErrs.contains(notice) { scanErrs.append(notice) }
                            continue
                        }
                        if !receipt.request_idempotency_key.isEmpty {
                            do {
                                try writeReceipt(receipt, inOutboxFD: outboxFD)
                            } catch {
                                receiptErrs.append("写入拒绝回执失败（\(fileName) 已保留在 inbox/ 待重试）")
                                continue
                            }
                        }
                        do {
                            let moveRes = try moveVerifiedInboxFileToRejected(
                                named: fileName,
                                expectedIdentity: validated.identity,
                                errorCode: code,
                                receipt: receipt,
                                inInboxFD: inboxFD,
                                rejectedFD: rejectedFD
                            )
                            pendingProposals.removeAll { $0.fileName == fileName }
                            if case let .movedWithoutSidecar(dest) = moveRes {
                                quarantineErrs.append("无效请求已移入 rejected/\(dest)，但错误诊断文件写入失败（未留在 inbox/）")
                            }
                        } catch {
                            quarantineErrs.append("拒绝回执已写入 outbox/，但移入 rejected/ 失败（\(fileName) 仍在 inbox/）")
                        }
                    }
                }
                config.lastScannedAt = now
                receiptError = receiptErrs.isEmpty ? nil : receiptErrs.joined(separator: "；")
                quarantineError = quarantineErrs.isEmpty ? nil : quarantineErrs.joined(separator: "；")
                scanError = scanErrs.isEmpty ? nil : scanErrs.joined(separator: "；")
            }
        } catch {
            scanError = "无法安全扫描同步目录 inbox/，请检查目录授权或角色子目录是否被替换为链接。"
        }
    }

    @discardableResult
    func confirmPendingItem(
        id: UUID,
        userChoices: [String: BridgeConflictChoice]? = nil,
        now: Date = Date()
    ) -> BridgeConfirmOutcome {
        guard timer.storageError == nil else {
            return .storageLocked
        }
        guard let item = pendingProposals.first(where: { $0.id == id }) else {
            return .missingItem
        }

        return withActiveConsent(otherwise: .authorizationInvalidated) {
            confirmLocked(item, userChoices: userChoices, now: now)
        }
    }

    private func confirmLocked(_ item: PendingBridgeItem, userChoices: [String: BridgeConflictChoice]?,
                               now: Date) -> BridgeConfirmOutcome {
        let id = item.id
        switch precheckPendingItem(item, now: now) {
        case .ok:
            break
        case let .authorizationInvalidated(msg):
            pendingProposals = []
            scanError = msg
            return .authorizationInvalidated
        case let .unauthorizedScope(msg):
            pendingProposals.removeAll { $0.id == id }
            scanError = msg
            return .rejected(.UNAUTHORIZED_SCOPE)
        case let .expired(msg):
            pendingProposals.removeAll { $0.id == id }
            scanError = msg
            return .rejected(.EXPIRED_REQUEST)
        case let .fileChanged(msg):
            pendingProposals.removeAll { $0.id == id }
            scanError = msg
            return .fileChanged
        }

        let outcome = timer.applyConfirmedBridgeProposal(
            item.proposal, userChoices: userChoices, clock: confirmationClock
        )

        switch outcome {
        case let .success(receipt):
            var fileReplacedNote: String? = nil
            do {
                try withAuthorizedDirectory { handle in
                    let outboxFD = try handle.openRoleFD(.outbox, createIfMissing: true)
                    defer { close(outboxFD) }
                    try writeReceipt(receipt, inOutboxFD: outboxFD)
                    receiptError = nil

                    let inboxFD = try handle.openRoleFD(.inbox, createIfMissing: false)
                    defer { close(inboxFD) }
                    do {
                        let removed = try removeVerifiedInboxFile(
                            named: item.fileName,
                            expectedIdentity: item.fileIdentity,
                            inInboxFD: inboxFD
                        )
                        if !removed {
                            fileReplacedNote = "（磁盘已有新版文件，未误删）"
                        }
                    } catch {
                        quarantineError = "记录已写入且回执已送达 outbox/，但删除 inbox/\(item.fileName) 失败（下次重扫会恢复未收尾的请求并按幂等处理）。"
                    }
                }
            } catch {
                receiptError = "记录已写入主库，但回执写入 outbox/ 失败；原请求文件已保留在 inbox/，修复权限后重新扫描将按幂等账本自动补写回执。"
            }
            pendingProposals.removeAll { $0.id == id }
            refreshExports(now: now)
            if bridgeError == nil {
                statusNotice = "已确认并原子写入：\(item.fileName)\(fileReplacedNote ?? "")"
            } else if receiptError != nil || quarantineError != nil {
                statusNotice = nil
            }
            return .applied(receipt)

        case let .failure(code):
            if code == .STORAGE_LOCKED {
                return .storageLocked
            }
            if code == .EXPIRED_REQUEST {
                // The final domain check can outlive the preview's earlier check.
                // Treat an expired click as a UI result, not a rejected delivery.
                pendingProposals.removeAll { $0.id == id }
                scanError = "提案已超过有效时间，本次操作未改变记录或发送回执。"
                return .rejected(.EXPIRED_REQUEST)
            }
            if code == .PREVIEW_STALE {
                onBeforeStaleRefreshForTesting?()
                do {
                    let refreshOutcome: BridgeConfirmOutcome = try withAuthorizedDirectory(createSubdirs: false) { handle in
                        guard handle.canonicalRootPath == item.authorizedDirectoryPath else {
                            return .authorizationInvalidated
                        }
                        let inboxFD = try handle.openRoleFD(.inbox, createIfMissing: false)
                        defer { close(inboxFD) }
                        let validated = try readValidatedIncomingFile(named: item.fileName, inInboxFD: inboxFD)
                        guard validated.identity == item.fileIdentity else {
                            return .fileChanged
                        }
                        let inboxURL = URL(fileURLWithPath: handle.canonicalRootPath, isDirectory: true)
                            .appendingPathComponent("inbox", isDirectory: true)
                        let eval = BridgeContract.evaluateIncomingRequest(
                            rawJSONData: validated.data,
                            against: timer.state,
                            authorizedScopes: Set(config.authorizedScopes),
                            at: now,
                            proposalID: UUID()
                        )
                        if case let .pendingConfirmation(refreshed) = eval {
                            if let currentIndex = pendingProposals.firstIndex(where: { $0.id == id }) {
                                pendingProposals[currentIndex] = PendingBridgeItem(
                                    proposal: refreshed,
                                    sourceFileURL: inboxURL.appendingPathComponent(item.fileName),
                                    fileName: item.fileName,
                                    generation: config.generation,
                                    authorizedDirectoryPath: handle.canonicalRootPath,
                                    fileIdentity: validated.identity,
                                    staleRefreshNotice: "预览期间本地任务或状态发生了变化，已为您刷新最新差异并重置冲突选项，请复核后再确认。"
                                )
                            }
                            return .previewStaleRefreshed
                        } else if case let .rejected(rejCode, rejReceipt) = eval {
                            let outboxFD = try handle.openRoleFD(.outbox, createIfMissing: true)
                            defer { close(outboxFD) }
                            do {
                                try writeReceipt(rejReceipt, inOutboxFD: outboxFD)
                            } catch {
                                receiptError = "提案已失效，且写入回执失败（\(item.fileName) 已保留在 inbox/ 待重试）。"
                                pendingProposals.removeAll { $0.id == id }
                                return .rejected(rejCode)
                            }
                            let rejectedFD = try handle.openRoleFD(.rejected, createIfMissing: true)
                            defer { close(rejectedFD) }
                            do {
                                let moveRes = try moveVerifiedInboxFileToRejected(
                                    named: item.fileName,
                                    expectedIdentity: validated.identity,
                                    errorCode: rejCode,
                                    receipt: rejReceipt,
                                    inInboxFD: inboxFD,
                                    rejectedFD: rejectedFD
                                )
                                if case let .movedWithoutSidecar(dest) = moveRes {
                                    quarantineError = "失效提案已移入 rejected/\(dest)，但错误诊断文件写入失败（未留在 inbox/）"
                                }
                            } catch {
                                quarantineError = "失效提案回执已写入 outbox/，但移入 rejected/ 失败（\(item.fileName) 仍在 inbox/）"
                            }
                            pendingProposals.removeAll { $0.id == id }
                            return .rejected(rejCode)
                        } else {
                            pendingProposals.removeAll { $0.id == id }
                            return .rejected(.PREVIEW_STALE)
                        }
                    }
                    if refreshOutcome == .authorizationInvalidated {
                        pendingProposals = []
                        scanError = "同步目录授权已变更，原待确认提案已作废。"
                    } else if refreshOutcome == .fileChanged {
                        pendingProposals.removeAll { $0.id == id }
                        scanError = "原提案文件在刷新预览时已变更或不再合规，已取消刷新且保留磁盘文件，请重新扫描预览。"
                    }
                    return refreshOutcome
                } catch {
                    pendingProposals.removeAll { $0.id == id }
                    scanError = "刷新预览失败（文件不合规、超限或目录边界异常），已保留磁盘文件且未读取。"
                    return .fileChanged
                }
            }

            let receipt = BridgeReceipt(
                schema_version: BridgeContract.supportedSchemaVersion,
                request_idempotency_key: item.proposal.envelope.idempotencyKey,
                source: item.proposal.envelope.source,
                op: item.proposal.envelope.op.rawValue,
                status: "rejected",
                error_code: code.rawValue,
                processed_at: BridgeContract.formatISO8601UTC(now),
                target_id: nil,
                local_payload_sha256: item.proposal.localComputedContentHash
            )
            do {
                try withAuthorizedDirectory { handle in
                    guard handle.canonicalRootPath == item.authorizedDirectoryPath else { return }
                    let outboxFD = try handle.openRoleFD(.outbox, createIfMissing: true)
                    defer { close(outboxFD) }
                    try writeReceipt(receipt, inOutboxFD: outboxFD)

                    let inboxFD = try handle.openRoleFD(.inbox, createIfMissing: false)
                    defer { close(inboxFD) }
                    let rejectedFD = try handle.openRoleFD(.rejected, createIfMissing: true)
                    defer { close(rejectedFD) }
                    do {
                        let moveRes = try moveVerifiedInboxFileToRejected(
                            named: item.fileName,
                            expectedIdentity: item.fileIdentity,
                            errorCode: code,
                            receipt: receipt,
                            inInboxFD: inboxFD,
                            rejectedFD: rejectedFD
                        )
                        if case let .movedWithoutSidecar(dest) = moveRes {
                            quarantineError = "被拒文件已移入 rejected/\(dest)，但错误诊断文件写入失败（未留在 inbox/）"
                        }
                    } catch {
                        quarantineError = "拒绝回执已写入 outbox/，但移入 rejected/ 失败（\(item.fileName) 仍在 inbox/）"
                    }
                }
            } catch {
                receiptError = "写入拒绝回执失败（\(item.fileName) 已保留在 inbox/ 待重试）。"
            }
            pendingProposals.removeAll { $0.id == id }
            return .rejected(code)
        }
    }

    @discardableResult
    func rejectPendingItem(id: UUID, now: Date = Date()) -> Bool {
        guard timer.storageError == nil else { return false }
        guard let item = pendingProposals.first(where: { $0.id == id }) else { return false }

        return withActiveConsent(otherwise: false) { rejectLocked(item, now: now) }
    }

    private func rejectLocked(_ item: PendingBridgeItem, now: Date) -> Bool {
        let id = item.id
        // R2: Reject MUST share the exact same authorization, scope & object-identity precheck as confirm;
        // stale/invalidated previews NEVER mutate appliedRequestLedger or emit outbox receipts.
        switch precheckPendingItem(item, now: now) {
        case .ok:
            break
        case let .authorizationInvalidated(msg):
            pendingProposals = []
            scanError = msg
            return false
        case let .unauthorizedScope(msg), let .expired(msg), let .fileChanged(msg):
            pendingProposals.removeAll { $0.id == id }
            scanError = msg
            return false
        }

        let res = timer.rejectBridgeProposal(item.proposal)
        guard case let .success(receipt) = res else {
            if case .failure(.EXPIRED_REQUEST) = res {
                scanError = "提案已超过有效时间，本次操作未改变记录或发送回执。"
            } else {
                scanError = "无法拒绝提案：请求已被终结（已应用或已拒绝）或存储不可用。"
            }
            pendingProposals.removeAll { $0.id == id }
            return false
        }

        do {
            try withAuthorizedDirectory { handle in
                let outboxFD = try handle.openRoleFD(.outbox, createIfMissing: true)
                defer { close(outboxFD) }
                try writeReceipt(receipt, inOutboxFD: outboxFD)
                receiptError = nil

                let inboxFD = try handle.openRoleFD(.inbox, createIfMissing: false)
                defer { close(inboxFD) }
                let rejectedFD = try handle.openRoleFD(.rejected, createIfMissing: true)
                defer { close(rejectedFD) }

                do {
                    let moveRes = try moveVerifiedInboxFileToRejected(
                        named: item.fileName,
                        expectedIdentity: item.fileIdentity,
                        receipt: receipt,
                        inInboxFD: inboxFD,
                        rejectedFD: rejectedFD
                    )
                    switch moveRes {
                    case .movedWithSidecar:
                        quarantineError = nil
                        statusNotice = "已拒绝提案：\(item.fileName)（不会再次自动排队）"
                    case let .movedWithoutSidecar(dest):
                        quarantineError = "已记录拒绝并移入 rejected/\(dest)，但错误诊断文件写入失败（原文件未留在 inbox/）"
                        statusNotice = nil
                    case .skippedFileChanged:
                        statusNotice = "已拒绝原提案：\(item.fileName)（磁盘已有新版文件，已原样保留）"
                    }
                } catch {
                    quarantineError = "已在主库记录拒绝且回执已写入 outbox/，但移入 rejected/ 失败（\(item.fileName) 仍在 inbox/）"
                    statusNotice = nil
                }
            }
        } catch {
            receiptError = "已在主库记录拒绝，但回执写入 outbox/ 失败；原请求文件已保留在 inbox/，修复后重新扫描将自动补写回执。"
            statusNotice = nil
        }
        pendingProposals.removeAll { $0.id == id }
        return true
    }

    // MARK: - Whitelist Exports & Clear/Stop Semantics (B4 & R4)

    private func removeRecentSessionsExport(in handle: AuthorizedDirectoryHandle) throws -> RecentSessionsRemovalResult {
        guard let exportsFD = try handle.openRoleFDIfExists(.exports) else {
            return .confirmedAbsent
        }
        defer { close(exportsFD) }

        var st = stat()
        if fstatat(exportsFD, "recent_sessions.json", &st, AT_SYMLINK_NOFOLLOW) != 0 {
            if errno == ENOENT {
                return .confirmedAbsent
            }
            throw BridgeFileBoundaryError.deleteFailed("recent_sessions.json")
        }
        guard (st.st_mode & S_IFMT) == S_IFREG,
              unlinkat(exportsFD, "recent_sessions.json", 0) == 0 else {
            throw BridgeFileBoundaryError.deleteFailed("recent_sessions.json")
        }
        return .deleted
    }

    func refreshExportsIfEnabled() {
        guard config.bridgeEnabled, !isMetadataCorrupt, timer.storageError == nil else { return }
        refreshExports(now: Date())
    }

    func refreshExports(now: Date = Date()) {
        if inTransaction {
            queuedExport = now
            return
        }
        withActiveConsent(otherwise: ()) { refreshExportsLocked(now: now) }
    }

    private func refreshExportsLocked(now: Date) {
        do {
            try withAuthorizedDirectory { handle in
                let exportsFD = try handle.openRoleFD(.exports, createIfMissing: true)
                defer { close(exportsFD) }
                let scopes = Set(config.authorizedScopes)
                let cal = Calendar.current

                let summary = BridgeContract.buildSummaryExport(
                    state: timer.state,
                    day: now,
                    authorizedScopes: scopes,
                    exportedAt: now,
                    calendar: cal
                )
                try writeJSONAtomicSafely(summary, named: "summary.json", inDirFD: exportsFD)

                let tasks = BridgeContract.buildTasksExport(
                    state: timer.state,
                    authorizedScopes: scopes,
                    exportedAt: now,
                    calendar: cal
                )
                try writeJSONAtomicSafely(tasks, named: "tasks.json", inDirFD: exportsFD)

                let reflections = BridgeContract.buildSharedReflectionsExport(
                    state: timer.state,
                    authorizedScopes: scopes,
                    exportedAt: now
                )
                try writeJSONAtomicSafely(reflections, named: "reflections_shared.json", inDirFD: exportsFD)

                if config.exportRecentSessions {
                    let recent = BridgeContract.buildRecentSessionsExport(
                        state: timer.state,
                        referenceDate: now,
                        authorizedScopes: scopes,
                        exportedAt: now,
                        calendar: cal
                    )
                    try writeJSONAtomicSafely(recent, named: "recent_sessions.json", inDirFD: exportsFD)
                } else {
                    _ = try removeRecentSessionsExport(in: handle)
                }

                config.lastExportedAt = now
                exportError = nil
            }
        } catch BridgeFileBoundaryError.deleteFailed(let file) {
            exportError = "撤回并删除 exports/\(file) 失败，文件可能仍残留于磁盘，请检查目录权限。"
            statusNotice = nil
        } catch {
            exportError = "导出本地快照失败，请检查所选目录权限与子目录边界是否仍然有效。"
        }
    }

    /// B4 / R4: Stops in-memory publishing, persists disable, deletes ONLY app-owned export files,
    /// distinguishes ENOENT from access/boundary errors, and accurately reports any residual failure.
    @discardableResult
    func stopAndClearLocalExports() -> BridgeStopAndClearResult {
        config.bridgeEnabled = false
        pendingProposals = []

        do {
            return try withConsentLock {
                try verifySnapshot()
                guard !isMetadataCorrupt else { throw POSIXError(.EINVAL) }
                return stopAndClearLocked()
            }
        } catch {
            let notice = "本实例已暂停，但无法锁定或核实授权。未持久化停用，未清理本地快照；请核对其他实例后重试。"
            stopClearError = notice
            statusNotice = nil
            return BridgeStopAndClearResult(inMemoryStopped: true, persistedDisabled: false,
                                            deletedFiles: [], failedFiles: [], directoryError: notice)
        }
    }

    private func stopAndClearLocked() -> BridgeStopAndClearResult {
        var persistedDisabled = true
        var persistError: String? = nil
        do {
            // Distinguish an interrupted cleanup from a deliberate pause.
            // Restart only warns. It never deletes files without a new user action.
            var stopping = config
            stopping.cleanupPending = true
            try saveConsentLocked(stopping)
            metadataError = nil
        } catch BridgeFileBoundaryError.unconfirmedWrite {
            persistedDisabled = false
            persistError = "写入后未能确认停用，重启后可能恢复旧配置"
        } catch {
            persistedDisabled = false
            persistError = "无法将停用状态持久化到 bridge-state.json（重启后可能恢复旧配置）"
        }

        // On write failure retain R4 best-effort cleanup ONLY under the same
        // lock, for the same verified destination. Never call it durable.
        var deletedFiles: [String] = []
        var failedFiles: [String] = []
        var directoryError: String? = nil

        do {
            try verifySnapshot()
            try withAuthorizedDirectory(createSubdirs: false) { handle in
                guard let exportsFD = try handle.openRoleFDIfExists(.exports) else {
                    return
                }
                defer { close(exportsFD) }

                for name in Self.ownedExportFilenames {
                    var st = stat()
                    if fstatat(exportsFD, name, &st, AT_SYMLINK_NOFOLLOW) != 0 {
                        if errno == ENOENT { continue }
                        failedFiles.append(name)
                        continue
                    }
                    guard (st.st_mode & S_IFMT) == S_IFREG,
                          unlinkat(exportsFD, name, 0) == 0 else {
                        failedFiles.append(name)
                        continue
                    }
                    deletedFiles.append(name)
                }
            }
        } catch BridgeFileBoundaryError.unsafeDirectoryBoundary(let name) {
            directoryError = "子目录边界校验失败（\(name)），未删除其中文件（如此前已写入，文件可能仍残留）"
        } catch {
            directoryError = "无法访问同步目录清理 exports/（文件可能仍残留）"
        }

        if persistedDisabled {
            // A legacy writer can ignore the lock, even during partial cleanup.
            do {
                try verifySnapshot()
                if failedFiles.isEmpty && directoryError == nil {
                    var finished = config
                    finished.cleanupPending = nil
                    try saveConsentLocked(finished)
                }
            } catch {
                persistedDisabled = (try? verifySnapshot()) != nil
                if persistedDisabled {
                    directoryError = "已停用，但无法记录清理完成状态。请核查目录并重试清理。"
                } else {
                    persistError = "清理期间配置被更改或无法读取，无法确认停用。请退出所有旧版并重新核对授权。"
                }
            }
        }

        let result = BridgeStopAndClearResult(
            inMemoryStopped: true,
            persistedDisabled: persistedDisabled,
            deletedFiles: deletedFiles,
            failedFiles: failedFiles,
            directoryError: directoryError
        )

        if result.isFullyClean {
            stopClearError = nil
            exportError = nil
            scanError = nil
            statusNotice = "当前进程已停止发布并已持久化停用；已删除 \(deletedFiles.count) 个应用导出文件（其它自建文件保留）。请退出不支持跨进程撤权的旧版本；无法收回此前已被 Muse 读入 Meta 云端的数据。"
        } else {
            var issues: [String] = ["当前进程已停止发布（注意：本机清理无法收回此前已被 Muse 读入 Meta 云端的数据）"]
            if let persistError { issues.append(persistError) }
            if let directoryError { issues.append(directoryError) }
            if !failedFiles.isEmpty {
                issues.append("以下应用导出文件删除失败（仍可能残留）：\(failedFiles.joined(separator: ", "))")
            }
            stopClearError = issues.joined(separator: "；")
            statusNotice = nil
        }
        return result
    }

    func manualRefreshSnapshotAndScan(now: Date = Date()) {
        guard config.bridgeEnabled else {
            statusNotice = "桥接当前未启用，仅保留本机数据（不刷新 exports/）。"
            return
        }
        refreshExports(now: now)
        scanInbox(now: now)
        if bridgeError == nil {
            statusNotice = "已刷新本机快照并扫描收件箱（不代表远端 Muse 当前在线）。"
        } else {
            statusNotice = nil
        }
    }

    func localScopeDiagnostics() -> (authorizedScopes: [String], authorizedTaskCount: Int, excludedLocalTaskCount: Int, sharedReflectionsCount: Int) {
        let scopes = Set(config.authorizedScopes)
        let authorizedCount = timer.state.todos.filter {
            BridgeContract.isTodoAuthorizedForExport($0, authorizedScopes: scopes)
        }.count
        let totalCount = timer.state.todos.count
        let sharedRefCount = timer.state.reflections.filter { $0.shareWithMuse && !$0.source.isManualAssistantOnly }.count
        return (config.authorizedScopes, authorizedCount, max(0, totalCount - authorizedCount), sharedRefCount)
    }
}
