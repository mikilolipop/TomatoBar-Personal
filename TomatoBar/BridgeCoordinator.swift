import AppKit
import CryptoKit
import Darwin
import Foundation
import SwiftUI

struct BridgeTransportConfig: Codable, Equatable {
    var bridgeEnabled: Bool = false
    var exportRecentSessions: Bool = false
    var bookmarkData: Data?
    var displayFolderPath: String?
    var authorizedScopes: [String] = ["daily_study_plan"]
    var lastExportedAt: Date?
    var lastScannedAt: Date?
    var privacyDisclosureAcknowledged: Bool = false
}

struct PendingBridgeItem: Identifiable, Equatable {
    var id: UUID { proposal.id }
    var proposal: BridgePendingProposal
    let sourceFileURL: URL
    let fileName: String
    let authorizedDirectoryPath: String
    let sourceFileRawSHA256: String
    var staleRefreshNotice: String?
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
    @Published private(set) var bridgeError: String?
    @Published var statusNotice: String?

    let timer: TBTimer
    let metadataURL: URL
    private var testDirectoryOverrideURL: URL?

    static let maxIncomingRequestBytes = 1_048_576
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
        case securityScopeDenied
        case unsafeDirectoryBoundary(String)
        case unsafeFileType(String)
        case fileTooLarge(String, Int64)
        case readFailed(String)
        case writeFailed(String)
        case moveFailed(String)
        case deleteFailed(String)
    }

    private struct ValidatedIncomingFile {
        let data: Data
        let rawFileSHA256: String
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
        testDirectoryOverrideURL: URL? = nil
    ) {
        self.timer = timer
        self.testDirectoryOverrideURL = testDirectoryOverrideURL
        self.metadataURL = metadataURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TomatoBarPersonal", isDirectory: true)
            .appendingPathComponent("bridge-state.json")
        loadMetadata()
    }

    private func loadMetadata() {
        guard FileManager.default.fileExists(atPath: metadataURL.path) else {
            config = BridgeTransportConfig()
            isMetadataCorrupt = false
            bridgeError = nil
            return
        }
        do {
            let data = try Data(contentsOf: metadataURL)
            let decoded = try JSONDecoder().decode(BridgeTransportConfig.self, from: data)
            config = decoded
            isMetadataCorrupt = false
            bridgeError = nil
        } catch {
            // B2/§5.1 fail-closed: keep corrupt metadata untouched and pause automation without clearing FocusState ledger.
            config = BridgeTransportConfig()
            config.bridgeEnabled = false
            pendingProposals = []
            isMetadataCorrupt = true
            bridgeError = "桥接配置文件已损坏，已暂停自动消费与导出。主库防重账本未受影响，请重新选择同步目录恢复。"
        }
    }

    private func saveMetadata() throws {
        try FileManager.default.createDirectory(at: metadataURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(config).write(to: metadataURL, options: .atomic)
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
            let bookmark = try url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            config.bookmarkData = bookmark
            config.displayFolderPath = url.path
            pendingProposals = []
            isMetadataCorrupt = false
            bridgeError = nil
            try saveMetadata()
            statusNotice = "已授权同步目录：\(url.lastPathComponent)"
        } catch {
            bridgeError = "无法创建目录持久化授权，请重试选择目录。"
        }
    }

    func configureDirectoryForTesting(_ url: URL) {
        testDirectoryOverrideURL = url
        config.displayFolderPath = url.path
        pendingProposals = []
        isMetadataCorrupt = false
        bridgeError = nil
        try? saveMetadata()
    }

    func setBridgeEnabled(_ enabled: Bool, acknowledgeDisclosure: Bool = false) {
        guard !isMetadataCorrupt else {
            pendingProposals = []
            bridgeError = "桥接配置已损坏，请先重新选择同步目录恢复。"
            return
        }
        if enabled {
            guard hasDirectoryConfigured else {
                bridgeError = "请先选择专属同步目录后再启用桥接。"
                return
            }
            if acknowledgeDisclosure {
                config.privacyDisclosureAcknowledged = true
            }
            guard config.privacyDisclosureAcknowledged else {
                bridgeError = "启用前请确认已知悉云端数据披露边界。"
                return
            }
            config.bridgeEnabled = true
            do {
                try saveMetadata()
                bridgeError = nil
                statusNotice = "Muse 受控目录桥接已启用（所有写入仍需应用内确认）"
                refreshExports(now: Date())
                if bridgeError == nil {
                    scanInbox(now: Date())
                }
            } catch {
                config.bridgeEnabled = false
                pendingProposals = []
                bridgeError = "无法保存桥接配置，启用未生效。"
            }
        } else {
            config.bridgeEnabled = false
            pendingProposals = []
            do {
                try saveMetadata()
                bridgeError = nil
                statusNotice = "已暂停 Muse 桥接发布，本机已有快照保留。"
            } catch {
                bridgeError = "无法保存停用状态。"
                statusNotice = nil
            }
        }
    }

    func setExportRecentSessions(_ enabled: Bool) {
        guard !isMetadataCorrupt else { return }
        config.exportRecentSessions = enabled
        do {
            try saveMetadata()
            if config.bridgeEnabled {
                refreshExports(now: Date())
            }
        } catch {
            bridgeError = "无法保存近期会话导出设置。"
        }
    }

    func setAuthorizedScopes(_ scopes: [String]) {
        guard !isMetadataCorrupt else { return }
        let clean = Array(Set(scopes.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
        config.authorizedScopes = clean.isEmpty ? ["daily_study_plan"] : clean
        pendingProposals = []
        do {
            try saveMetadata()
            if config.bridgeEnabled {
                refreshExports(now: Date())
            }
        } catch {
            bridgeError = "无法保存授权计划范围。"
        }
    }

    func openDirectoryInFinder() {
        do {
            _ = try withAuthorizedDirectory(createSubdirs: false) { dir in
                _ = NSWorkspace.shared.open(dir)
            }
        } catch {
            if let path = config.displayFolderPath {
                _ = NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true))
            }
        }
    }

    // MARK: - Authorized Directory & POSIX Safe File Boundaries (R1)

    private func trimmedPath(_ url: URL) -> String {
        let p = url.path
        return (p.count > 1 && p.hasSuffix("/")) ? String(p.dropLast()) : p
    }

    private func isSafeSingleFileName(_ fileName: String) -> Bool {
        !fileName.isEmpty && !fileName.contains("/") && fileName != "." && fileName != ".."
    }

    private func validatedRoleDirectory(
        _ role: BridgeRoleDirectory,
        in canonicalRoot: URL,
        createIfMissing: Bool
    ) throws -> URL {
        let subURL = canonicalRoot.appendingPathComponent(role.rawValue, isDirectory: true)
        let subPath = trimmedPath(subURL)
        var st = stat()
        if lstat(subPath, &st) == 0 {
            guard (st.st_mode & S_IFMT) == S_IFDIR else {
                throw BridgeFileBoundaryError.unsafeDirectoryBoundary(role.rawValue)
            }
        } else if errno == ENOENT {
            guard createIfMissing else {
                throw BridgeFileBoundaryError.unsafeDirectoryBoundary(role.rawValue)
            }
            try FileManager.default.createDirectory(at: subURL, withIntermediateDirectories: false)
            guard lstat(subPath, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else {
                throw BridgeFileBoundaryError.unsafeDirectoryBoundary(role.rawValue)
            }
        } else {
            throw BridgeFileBoundaryError.unsafeDirectoryBoundary(role.rawValue)
        }

        let resolvedSub = subURL.resolvingSymlinksInPath().standardizedFileURL
        guard trimmedPath(resolvedSub.deletingLastPathComponent()) == trimmedPath(canonicalRoot) else {
            throw BridgeFileBoundaryError.unsafeDirectoryBoundary(role.rawValue)
        }
        return resolvedSub
    }

    private func withAuthorizedDirectory<T>(createSubdirs: Bool = true, _ work: (URL) throws -> T) throws -> T {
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
            if isStale,
               let refreshed = try? resolved.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
                config.bookmarkData = refreshed
                try? saveMetadata()
            }
            rawDirURL = resolved
        }
        defer {
            if needsStop { rawDirURL.stopAccessingSecurityScopedResource() }
        }

        var rootStat = stat()
        let rawPath = trimmedPath(rawDirURL)
        guard lstat(rawPath, &rootStat) == 0, (rootStat.st_mode & S_IFMT) == S_IFDIR else {
            throw BridgeFileBoundaryError.unsafeDirectoryBoundary("(root)")
        }
        let canonicalRoot = rawDirURL.resolvingSymlinksInPath().standardizedFileURL

        if createSubdirs {
            for role in BridgeRoleDirectory.allCases {
                _ = try validatedRoleDirectory(role, in: canonicalRoot, createIfMissing: true)
            }
        }
        return try work(canonicalRoot)
    }

    private func readValidatedIncomingFile(named fileName: String, in inboxDir: URL) throws -> ValidatedIncomingFile {
        guard isSafeSingleFileName(fileName), fileName.hasSuffix(".req.json") else {
            throw BridgeFileBoundaryError.unsafeFileType(fileName)
        }
        let inboxFD = open(trimmedPath(inboxDir), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard inboxFD >= 0 else {
            throw BridgeFileBoundaryError.unsafeDirectoryBoundary("inbox")
        }
        defer { close(inboxFD) }

        let fileFD = openat(inboxFD, fileName, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        if fileFD < 0 {
            var st = stat()
            if errno == ELOOP || errno == EISDIR ||
                (fstatat(inboxFD, fileName, &st, AT_SYMLINK_NOFOLLOW) == 0 && (st.st_mode & S_IFMT) != S_IFREG) {
                throw BridgeFileBoundaryError.unsafeFileType(fileName)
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
        return ValidatedIncomingFile(data: data, rawFileSHA256: rawSHA)
    }

    private func writeDataAtomicSafely(_ data: Data, named fileName: String, in roleDir: URL) throws {
        guard isSafeSingleFileName(fileName) else {
            throw BridgeFileBoundaryError.unsafeFileType(fileName)
        }
        let dirFD = open(trimmedPath(roleDir), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dirFD >= 0 else {
            throw BridgeFileBoundaryError.unsafeDirectoryBoundary(roleDir.lastPathComponent)
        }
        defer { close(dirFD) }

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

    private func writeJSONAtomicSafely<T: Encodable>(_ value: T, named fileName: String, in roleDir: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(value)
        try writeDataAtomicSafely(data, named: fileName, in: roleDir)
    }

    private func removeVerifiedInboxFile(named fileName: String, expectedRawSHA256: String, in canonicalRoot: URL) throws -> Bool {
        let inboxDir = try validatedRoleDirectory(.inbox, in: canonicalRoot, createIfMissing: false)
        let current = try readValidatedIncomingFile(named: fileName, in: inboxDir)
        guard current.rawFileSHA256 == expectedRawSHA256 else {
            return false
        }
        let inboxFD = open(trimmedPath(inboxDir), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard inboxFD >= 0 else {
            throw BridgeFileBoundaryError.unsafeDirectoryBoundary("inbox")
        }
        defer { close(inboxFD) }
        guard unlinkat(inboxFD, fileName, 0) == 0 else {
            throw BridgeFileBoundaryError.deleteFailed(fileName)
        }
        return true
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

    private func writeReceipt(_ receipt: BridgeReceipt, in canonicalRoot: URL) throws {
        let outboxDir = try validatedRoleDirectory(.outbox, in: canonicalRoot, createIfMissing: true)
        let key = receipt.request_idempotency_key.isEmpty ? UUID().uuidString : receipt.request_idempotency_key
        let source = receipt.source.isEmpty ? "unknown" : receipt.source
        let fileName = safeReceiptFilename(for: key, source: source)
        try writeJSONAtomicSafely(receipt, named: fileName, in: outboxDir)
    }

    private func moveVerifiedInboxFileToRejected(
        named fileName: String,
        expectedRawSHA256: String,
        errorCode: BridgeErrorCode? = nil,
        receipt: BridgeReceipt? = nil,
        in canonicalRoot: URL
    ) throws -> Bool {
        let inboxDir = try validatedRoleDirectory(.inbox, in: canonicalRoot, createIfMissing: false)
        let rejectedDir = try validatedRoleDirectory(.rejected, in: canonicalRoot, createIfMissing: true)
        let current = try readValidatedIncomingFile(named: fileName, in: inboxDir)
        guard current.rawFileSHA256 == expectedRawSHA256 else {
            return false
        }

        let inboxFD = open(trimmedPath(inboxDir), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard inboxFD >= 0 else {
            throw BridgeFileBoundaryError.unsafeDirectoryBoundary("inbox")
        }
        defer { close(inboxFD) }

        let rejectedFD = open(trimmedPath(rejectedDir), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard rejectedFD >= 0 else {
            throw BridgeFileBoundaryError.unsafeDirectoryBoundary("rejected")
        }
        defer { close(rejectedFD) }

        var destName = fileName
        var st = stat()
        if fstatat(rejectedFD, destName, &st, AT_SYMLINK_NOFOLLOW) == 0 || errno != ENOENT {
            let baseURL = URL(fileURLWithPath: fileName)
            let stem = baseURL.deletingPathExtension().lastPathComponent
            let ext = baseURL.pathExtension
            repeat {
                destName = "\(stem)-\(UUID().uuidString.prefix(8)).\(ext)"
            } while fstatat(rejectedFD, destName, &st, AT_SYMLINK_NOFOLLOW) == 0
        }

        guard renameat(inboxFD, fileName, rejectedFD, destName) == 0 else {
            throw BridgeFileBoundaryError.moveFailed(fileName)
        }

        if let receipt {
            try writeJSONAtomicSafely(receipt, named: "\(destName).error.json", in: rejectedDir)
        } else if let errorCode {
            let errObj = ["error_code": errorCode.rawValue]
            let data = try JSONSerialization.data(withJSONObject: errObj, options: [.prettyPrinted])
            try writeDataAtomicSafely(data, named: "\(destName).error.json", in: rejectedDir)
        }
        return true
    }

    // MARK: - Inbox Scanning & Preview-Confirm Workflow

    func scanInboxIfEnabled() {
        guard config.bridgeEnabled, !isMetadataCorrupt, timer.storageError == nil else { return }
        scanInbox(now: Date())
    }

    func scanInbox(now: Date = Date()) {
        guard config.bridgeEnabled else { return }
        guard !isMetadataCorrupt else {
            pendingProposals = []
            bridgeError = "桥接配置已损坏，已暂停读取 inbox/。"
            return
        }
        guard timer.storageError == nil else {
            // REQ-A2: pause inbox consumption during storage error / lock without touching files.
            return
        }
        do {
            try withAuthorizedDirectory { canonicalRoot in
                let inboxDir = try validatedRoleDirectory(.inbox, in: canonicalRoot, createIfMissing: true)
                let entryNames = try FileManager.default.contentsOfDirectory(atPath: trimmedPath(inboxDir))
                    .filter { $0.hasSuffix(".req.json") }
                    .sorted()

                let scopes = Set(config.authorizedScopes)
                pendingProposals.removeAll { item in
                    guard item.authorizedDirectoryPath == canonicalRoot.path else { return true }
                    if let scope = item.proposal.scope, !scopes.contains(scope) { return true }
                    guard let validated = try? readValidatedIncomingFile(named: item.fileName, in: inboxDir),
                          validated.rawFileSHA256 == item.sourceFileRawSHA256 else {
                        return true
                    }
                    return false
                }

                var scanErrors: [String] = []
                for fileName in entryNames {
                    let validated: ValidatedIncomingFile
                    do {
                        validated = try readValidatedIncomingFile(named: fileName, in: inboxDir)
                    } catch BridgeFileBoundaryError.unsafeFileType, BridgeFileBoundaryError.fileTooLarge {
                        pendingProposals.removeAll { $0.fileName == fileName }
                        scanErrors.append("跳过不合规或超限文件 \(fileName)（未读取且未移动）")
                        continue
                    } catch {
                        scanErrors.append("读取收件箱文件失败：\(fileName)")
                        continue
                    }

                    pendingProposals.removeAll {
                        $0.fileName == fileName && $0.sourceFileRawSHA256 != validated.rawFileSHA256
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
                                    try writeReceipt(conflictReceipt, in: canonicalRoot)
                                    _ = try moveVerifiedInboxFileToRejected(
                                        named: fileName,
                                        expectedRawSHA256: validated.rawFileSHA256,
                                        errorCode: .IDEMPOTENCY_CONFLICT,
                                        receipt: conflictReceipt,
                                        in: canonicalRoot
                                    )
                                } catch {
                                    scanErrors.append("写入幂等冲突回执或隔离失败（\(fileName) 已保留待重试）")
                                }
                            } else {
                                continue
                            }
                        } else {
                            pendingProposals.append(PendingBridgeItem(
                                proposal: proposal,
                                sourceFileURL: inboxDir.appendingPathComponent(fileName),
                                fileName: fileName,
                                authorizedDirectoryPath: canonicalRoot.path,
                                sourceFileRawSHA256: validated.rawFileSHA256,
                                staleRefreshNotice: nil
                            ))
                        }

                    case let .duplicateIgnored(receipt):
                        do {
                            try writeReceipt(receipt, in: canonicalRoot)
                            _ = try removeVerifiedInboxFile(
                                named: fileName,
                                expectedRawSHA256: validated.rawFileSHA256,
                                in: canonicalRoot
                            )
                            pendingProposals.removeAll { $0.fileName == fileName }
                        } catch {
                            scanErrors.append("写入重复请求回执失败（\(fileName) 已保留待重试）")
                        }

                    case let .previouslyRejected(receipt):
                        do {
                            try writeReceipt(receipt, in: canonicalRoot)
                            _ = try moveVerifiedInboxFileToRejected(
                                named: fileName,
                                expectedRawSHA256: validated.rawFileSHA256,
                                receipt: receipt,
                                in: canonicalRoot
                            )
                            pendingProposals.removeAll { $0.fileName == fileName }
                        } catch {
                            scanErrors.append("写入已拒绝回执或隔离失败（\(fileName) 已保留待重试）")
                        }

                    case .alreadyQueued:
                        continue

                    case let .rejected(code, receipt):
                        do {
                            if !receipt.request_idempotency_key.isEmpty {
                                try writeReceipt(receipt, in: canonicalRoot)
                            }
                            _ = try moveVerifiedInboxFileToRejected(
                                named: fileName,
                                expectedRawSHA256: validated.rawFileSHA256,
                                errorCode: code,
                                receipt: receipt,
                                in: canonicalRoot
                            )
                            pendingProposals.removeAll { $0.fileName == fileName }
                        } catch {
                            scanErrors.append("写入拒绝回执或隔离失败（\(fileName) 已保留待重试）")
                        }
                    }
                }
                config.lastScannedAt = now
                try? saveMetadata()
                bridgeError = scanErrors.isEmpty ? nil : scanErrors.joined(separator: "；")
            }
        } catch {
            bridgeError = "无法安全扫描同步目录 inbox/，请检查目录授权或角色子目录是否被替换为链接。"
        }
    }

    @discardableResult
    func confirmPendingItem(
        id: UUID,
        userChoices: [String: BridgeConflictChoice]? = nil,
        now: Date = Date()
    ) -> BridgeConfirmOutcome {
        guard config.bridgeEnabled, !isMetadataCorrupt else {
            pendingProposals = []
            bridgeError = "桥接未启用或配置已损坏，待确认提案已作废。"
            return .authorizationInvalidated
        }
        guard timer.storageError == nil else {
            return .storageLocked
        }
        guard let index = pendingProposals.firstIndex(where: { $0.id == id }) else {
            return .missingItem
        }
        let item = pendingProposals[index]
        let scopes = Set(config.authorizedScopes)
        if let scope = item.proposal.scope, !scopes.contains(scope) {
            pendingProposals.removeAll { $0.id == id }
            bridgeError = "作用域「\(scope)」已撤销授权，原提案已作废。"
            return .rejected(.UNAUTHORIZED_SCOPE)
        }

        // Pre-verify directory & unchanged regular file before mutating main store.
        enum PrecheckResult { case ok, authorizationInvalidated, fileChanged }
        let precheckState: PrecheckResult
        do {
            precheckState = try withAuthorizedDirectory(createSubdirs: false) { canonicalRoot in
                guard canonicalRoot.path == item.authorizedDirectoryPath else {
                    return .authorizationInvalidated
                }
                let inboxDir = try validatedRoleDirectory(.inbox, in: canonicalRoot, createIfMissing: false)
                let current = try readValidatedIncomingFile(named: item.fileName, in: inboxDir)
                guard current.rawFileSHA256 == item.sourceFileRawSHA256 else {
                    return .fileChanged
                }
                return .ok
            }
        } catch {
            pendingProposals.removeAll { $0.id == id }
            bridgeError = "原提案文件已变更或目录边界不合规，已取消本次确认且未删除磁盘文件，请重新扫描预览。"
            return .fileChanged
        }

        switch precheckState {
        case .ok:
            break
        case .authorizationInvalidated:
            pendingProposals = []
            bridgeError = "同步目录授权已变更，原待确认提案已作废。"
            return .authorizationInvalidated
        case .fileChanged:
            pendingProposals.removeAll { $0.id == id }
            bridgeError = "原提案文件在确认前已发生变更，已取消本次确认且保留磁盘新文件，请重新扫描预览。"
            return .fileChanged
        }

        let outcome = timer.applyConfirmedBridgeProposal(item.proposal, userChoices: userChoices)

        switch outcome {
        case let .success(receipt):
            var receiptFailureMessage: String? = nil
            var fileReplacedNote: String? = nil
            do {
                try withAuthorizedDirectory { canonicalRoot in
                    try writeReceipt(receipt, in: canonicalRoot)
                    let removed = try removeVerifiedInboxFile(
                        named: item.fileName,
                        expectedRawSHA256: item.sourceFileRawSHA256,
                        in: canonicalRoot
                    )
                    if !removed {
                        fileReplacedNote = "（磁盘已有新版文件，未误删）"
                    }
                }
            } catch {
                receiptFailureMessage = "记录已写入主库，但回执写入 outbox/ 或收尾失败；原请求文件已保留在 inbox/，修复权限后重新扫描将按幂等账本自动补写回执。"
            }
            pendingProposals.removeAll { $0.id == id }
            refreshExports(now: now)
            let exportError = bridgeError
            if let receiptFailureMessage {
                bridgeError = exportError.map { "\(receiptFailureMessage)；\($0)" } ?? receiptFailureMessage
                statusNotice = nil
            } else if exportError == nil {
                statusNotice = "已确认并原子写入：\(item.fileName)\(fileReplacedNote ?? "")"
            }
            return .applied(receipt)

        case let .failure(code):
            if code == .STORAGE_LOCKED {
                return .storageLocked
            }
            if code == .PREVIEW_STALE {
                do {
                    let refreshOutcome: BridgeConfirmOutcome = try withAuthorizedDirectory(createSubdirs: false) { canonicalRoot in
                        guard canonicalRoot.path == item.authorizedDirectoryPath else {
                            return .authorizationInvalidated
                        }
                        let inboxDir = try validatedRoleDirectory(.inbox, in: canonicalRoot, createIfMissing: false)
                        let validated = try readValidatedIncomingFile(named: item.fileName, in: inboxDir)
                        guard validated.rawFileSHA256 == item.sourceFileRawSHA256 else {
                            return .fileChanged
                        }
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
                                    sourceFileURL: inboxDir.appendingPathComponent(item.fileName),
                                    fileName: item.fileName,
                                    authorizedDirectoryPath: canonicalRoot.path,
                                    sourceFileRawSHA256: validated.rawFileSHA256,
                                    staleRefreshNotice: "预览期间本地任务或状态发生了变化，已为您刷新最新差异并重置冲突选项，请复核后再确认。"
                                )
                            }
                            return .previewStaleRefreshed
                        } else if case let .rejected(rejCode, rejReceipt) = eval {
                            do {
                                try writeReceipt(rejReceipt, in: canonicalRoot)
                                _ = try moveVerifiedInboxFileToRejected(
                                    named: item.fileName,
                                    expectedRawSHA256: validated.rawFileSHA256,
                                    errorCode: rejCode,
                                    receipt: rejReceipt,
                                    in: canonicalRoot
                                )
                            } catch {
                                bridgeError = "提案已失效，且写入回执或隔离失败（\(item.fileName) 已保留待重试）。"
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
                        bridgeError = "同步目录授权已变更，原待确认提案已作废。"
                    } else if refreshOutcome == .fileChanged {
                        pendingProposals.removeAll { $0.id == id }
                        bridgeError = "原提案文件已变更或不再合规，已取消刷新且保留磁盘新文件，请重新扫描预览。"
                    }
                    return refreshOutcome
                } catch {
                    pendingProposals.removeAll { $0.id == id }
                    bridgeError = "刷新预览失败（文件不合规、超限或目录边界异常），已保留磁盘文件且未读取。"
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
                try withAuthorizedDirectory { canonicalRoot in
                    guard canonicalRoot.path == item.authorizedDirectoryPath else { return }
                    try writeReceipt(receipt, in: canonicalRoot)
                    _ = try moveVerifiedInboxFileToRejected(
                        named: item.fileName,
                        expectedRawSHA256: item.sourceFileRawSHA256,
                        errorCode: code,
                        receipt: receipt,
                        in: canonicalRoot
                    )
                }
            } catch {
                bridgeError = "写入拒绝回执或隔离失败（\(item.fileName) 已保留待重试）。"
            }
            pendingProposals.removeAll { $0.id == id }
            return .rejected(code)
        }
    }

    @discardableResult
    func rejectPendingItem(id: UUID, now: Date = Date()) -> Bool {
        guard config.bridgeEnabled, !isMetadataCorrupt else {
            pendingProposals = []
            bridgeError = "桥接未启用或配置已损坏，待确认提案已作废。"
            return false
        }
        guard timer.storageError == nil else { return false }
        guard let item = pendingProposals.first(where: { $0.id == id }) else { return false }

        // Verify current authorized directory still matches item before mutating ledger.
        let sameDir: Bool
        do {
            sameDir = try withAuthorizedDirectory(createSubdirs: false) { canonicalRoot in
                canonicalRoot.path == item.authorizedDirectoryPath
            }
        } catch {
            sameDir = false
        }
        guard sameDir else {
            pendingProposals = []
            bridgeError = "同步目录授权已变更，原待确认提案已作废。"
            return false
        }

        let res = timer.rejectBridgeProposal(item.proposal)
        guard case let .success(receipt) = res else { return false }

        var preservedNewerFile = false
        do {
            try withAuthorizedDirectory { canonicalRoot in
                try writeReceipt(receipt, in: canonicalRoot)
                let moved = try moveVerifiedInboxFileToRejected(
                    named: item.fileName,
                    expectedRawSHA256: item.sourceFileRawSHA256,
                    receipt: receipt,
                    in: canonicalRoot
                )
                preservedNewerFile = !moved
            }
            bridgeError = nil
            statusNotice = preservedNewerFile
                ? "已拒绝原提案：\(item.fileName)（磁盘已有新版文件，已原样保留）"
                : "已拒绝提案：\(item.fileName)（不会再次自动排队）"
        } catch {
            bridgeError = "已在主库记录拒绝，但回执写入 outbox/ 或隔离失败；原请求文件已保留在 inbox/，修复后重新扫描将自动补写回执。"
            statusNotice = nil
        }
        pendingProposals.removeAll { $0.id == id }
        return true
    }

    // MARK: - Whitelist Exports & Clear/Stop Semantics (B4 & R4)

    func refreshExportsIfEnabled() {
        guard config.bridgeEnabled, !isMetadataCorrupt, timer.storageError == nil else { return }
        refreshExports(now: Date())
    }

    func refreshExports(now: Date = Date()) {
        guard config.bridgeEnabled, !isMetadataCorrupt, timer.storageError == nil else { return }
        do {
            try withAuthorizedDirectory { canonicalRoot in
                let exportsDir = try validatedRoleDirectory(.exports, in: canonicalRoot, createIfMissing: true)
                let scopes = Set(config.authorizedScopes)
                let cal = Calendar.current

                let summary = BridgeContract.buildSummaryExport(
                    state: timer.state,
                    day: now,
                    authorizedScopes: scopes,
                    exportedAt: now,
                    calendar: cal
                )
                try writeJSONAtomicSafely(summary, named: "summary.json", in: exportsDir)

                let tasks = BridgeContract.buildTasksExport(
                    state: timer.state,
                    authorizedScopes: scopes,
                    exportedAt: now,
                    calendar: cal
                )
                try writeJSONAtomicSafely(tasks, named: "tasks.json", in: exportsDir)

                let reflections = BridgeContract.buildSharedReflectionsExport(
                    state: timer.state,
                    authorizedScopes: scopes,
                    exportedAt: now
                )
                try writeJSONAtomicSafely(reflections, named: "reflections_shared.json", in: exportsDir)

                if config.exportRecentSessions {
                    let recent = BridgeContract.buildRecentSessionsExport(
                        state: timer.state,
                        referenceDate: now,
                        authorizedScopes: scopes,
                        exportedAt: now,
                        calendar: cal
                    )
                    try writeJSONAtomicSafely(recent, named: "recent_sessions.json", in: exportsDir)
                } else {
                    let exportsFD = open(trimmedPath(exportsDir), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                    guard exportsFD >= 0 else {
                        throw BridgeFileBoundaryError.unsafeDirectoryBoundary("exports")
                    }
                    defer { close(exportsFD) }
                    var st = stat()
                    if fstatat(exportsFD, "recent_sessions.json", &st, AT_SYMLINK_NOFOLLOW) == 0 {
                        guard (st.st_mode & S_IFMT) == S_IFREG,
                              unlinkat(exportsFD, "recent_sessions.json", 0) == 0 else {
                            throw BridgeFileBoundaryError.deleteFailed("recent_sessions.json")
                        }
                    }
                }

                config.lastExportedAt = now
                try? saveMetadata()
                bridgeError = nil
            }
        } catch BridgeFileBoundaryError.deleteFailed(let file) {
            bridgeError = "撤回并删除 \(file) 失败，请检查 exports/ 目录权限。"
            statusNotice = nil
        } catch {
            bridgeError = "导出本地快照失败，请检查所选目录权限与子目录边界是否仍然有效。"
        }
    }

    /// B4 / R4: Stops in-memory publishing, persists disable, deletes ONLY app-owned export files,
    /// and accurately reports any persistence/directory/deletion failure without false success claims.
    @discardableResult
    func stopAndClearLocalExports() -> BridgeStopAndClearResult {
        config.bridgeEnabled = false
        pendingProposals = []

        var persistedDisabled = true
        var persistError: String? = nil
        do {
            try saveMetadata()
        } catch {
            persistedDisabled = false
            persistError = "无法将停用状态持久化到 bridge-state.json（重启后可能恢复旧配置）"
        }

        var deletedFiles: [String] = []
        var failedFiles: [String] = []
        var directoryError: String? = nil

        do {
            try withAuthorizedDirectory(createSubdirs: false) { canonicalRoot in
                let exportsURL = canonicalRoot.appendingPathComponent(BridgeRoleDirectory.exports.rawValue, isDirectory: true)
                let exportsPath = trimmedPath(exportsURL)
                var dirStat = stat()
                if lstat(exportsPath, &dirStat) != 0 {
                    if errno == ENOENT {
                        return
                    }
                    throw BridgeFileBoundaryError.unsafeDirectoryBoundary("exports")
                }
                guard (dirStat.st_mode & S_IFMT) == S_IFDIR,
                      trimmedPath(exportsURL.resolvingSymlinksInPath().standardizedFileURL.deletingLastPathComponent()) == trimmedPath(canonicalRoot) else {
                    throw BridgeFileBoundaryError.unsafeDirectoryBoundary("exports")
                }
                let exportsFD = open(exportsPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard exportsFD >= 0 else {
                    throw BridgeFileBoundaryError.unsafeDirectoryBoundary("exports")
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
            directoryError = "子目录边界校验失败（\(name)），未删除其中文件"
        } catch {
            directoryError = "无法访问同步目录清理 exports/"
        }

        let result = BridgeStopAndClearResult(
            inMemoryStopped: true,
            persistedDisabled: persistedDisabled,
            deletedFiles: deletedFiles,
            failedFiles: failedFiles,
            directoryError: directoryError
        )

        if result.isFullyClean {
            bridgeError = nil
            statusNotice = "当前进程已停止发布并已持久化停用；已删除 \(deletedFiles.count) 个应用导出文件（其它自建文件保留）。仅停止后续本机披露，无法收回此前已被 Muse 读入 Meta 云端的数据。"
        } else {
            var issues: [String] = ["当前进程已停止发布（注意：本机清理无法收回此前已被 Muse 读入 Meta 云端的数据）"]
            if let persistError { issues.append(persistError) }
            if let directoryError { issues.append(directoryError) }
            if !failedFiles.isEmpty {
                issues.append("以下应用导出文件删除失败：\(failedFiles.joined(separator: ", "))")
            }
            bridgeError = issues.joined(separator: "；")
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
        let exportError = bridgeError
        scanInbox(now: now)
        let scanError = bridgeError

        let errors = [exportError, scanError].compactMap { $0 }
        if errors.isEmpty {
            bridgeError = nil
            statusNotice = "已刷新本机快照并扫描收件箱（不代表远端 Muse 当前在线）。"
        } else {
            bridgeError = Array(Set(errors)).sorted().joined(separator: "；")
            statusNotice = nil
        }
    }

    func localScopeDiagnostics() -> (authorizedScopes: [String], authorizedTaskCount: Int, excludedLocalTaskCount: Int, sharedReflectionsCount: Int) {
        let scopes = Set(config.authorizedScopes)
        let authorizedCount = timer.state.todos.filter {
            BridgeContract.isTodoAuthorizedForExport($0, authorizedScopes: scopes)
        }.count
        let totalCount = timer.state.todos.count
        let sharedRefCount = timer.state.reflections.filter(\.shareWithMuse).count
        return (config.authorizedScopes, authorizedCount, max(0, totalCount - authorizedCount), sharedRefCount)
    }
}
