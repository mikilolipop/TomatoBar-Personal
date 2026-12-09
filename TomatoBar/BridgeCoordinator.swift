import AppKit
import CryptoKit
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
    var staleRefreshNotice: String?
}

enum BridgeConfirmOutcome: Equatable {
    case applied(BridgeReceipt)
    case previewStaleRefreshed
    case rejected(BridgeErrorCode)
    case storageLocked
    case missingItem
}

final class BridgeCoordinator: ObservableObject {
    @Published private(set) var config = BridgeTransportConfig()
    @Published private(set) var pendingProposals: [PendingBridgeItem] = []
    @Published private(set) var isMetadataCorrupt = false
    @Published private(set) var bridgeError: String?
    @Published var statusNotice: String?

    let timer: TBTimer
    let metadataURL: URL
    private let testDirectoryOverrideURL: URL?

    static let maxIncomingRequestBytes = 1_048_576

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
            isMetadataCorrupt = false
            bridgeError = nil
            try saveMetadata()
            statusNotice = "已授权同步目录：\(url.lastPathComponent)"
        } catch {
            bridgeError = "无法创建目录持久化授权，请重试选择目录。"
        }
    }

    func configureDirectoryForTesting(_ url: URL) {
        config.displayFolderPath = url.path
        isMetadataCorrupt = false
        bridgeError = nil
        try? saveMetadata()
    }

    func setBridgeEnabled(_ enabled: Bool, acknowledgeDisclosure: Bool = false) {
        guard !isMetadataCorrupt else {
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
                scanInbox(now: Date())
            } catch {
                config.bridgeEnabled = false
                bridgeError = "无法保存桥接配置，启用未生效。"
            }
        } else {
            config.bridgeEnabled = false
            do {
                try saveMetadata()
                bridgeError = nil
                statusNotice = "已暂停 Muse 桥接发布，本机已有快照保留。"
            } catch {
                bridgeError = "无法保存停用状态。"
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

    // MARK: - Authorized Directory & Safe File Helpers

    private func withAuthorizedDirectory<T>(createSubdirs: Bool = true, _ work: (URL) throws -> T) throws -> T {
        let dirURL: URL
        var needsStop = false
        if let override = testDirectoryOverrideURL {
            dirURL = override
        } else {
            guard let bookmark = config.bookmarkData else {
                throw NSError(domain: "BridgeCoordinator", code: 1, userInfo: [NSLocalizedDescriptionKey: "未授权同步目录"])
            }
            var isStale = false
            let resolved = try URL(
                resolvingBookmarkData: bookmark,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            guard resolved.startAccessingSecurityScopedResource() else {
                throw NSError(domain: "BridgeCoordinator", code: 2, userInfo: [NSLocalizedDescriptionKey: "无法访问授权目录"])
            }
            needsStop = true
            if isStale,
               let refreshed = try? resolved.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
                config.bookmarkData = refreshed
                try? saveMetadata()
            }
            dirURL = resolved
        }
        defer {
            if needsStop { dirURL.stopAccessingSecurityScopedResource() }
        }
        if createSubdirs {
            for sub in ["exports", "inbox", "outbox", "rejected"] {
                try FileManager.default.createDirectory(
                    at: dirURL.appendingPathComponent(sub, isDirectory: true),
                    withIntermediateDirectories: true
                )
            }
        }
        return try work(dirURL)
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

    private func writeJSON<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(value)
        try data.write(to: url, options: .atomic)
    }

    private func writeReceipt(_ receipt: BridgeReceipt, in rootDir: URL) throws {
        let outbox = rootDir.appendingPathComponent("outbox", isDirectory: true)
        let key = receipt.request_idempotency_key.isEmpty ? UUID().uuidString : receipt.request_idempotency_key
        let source = receipt.source.isEmpty ? "unknown" : receipt.source
        let fileName = safeReceiptFilename(for: key, source: source)
        let target = outbox.appendingPathComponent(fileName)
        guard target.deletingLastPathComponent().standardizedFileURL == outbox.standardizedFileURL else {
            return
        }
        try writeJSON(receipt, to: target)
    }

    private func moveToRejected(_ reqURL: URL, errorCode: BridgeErrorCode? = nil, receipt: BridgeReceipt? = nil, in rootDir: URL) {
        let rejectedDir = rootDir.appendingPathComponent("rejected", isDirectory: true)
        var dest = rejectedDir.appendingPathComponent(reqURL.lastPathComponent)
        if FileManager.default.fileExists(atPath: dest.path) {
            let stem = reqURL.deletingPathExtension().lastPathComponent
            let ext = reqURL.pathExtension
            dest = rejectedDir.appendingPathComponent("\(stem)-\(UUID().uuidString.prefix(8)).\(ext)")
        }
        try? FileManager.default.moveItem(at: reqURL, to: dest)
        if let receipt {
            let errURL = rejectedDir.appendingPathComponent("\(dest.lastPathComponent).error.json")
            try? writeJSON(receipt, to: errURL)
        } else if let errorCode {
            let errObj = ["error_code": errorCode.rawValue]
            if let data = try? JSONSerialization.data(withJSONObject: errObj, options: [.prettyPrinted]) {
                try? data.write(to: rejectedDir.appendingPathComponent("\(dest.lastPathComponent).error.json"), options: .atomic)
            }
        }
    }

    // MARK: - Inbox Scanning & Preview-Confirm Workflow

    func scanInboxIfEnabled() {
        guard config.bridgeEnabled, !isMetadataCorrupt, timer.storageError == nil else { return }
        scanInbox(now: Date())
    }

    func scanInbox(now: Date = Date()) {
        guard config.bridgeEnabled else { return }
        guard !isMetadataCorrupt else {
            bridgeError = "桥接配置已损坏，已暂停读取 inbox/。"
            return
        }
        guard timer.storageError == nil else {
            // REQ-A2: pause inbox consumption during storage error / lock without touching files.
            return
        }
        do {
            try withAuthorizedDirectory { rootDir in
                let inboxDir = rootDir.appendingPathComponent("inbox", isDirectory: true)
                let files = try FileManager.default.contentsOfDirectory(
                    at: inboxDir,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                )
                .filter { $0.lastPathComponent.hasSuffix(".req.json") }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }

                pendingProposals.removeAll { !FileManager.default.fileExists(atPath: $0.sourceFileURL.path) }

                let scopes = Set(config.authorizedScopes)
                for reqURL in files {
                    let attrs = try? FileManager.default.attributesOfItem(atPath: reqURL.path)
                    let fileType = attrs?[.type] as? FileAttributeType
                    let fileSize = (attrs?[.size] as? NSNumber)?.intValue ?? 0
                    let resourceVals = try? reqURL.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey])
                    if resourceVals?.isSymbolicLink == true ||
                        fileType != .typeRegular ||
                        resourceVals?.isRegularFile != true ||
                        fileSize > Self.maxIncomingRequestBytes ||
                        (resourceVals?.fileSize ?? 0) > Self.maxIncomingRequestBytes {
                        moveToRejected(reqURL, errorCode: .INVALID_SCHEMA, in: rootDir)
                        pendingProposals.removeAll { $0.sourceFileURL == reqURL }
                        continue
                    }
                    guard let rawData = try? Data(contentsOf: reqURL) else { continue }
                    let eval = BridgeContract.evaluateIncomingRequest(
                        rawJSONData: rawData,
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
                                try? writeReceipt(conflictReceipt, in: rootDir)
                                moveToRejected(reqURL, errorCode: .IDEMPOTENCY_CONFLICT, receipt: conflictReceipt, in: rootDir)
                            } else {
                                // Already queued with identical payload.
                                continue
                            }
                        } else {
                            pendingProposals.append(PendingBridgeItem(
                                proposal: proposal,
                                sourceFileURL: reqURL,
                                fileName: reqURL.lastPathComponent,
                                staleRefreshNotice: nil
                            ))
                        }

                    case let .duplicateIgnored(receipt):
                        try? writeReceipt(receipt, in: rootDir)
                        try? FileManager.default.removeItem(at: reqURL)
                        pendingProposals.removeAll { $0.sourceFileURL == reqURL }

                    case let .previouslyRejected(receipt):
                        try? writeReceipt(receipt, in: rootDir)
                        moveToRejected(reqURL, receipt: receipt, in: rootDir)
                        pendingProposals.removeAll { $0.sourceFileURL == reqURL }

                    case .alreadyQueued:
                        continue

                    case let .rejected(code, receipt):
                        if !receipt.request_idempotency_key.isEmpty {
                            try? writeReceipt(receipt, in: rootDir)
                        }
                        moveToRejected(reqURL, errorCode: code, receipt: receipt, in: rootDir)
                        pendingProposals.removeAll { $0.sourceFileURL == reqURL }
                    }
                }
                config.lastScannedAt = now
                try? saveMetadata()
                bridgeError = nil
            }
        } catch {
            bridgeError = "无法扫描同步目录 inbox/，请检查目录授权是否存在或已移动。"
        }
    }

    @discardableResult
    func confirmPendingItem(
        id: UUID,
        userChoices: [String: BridgeConflictChoice]? = nil,
        now: Date = Date()
    ) -> BridgeConfirmOutcome {
        guard let index = pendingProposals.firstIndex(where: { $0.id == id }) else {
            return .missingItem
        }
        let item = pendingProposals[index]
        let outcome = timer.applyConfirmedBridgeProposal(item.proposal, userChoices: userChoices)

        switch outcome {
        case let .success(receipt):
            do {
                try withAuthorizedDirectory { rootDir in
                    try writeReceipt(receipt, in: rootDir)
                    try? FileManager.default.removeItem(at: item.sourceFileURL)
                }
            } catch {
                bridgeError = "记录已写入主库，但无法写入回执文件（下次扫描会按幂等账本自动补写）。"
            }
            pendingProposals.removeAll { $0.id == id }
            refreshExports(now: now)
            statusNotice = "已确认并原子写入：\(item.fileName)"
            return .applied(receipt)

        case let .failure(code):
            if code == .STORAGE_LOCKED {
                return .storageLocked
            }
            if code == .PREVIEW_STALE {
                // Re-read and refresh preview cleanly without silent overwrite (B2 #4).
                if let rawData = try? Data(contentsOf: item.sourceFileURL),
                   case let .pendingConfirmation(refreshed) = BridgeContract.evaluateIncomingRequest(
                       rawJSONData: rawData,
                       against: timer.state,
                       authorizedScopes: Set(config.authorizedScopes),
                       at: now,
                       proposalID: item.id
                   ) {
                    pendingProposals[index] = PendingBridgeItem(
                        proposal: refreshed,
                        sourceFileURL: item.sourceFileURL,
                        fileName: item.fileName,
                        staleRefreshNotice: "预览期间本地任务或状态发生了变化，已为您刷新最新差异，请复核后再确认。"
                    )
                    return .previewStaleRefreshed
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
            try? withAuthorizedDirectory { rootDir in
                try? writeReceipt(receipt, in: rootDir)
                moveToRejected(item.sourceFileURL, errorCode: code, receipt: receipt, in: rootDir)
            }
            pendingProposals.removeAll { $0.id == id }
            return .rejected(code)
        }
    }

    @discardableResult
    func rejectPendingItem(id: UUID, now: Date = Date()) -> Bool {
        guard let item = pendingProposals.first(where: { $0.id == id }) else { return false }
        let res = timer.rejectBridgeProposal(item.proposal)
        guard case let .success(receipt) = res else { return false }
        try? withAuthorizedDirectory { rootDir in
            try? writeReceipt(receipt, in: rootDir)
            moveToRejected(item.sourceFileURL, receipt: receipt, in: rootDir)
        }
        pendingProposals.removeAll { $0.id == id }
        statusNotice = "已拒绝提案：\(item.fileName)（不会再次自动排队）"
        return true
    }

    // MARK: - Whitelist Exports & Clear/Stop Semantics (B4)

    func refreshExportsIfEnabled() {
        guard config.bridgeEnabled, !isMetadataCorrupt, timer.storageError == nil else { return }
        refreshExports(now: Date())
    }

    func refreshExports(now: Date = Date()) {
        guard config.bridgeEnabled, !isMetadataCorrupt, timer.storageError == nil else { return }
        do {
            try withAuthorizedDirectory { rootDir in
                let exportsDir = rootDir.appendingPathComponent("exports", isDirectory: true)
                let scopes = Set(config.authorizedScopes)
                let cal = Calendar.current

                let summary = BridgeContract.buildSummaryExport(
                    state: timer.state,
                    day: now,
                    authorizedScopes: scopes,
                    exportedAt: now,
                    calendar: cal
                )
                try writeJSON(summary, to: exportsDir.appendingPathComponent("summary.json"))

                let tasks = BridgeContract.buildTasksExport(
                    state: timer.state,
                    authorizedScopes: scopes,
                    exportedAt: now,
                    calendar: cal
                )
                try writeJSON(tasks, to: exportsDir.appendingPathComponent("tasks.json"))

                let reflections = BridgeContract.buildSharedReflectionsExport(
                    state: timer.state,
                    authorizedScopes: scopes,
                    exportedAt: now
                )
                try writeJSON(reflections, to: exportsDir.appendingPathComponent("reflections_shared.json"))

                let recentURL = exportsDir.appendingPathComponent("recent_sessions.json")
                if config.exportRecentSessions {
                    let recent = BridgeContract.buildRecentSessionsExport(
                        state: timer.state,
                        referenceDate: now,
                        authorizedScopes: scopes,
                        exportedAt: now,
                        calendar: cal
                    )
                    try writeJSON(recent, to: recentURL)
                } else if FileManager.default.fileExists(atPath: recentURL.path) {
                    try? FileManager.default.removeItem(at: recentURL)
                }

                config.lastExportedAt = now
                try? saveMetadata()
                bridgeError = nil
            }
        } catch {
            bridgeError = "导出本地快照失败，请检查所选目录权限是否仍然有效。"
        }
    }

    /// B4: Stopping & clearing exports MUST disable bridgeEnabled first so later refreshes cannot recreate exports.
    func stopAndClearLocalExports() {
        config.bridgeEnabled = false
        pendingProposals = []
        do {
            try saveMetadata()
        } catch {
            bridgeError = "无法写入停用状态。"
        }
        try? withAuthorizedDirectory(createSubdirs: false) { rootDir in
            let exportsDir = rootDir.appendingPathComponent("exports", isDirectory: true)
            if FileManager.default.fileExists(atPath: exportsDir.path),
               let items = try? FileManager.default.contentsOfDirectory(at: exportsDir, includingPropertiesForKeys: nil) {
                for url in items where url.pathExtension.lowercased() == "json" {
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }
        statusNotice = "已停止发布并清空本机 exports/。仅停止后续披露，无法收回此前已被 Muse 读入 Meta 云端的数据。"
    }

    func manualRefreshSnapshotAndScan(now: Date = Date()) {
        guard config.bridgeEnabled else {
            statusNotice = "桥接当前未启用，仅保留本机数据（不刷新 exports/）。"
            return
        }
        refreshExports(now: now)
        scanInbox(now: now)
        statusNotice = "已刷新本机快照并扫描收件箱（不代表远端 Muse 当前在线）。"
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
