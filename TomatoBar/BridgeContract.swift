import CryptoKit
import Foundation

enum BridgeErrorCode: String, Codable, Equatable, Error {
    case FORBIDDEN_OPERATION
    case UNSUPPORTED_SCHEMA_VERSION
    case INVALID_SCHEMA
    case SOURCE_MISMATCH
    case EXPIRED_REQUEST
    case IDEMPOTENCY_CONFLICT
    case UNAUTHORIZED_SCOPE
    case STALE_SNAPSHOT_VERSION
    case INCOMPLETE_SNAPSHOT
    case PREVIEW_STALE
    case STORAGE_LOCKED
    case BRIDGE_METADATA_CORRUPT
}

enum BridgeOperation: String, Codable, Equatable {
    case syncTasks = "sync_tasks"
    case upsertTask = "upsert_task"
    case archiveTask = "archive_task"
    case proposeManualSession = "propose_manual_session"
    case proposeReflection = "propose_reflection"
}

enum BridgeConflictChoice: String, Codable, Equatable {
    case applyIncoming
    case keepLocal
}

struct BridgeSyncTaskItem: Codable, Equatable {
    let externalID: String
    let title: String
    let tags: [String]
}

struct BridgeTaskUpdateDiff: Equatable {
    let todoID: UUID
    let oldTitle: String
    let oldTags: [String]
    let wasArchivedBySync: Bool
    let newItem: BridgeSyncTaskItem
}

struct BridgeTaskArchiveDiff: Equatable {
    let todoID: UUID
    let externalID: String
    let title: String
}

struct BridgeSyncDiff: Equatable {
    let added: [BridgeSyncTaskItem]
    let updated: [BridgeTaskUpdateDiff]
    let archived: [BridgeTaskArchiveDiff]
    let localUntouchedCount: Int
}

struct AffectedTaskFieldSnapshot: Codable, Equatable {
    let todoID: UUID
    let source: FocusTaskSource
    let externalScope: String?
    let externalID: String?
    let title: String
    let tags: [String]
    let isCompleted: Bool
    let isArchivedBySync: Bool
}

enum BridgeRequestPayload: Equatable {
    case syncTasks(scope: String, snapshotVersion: Int, isCompleteSnapshot: Bool, tasks: [BridgeSyncTaskItem])
    case upsertTask(scope: String, item: BridgeSyncTaskItem)
    case archiveTask(scope: String, externalID: String)
    case proposeManualSession(
        title: String,
        occurredDayKey: String,
        timeZoneIdentifier: String,
        recordedMinutes: Int,
        isEstimated: Bool,
        tags: [String],
        scope: String?,
        todoExternalID: String?
    )
    case proposeReflection(
        dayKey: String,
        takeaway: String,
        blocker: String?,
        moodTag: String?,
        scope: String?,
        todoExternalID: String?
    )
}

struct BridgeEnvelope: Equatable {
    let schemaVersion: Int
    let source: String
    let taskSource: FocusTaskSource
    let op: BridgeOperation
    let createdAt: Date
    let idempotencyKey: String
    let payload: BridgeRequestPayload
}

/// Complete 6-tuple preview binding (§5.2 Step 3 & §6.1).
struct BridgePendingProposal: Identifiable, Equatable {
    let id: UUID
    let envelope: BridgeEnvelope
    let scope: String?
    let expectedExternalVersion: Int
    let expectedLocalRevision: Int
    let affectedFieldSnapshots: [AffectedTaskFieldSnapshot]
    let localComputedContentHash: String
    var userConflictChoices: [String: BridgeConflictChoice]
    let syncDiff: BridgeSyncDiff?
}

struct BridgeReceipt: Codable, Equatable {
    let schema_version: Int
    let request_idempotency_key: String
    let source: String
    let op: String
    let status: String
    let error_code: String?
    let processed_at: String
    let target_id: String?
    let local_payload_sha256: String?
}

enum BridgeEvaluationResult: Equatable {
    case pendingConfirmation(BridgePendingProposal)
    case duplicateIgnored(BridgeReceipt)
    case previouslyRejected(BridgeReceipt)
    case alreadyQueued(idempotencyKey: String)
    case rejected(BridgeErrorCode, BridgeReceipt)
}

/// User-selected attribution for a manually pasted proposal. This is not a
/// cryptographic assertion that the provider authored those bytes.
enum ManualBridgeProvider: String, CaseIterable, Identifiable {
    case chatgpt, gemini

    var id: Self { self }
    var title: String { self == .chatgpt ? "ChatGPT" : "Gemini" }

    var taskSource: FocusTaskSource { self == .chatgpt ? .chatgpt : .gemini }

    /// The selected channel fixes the attribution; JSON text alone never selects one.
    static let supportedScopes: Set<String> = ["daily_study_plan"]
}

enum BridgeInputChannel {
    case museInbox
    case manual(ManualBridgeProvider)

    var taskSource: FocusTaskSource {
        switch self {
        case .museInbox: return .muse
        case let .manual(provider): return provider.taskSource
        }
    }
}

struct ManualBridgeTasksExport: Codable, Equatable {
    let schema_version: Int
    let source: String
    let scope: String
    let tasks: [Task]

    struct Task: Codable, Equatable {
        let external_id: String
        let title: String
        let is_completed: Bool
        let is_archived: Bool
    }
}

struct ManualBridgeReceipt: Codable, Equatable {
    let schema_version: Int
    let source: String
    let request_idempotency_key: String
    let op: String
    let status: String
    let error_code: String?

    init(_ receipt: BridgeReceipt) {
        schema_version = receipt.schema_version
        source = receipt.source
        request_idempotency_key = receipt.request_idempotency_key
        op = receipt.op
        status = receipt.status
        error_code = receipt.error_code
    }
}

// MARK: - Strict Field-Allowlist Export DTOs (§5.4 & B4)

struct BridgeSummaryExport: Codable, Equatable {
    let schema_version: Int
    let exported_at: String
    let freshness_hint: String
    let day_key: String
    let live_seconds: Int
    let confirmed_backfill_seconds: Int
    let has_estimated_entries: Bool
    let by_category_seconds: [String: Int]
    let completed_tasks_count: Int
    let authorized_scope_tasks_count: Int
    let shared_reflections_count: Int
}

struct BridgeTaskExportItem: Codable, Equatable {
    let id: String
    let external_id: String?
    let scope: String?
    let title: String
    let tags: [String]
    let isCompleted: Bool
    let completedDayKey: String?
    let isArchivedBySync: Bool

    private enum CodingKeys: String, CodingKey {
        case id, external_id, scope, title, tags, isCompleted, completedDayKey, isArchivedBySync
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(external_id, forKey: .external_id)
        try c.encode(scope, forKey: .scope)
        try c.encode(title, forKey: .title)
        try c.encode(tags, forKey: .tags)
        try c.encode(isCompleted, forKey: .isCompleted)
        try c.encode(completedDayKey, forKey: .completedDayKey)
        try c.encode(isArchivedBySync, forKey: .isArchivedBySync)
    }
}

struct BridgeTasksExport: Codable, Equatable {
    let schema_version: Int
    let exported_at: String
    let tasks: [BridgeTaskExportItem]
}

struct BridgeRecentSessionExportItem: Codable, Equatable {
    let id: String
    let occurred_day_key: String
    let primary_category: String
    let actual_seconds: Int
    let source: String
    let precision: String
    let is_estimated: Bool
    let todo_external_id: String?

    private enum CodingKeys: String, CodingKey {
        case id, occurred_day_key, primary_category, actual_seconds, source, precision, is_estimated, todo_external_id
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(occurred_day_key, forKey: .occurred_day_key)
        try c.encode(primary_category, forKey: .primary_category)
        try c.encode(actual_seconds, forKey: .actual_seconds)
        try c.encode(source, forKey: .source)
        try c.encode(precision, forKey: .precision)
        try c.encode(is_estimated, forKey: .is_estimated)
        try c.encode(todo_external_id, forKey: .todo_external_id)
    }
}

struct BridgeRecentSessionsExport: Codable, Equatable {
    let schema_version: Int
    let exported_at: String
    let sessions: [BridgeRecentSessionExportItem]
}

struct BridgeSharedReflectionExportItem: Codable, Equatable {
    let id: String
    let day_key: String
    let todo_external_id: String?
    let takeaway: String
    let blocker: String?
    let mood_tag: String?

    private enum CodingKeys: String, CodingKey {
        case id, day_key, todo_external_id, takeaway, blocker, mood_tag
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(day_key, forKey: .day_key)
        try c.encode(todo_external_id, forKey: .todo_external_id)
        try c.encode(takeaway, forKey: .takeaway)
        try c.encode(blocker, forKey: .blocker)
        try c.encode(mood_tag, forKey: .mood_tag)
    }
}

struct BridgeSharedReflectionsExport: Codable, Equatable {
    let schema_version: Int
    let exported_at: String
    let reflections: [BridgeSharedReflectionExportItem]
}

// MARK: - Pure Controlled Bridge Evaluator & Exporters

enum BridgeContract {
    static let supportedSchemaVersion = 1
    static let acceptanceWindowSeconds: TimeInterval = 30 * 24 * 3600
    static let futureSkewToleranceSeconds: TimeInterval = 5 * 60

    static func isWithinAcceptanceWindow(createdAt: Date, at now: Date) -> Bool {
        now.timeIntervalSince(createdAt) <= acceptanceWindowSeconds &&
            createdAt.timeIntervalSince(now) <= futureSkewToleranceSeconds
    }
    static let ledgerRetentionSeconds: TimeInterval = 45 * 24 * 3600
    static let maxRequestBytes = 1_048_576

    static let forbiddenOperations: Set<String> = [
        "start_timer",
        "pause_timer",
        "resume_timer",
        "stop_timer",
        "cancel_timer",
        "skip_rest",
        "switch_timing_mode",
        "mark_task_completed",
        "edit_history_duration",
        "delete_sessions",
        "export_raw_database"
    ]

    static func parseISO8601UTC(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.contains("T") else { return nil }
        // Require explicit timezone offset ('Z' or ±HH:MM after 'T') so local wall times do not sneak in.
        let timePart = trimmed.split(separator: "T", maxSplits: 1).last.map(String.init) ?? ""
        guard timePart.hasSuffix("Z") || timePart.hasSuffix("z") ||
                timePart.contains("+") || timePart.contains("-") else {
            return nil
        }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: trimmed) { return date }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: trimmed)
    }

    static func formatISO8601UTC(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }

    static func canonicalPayloadSHA256(for rawJSONData: Data) throws -> String {
        let object = try JSONSerialization.jsonObject(with: rawJSONData, options: [])
        guard var dict = object as? [String: Any] else {
            throw NSError(domain: "BridgeContract", code: 1)
        }
        if let src = dict["source"] as? String {
            dict["source"] = src.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        let canonical = try JSONSerialization.data(
            withJSONObject: dict,
            options: [.sortedKeys, .withoutEscapingSlashes]
        )
        let digest = SHA256.hash(data: canonical)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func makeReceipt(
        idempotencyKey: String,
        source: String,
        op: String,
        status: String,
        errorCode: BridgeErrorCode? = nil,
        at now: Date,
        targetID: UUID? = nil,
        localPayloadSHA256: String? = nil
    ) -> BridgeReceipt {
        BridgeReceipt(
            schema_version: supportedSchemaVersion,
            request_idempotency_key: idempotencyKey,
            source: source,
            op: op,
            status: status,
            error_code: errorCode?.rawValue,
            processed_at: formatISO8601UTC(now),
            target_id: targetID?.uuidString,
            local_payload_sha256: localPayloadSHA256
        )
    }

    private static func nonEmptyString(_ value: Any?) -> String? {
        guard let str = value as? String else { return nil }
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func intValueNonBool(_ value: Any?) -> Int? {
        guard let num = value as? NSNumber, CFGetTypeID(num) != CFBooleanGetTypeID() else { return nil }
        if CFNumberIsFloatType(num) {
            let dbl = num.doubleValue
            // Any float outside IEEE-754 exact integer precision (2^53 - 1) cannot safely preserve exact integers.
            guard dbl.isFinite, abs(dbl) <= 9_007_199_254_740_991.0 else { return nil }
            return Int(exactly: dbl)
        }
        let minNS = NSNumber(value: Int.min)
        let maxNS = NSNumber(value: Int.max)
        guard num.compare(minNS) != .orderedAscending,
              num.compare(maxNS) != .orderedDescending else {
            return nil
        }
        return num.intValue
    }

    private static func boolValueStrict(_ value: Any?) -> Bool? {
        guard let num = value as? NSNumber, CFGetTypeID(num) == CFBooleanGetTypeID() else { return nil }
        return num.boolValue
    }

    private static func findTask(
        in state: FocusState,
        taskSource: FocusTaskSource,
        scope: String,
        externalID: String
    ) -> FocusTodo? {
        state.todos.first {
            $0.source == taskSource && $0.externalScope == scope && $0.externalID == externalID
        }
    }

    private static func findUniqueTask(
        in state: FocusState,
        taskSource: FocusTaskSource,
        scope: String,
        externalID: String
    ) -> FocusTodo? {
        let matches = state.todos.filter {
            $0.source == taskSource && $0.externalScope == scope && $0.externalID == externalID
        }
        return matches.count == 1 ? matches[0] : nil
    }

    private static func collectAffectedSnapshots(
        for payload: BridgeRequestPayload,
        taskSource: FocusTaskSource,
        in state: FocusState
    ) -> [AffectedTaskFieldSnapshot] {
        var ids = Set<UUID>()
        var snapshots: [AffectedTaskFieldSnapshot] = []

        func appendSnapshot(_ todo: FocusTodo) {
            guard ids.insert(todo.id).inserted else { return }
            snapshots.append(AffectedTaskFieldSnapshot(
                todoID: todo.id,
                source: todo.source,
                externalScope: todo.externalScope,
                externalID: todo.externalID,
                title: todo.title,
                tags: todo.tags,
                isCompleted: todo.isCompleted,
                isArchivedBySync: todo.isArchivedBySync
            ))
        }

        switch payload {
        case let .syncTasks(scope, _, _, _):
            for todo in state.todos where todo.source == taskSource && todo.externalScope == scope {
                appendSnapshot(todo)
            }
        case let .upsertTask(scope, item):
            if let existing = findTask(in: state, taskSource: taskSource, scope: scope, externalID: item.externalID) {
                appendSnapshot(existing)
            }
        case let .archiveTask(scope, externalID):
            if let existing = findTask(in: state, taskSource: taskSource, scope: scope, externalID: externalID) {
                appendSnapshot(existing)
            }
        case let .proposeManualSession(_, _, _, _, _, _, scope, todoExternalID):
            if let scope, let todoExternalID,
               let todo = findUniqueTask(in: state, taskSource: taskSource, scope: scope, externalID: todoExternalID) {
                appendSnapshot(todo)
            }
        case let .proposeReflection(_, _, _, _, scope, todoExternalID):
            if let scope, let todoExternalID,
               let todo = findUniqueTask(in: state, taskSource: taskSource, scope: scope, externalID: todoExternalID) {
                appendSnapshot(todo)
            }
        }
        return snapshots
    }

    static func evaluateIncomingRequest(
        rawJSONData: Data,
        against state: FocusState,
        authorizedScopes: Set<String>,
        at now: Date,
        proposalID: UUID = UUID(),
        channel: BridgeInputChannel = .museInbox
    ) -> BridgeEvaluationResult {
        guard rawJSONData.count <= maxRequestBytes,
              let rawObj = (try? JSONSerialization.jsonObject(with: rawJSONData, options: [])) as? [String: Any] else {
            return .rejected(.INVALID_SCHEMA, makeReceipt(
                idempotencyKey: "", source: "", op: "", status: "rejected",
                errorCode: .INVALID_SCHEMA, at: now
            ))
        }

        let rawSource = nonEmptyString(rawObj["source"])?.lowercased() ?? ""
        guard rawSource == channel.taskSource.rawValue else {
            // Foreign payload metadata must never appear in the Muse folder.
            let wrongLane = ManualBridgeProvider(rawValue: rawSource) != nil || channel.taskSource.isManualAssistantOnly
            let code: BridgeErrorCode = wrongLane ? .SOURCE_MISMATCH : .INVALID_SCHEMA
            return .rejected(code, makeReceipt(
                idempotencyKey: "", source: "", op: "", status: "rejected", errorCode: code, at: now
            ))
        }
        let rawKey = nonEmptyString(rawObj["idempotency_key"]) ?? ""
        let rawOp = nonEmptyString(rawObj["op"]) ?? ""
        let computedSHA = try? canonicalPayloadSHA256(for: rawJSONData)

        func reject(_ code: BridgeErrorCode) -> BridgeEvaluationResult {
            .rejected(code, makeReceipt(
                idempotencyKey: rawKey,
                source: rawSource,
                op: rawOp,
                status: "rejected",
                errorCode: code,
                at: now,
                localPayloadSHA256: computedSHA
            ))
        }

        if forbiddenOperations.contains(rawOp) {
            return reject(.FORBIDDEN_OPERATION)
        }

        guard let schemaVersion = intValueNonBool(rawObj["schema_version"]), schemaVersion > 0 else {
            return reject(.INVALID_SCHEMA)
        }
        guard schemaVersion == supportedSchemaVersion else {
            return reject(.UNSUPPORTED_SCHEMA_VERSION)
        }
        guard !rawKey.isEmpty, let op = BridgeOperation(rawValue: rawOp) else {
            return reject(.INVALID_SCHEMA)
        }
        guard let createdAtRaw = nonEmptyString(rawObj["created_at"]),
              let createdAt = parseISO8601UTC(createdAtRaw) else {
            return reject(.INVALID_SCHEMA)
        }

        // Acceptance window check (§5.1 / §5.2 Step 1): strictly enforce 30d window and 5m clock skew tolerance.
        if !isWithinAcceptanceWindow(createdAt: createdAt, at: now) {
            return reject(.EXPIRED_REQUEST)
        }

        guard let localSHA256 = computedSHA else {
            return reject(.INVALID_SCHEMA)
        }

        // Step 1: Ledger idempotency check MUST run BEFORE snapshot version checks (§5.2 Step 1).
        let ledgerKey = "\(rawSource)|\(rawKey)"
        if let existing = state.appliedRequestLedger[ledgerKey] {
            if existing.localPayloadSHA256 == localSHA256 {
                switch existing.status {
                case .applied:
                    return .duplicateIgnored(makeReceipt(
                        idempotencyKey: rawKey,
                        source: rawSource,
                        op: op.rawValue,
                        status: "duplicate_ignored",
                        at: now,
                        targetID: existing.targetID,
                        localPayloadSHA256: localSHA256
                    ))
                case .rejectedByUser:
                    return .previouslyRejected(makeReceipt(
                        idempotencyKey: rawKey,
                        source: rawSource,
                        op: op.rawValue,
                        status: "previously_rejected",
                        at: now,
                        targetID: existing.targetID,
                        localPayloadSHA256: localSHA256
                    ))
                case .queued:
                    return .alreadyQueued(idempotencyKey: rawKey)
                }
            } else {
                return reject(.IDEMPOTENCY_CONFLICT)
            }
        }

        // Step 2: Operation-specific validation, scope check & snapshot version monotonicity.
        let effectiveScopes: Set<String>
        switch channel {
        case .museInbox: effectiveScopes = authorizedScopes
        case .manual: effectiveScopes = authorizedScopes.intersection(ManualBridgeProvider.supportedScopes)
        }
        let resolvedTaskSource = channel.taskSource
        let payload: BridgeRequestPayload
        let proposalScope: String?
        var expectedExternalVersion = 0
        var syncDiff: BridgeSyncDiff? = nil

        switch op {
        case .syncTasks:
            guard let scope = nonEmptyString(rawObj["scope"]),
                  let snapshotVersion = intValueNonBool(rawObj["snapshot_version"]),
                  snapshotVersion > 0 else {
                return reject(.INVALID_SCHEMA)
            }
            guard effectiveScopes.contains(scope) else {
                return reject(.UNAUTHORIZED_SCOPE)
            }
            guard let isComplete = boolValueStrict(rawObj["is_complete_snapshot"]),
                  let rawTasks = rawObj["tasks"] as? [[String: Any]] else {
                return reject(.INVALID_SCHEMA)
            }
            guard isComplete, !rawTasks.isEmpty else {
                return reject(.INCOMPLETE_SNAPSHOT)
            }
            let currentVersion = state.appliedSnapshotVersions["\(rawSource)|\(scope)"] ?? 0
            guard snapshotVersion > currentVersion else {
                return reject(.STALE_SNAPSHOT_VERSION)
            }

            var seenExternalIDs = Set<String>()
            var parsedTasks: [BridgeSyncTaskItem] = []
            for rawTask in rawTasks {
                guard let extID = nonEmptyString(rawTask["external_id"]),
                      let title = nonEmptyString(rawTask["title"]) else {
                    return reject(.INVALID_SCHEMA)
                }
                guard seenExternalIDs.insert(extID).inserted else {
                    return reject(.INVALID_SCHEMA)
                }
                let tags = (rawTask["tags"] as? [String]) ?? []
                parsedTasks.append(BridgeSyncTaskItem(
                    externalID: extID,
                    title: title,
                    tags: FocusRecord.normalizedTags(tags)
                ))
            }

            var added: [BridgeSyncTaskItem] = []
            var updated: [BridgeTaskUpdateDiff] = []
            for item in parsedTasks {
                if let existing = findTask(in: state, taskSource: resolvedTaskSource, scope: scope, externalID: item.externalID) {
                    let canonicalTags = state.canonicalizedTags(item.tags)
                    if existing.title != item.title || existing.tags != canonicalTags || existing.isArchivedBySync {
                        updated.append(BridgeTaskUpdateDiff(
                            todoID: existing.id,
                            oldTitle: existing.title,
                            oldTags: existing.tags,
                            wasArchivedBySync: existing.isArchivedBySync,
                            newItem: item
                        ))
                    }
                } else {
                    added.append(item)
                }
            }
            let archived: [BridgeTaskArchiveDiff] = state.todos.compactMap { todo in
                guard todo.source == resolvedTaskSource,
                      todo.externalScope == scope,
                      !todo.isArchivedBySync,
                      let extID = todo.externalID,
                      !seenExternalIDs.contains(extID) else { return nil }
                return BridgeTaskArchiveDiff(todoID: todo.id, externalID: extID, title: todo.title)
            }
            let localUntouched = state.todos.filter { $0.source == .local }.count

            payload = .syncTasks(
                scope: scope,
                snapshotVersion: snapshotVersion,
                isCompleteSnapshot: true,
                tasks: parsedTasks
            )
            proposalScope = scope
            expectedExternalVersion = currentVersion
            syncDiff = BridgeSyncDiff(
                added: added,
                updated: updated,
                archived: archived,
                localUntouchedCount: localUntouched
            )

        case .upsertTask:
            guard let scope = nonEmptyString(rawObj["scope"]),
                  let extID = nonEmptyString(rawObj["external_id"]),
                  let title = nonEmptyString(rawObj["title"]) else {
                return reject(.INVALID_SCHEMA)
            }
            guard effectiveScopes.contains(scope) else {
                return reject(.UNAUTHORIZED_SCOPE)
            }
            let tags = FocusRecord.normalizedTags((rawObj["tags"] as? [String]) ?? [])
            payload = .upsertTask(scope: scope, item: BridgeSyncTaskItem(externalID: extID, title: title, tags: tags))
            proposalScope = scope

        case .archiveTask:
            guard let scope = nonEmptyString(rawObj["scope"]),
                  let extID = nonEmptyString(rawObj["external_id"]) else {
                return reject(.INVALID_SCHEMA)
            }
            guard effectiveScopes.contains(scope) else {
                return reject(.UNAUTHORIZED_SCOPE)
            }
            payload = .archiveTask(scope: scope, externalID: extID)
            proposalScope = scope

        case .proposeManualSession:
            guard let title = nonEmptyString(rawObj["title"]),
                  let occurredDay = nonEmptyString(rawObj["occurred_day"]),
                  FocusRecord.parseDayKey(occurredDay) != nil,
                  let tzID = nonEmptyString(rawObj["time_zone"]),
                  TimeZone(identifier: tzID) != nil,
                  let minutes = intValueNonBool(rawObj["recorded_minutes"]),
                  (1...600).contains(minutes),
                  let isEstimated = boolValueStrict(rawObj["is_estimated"]) else {
                return reject(.INVALID_SCHEMA)
            }
            let scope = nonEmptyString(rawObj["scope"])
            let todoExtID = nonEmptyString(rawObj["todo_external_id"])
            if todoExtID != nil, scope == nil {
                return reject(.INVALID_SCHEMA)
            }
            if let scope, !effectiveScopes.contains(scope) {
                return reject(.UNAUTHORIZED_SCOPE)
            }
            let tags = FocusRecord.normalizedTags((rawObj["tags"] as? [String]) ?? [])
            payload = .proposeManualSession(
                title: title,
                occurredDayKey: occurredDay,
                timeZoneIdentifier: tzID,
                recordedMinutes: minutes,
                isEstimated: isEstimated,
                tags: tags,
                scope: scope,
                todoExternalID: todoExtID
            )
            proposalScope = scope

        case .proposeReflection:
            guard let dayKey = nonEmptyString(rawObj["day_key"]),
                  FocusRecord.parseDayKey(dayKey) != nil,
                  let takeaway = nonEmptyString(rawObj["takeaway"]) else {
                return reject(.INVALID_SCHEMA)
            }
            let scope = nonEmptyString(rawObj["scope"])
            let todoExtID = nonEmptyString(rawObj["todo_external_id"])
            if todoExtID != nil, scope == nil {
                return reject(.INVALID_SCHEMA)
            }
            if let scope, !effectiveScopes.contains(scope) {
                return reject(.UNAUTHORIZED_SCOPE)
            }
            let blocker = nonEmptyString(rawObj["blocker"])
            let moodTag = nonEmptyString(rawObj["mood_tag"])
            payload = .proposeReflection(
                dayKey: dayKey,
                takeaway: takeaway,
                blocker: blocker,
                moodTag: moodTag,
                scope: scope,
                todoExternalID: todoExtID
            )
            proposalScope = scope
        }

        let affectedSnapshots = collectAffectedSnapshots(for: payload, taskSource: resolvedTaskSource, in: state)
        let envelope = BridgeEnvelope(
            schemaVersion: schemaVersion,
            source: rawSource,
            taskSource: resolvedTaskSource,
            op: op,
            createdAt: createdAt,
            idempotencyKey: rawKey,
            payload: payload
        )
        return .pendingConfirmation(BridgePendingProposal(
            id: proposalID,
            envelope: envelope,
            scope: proposalScope,
            expectedExternalVersion: expectedExternalVersion,
            expectedLocalRevision: state.localStateRevision,
            affectedFieldSnapshots: affectedSnapshots,
            localComputedContentHash: localSHA256,
            userConflictChoices: [:],
            syncDiff: syncDiff
        ))
    }

    private static func hasPreviewDrift(proposal: BridgePendingProposal, in state: FocusState) -> Bool {
        if case let .syncTasks(scope, _, _, _) = proposal.envelope.payload {
            let currentExtVersion = state.appliedSnapshotVersions["\(proposal.envelope.source)|\(scope)"] ?? 0
            if currentExtVersion != proposal.expectedExternalVersion {
                return true
            }
        }
        guard state.localStateRevision != proposal.expectedLocalRevision else { return false }

        // Check every snapshotted affected task row for local modifications or deletions.
        for snap in proposal.affectedFieldSnapshots {
            guard let current = state.todos.first(where: { $0.id == snap.todoID }) else {
                return true
            }
            if current.source != snap.source ||
                current.externalScope != snap.externalScope ||
                current.externalID != snap.externalID ||
                current.title != snap.title ||
                current.tags != snap.tags ||
                current.isCompleted != snap.isCompleted ||
                current.isArchivedBySync != snap.isArchivedBySync {
                return true
            }
        }

        // Detect ANY post-preview member added to the affected namespace/target (including non-incoming IDs in syncTasks!).
        let snapshottedIDs = Set(proposal.affectedFieldSnapshots.map(\.todoID))
        switch proposal.envelope.payload {
        case let .syncTasks(scope, _, _, _):
            if state.todos.contains(where: {
                $0.source == proposal.envelope.taskSource &&
                $0.externalScope == scope &&
                !snapshottedIDs.contains($0.id)
            }) {
                return true
            }
        case let .upsertTask(scope, item):
            if state.todos.contains(where: {
                $0.source == proposal.envelope.taskSource &&
                $0.externalScope == scope &&
                $0.externalID == item.externalID &&
                !snapshottedIDs.contains($0.id)
            }) {
                return true
            }
        case let .archiveTask(scope, externalID):
            if state.todos.contains(where: {
                $0.source == proposal.envelope.taskSource &&
                $0.externalScope == scope &&
                $0.externalID == externalID &&
                !snapshottedIDs.contains($0.id)
            }) {
                return true
            }
        case let .proposeManualSession(_, _, _, _, _, _, scope, todoExternalID):
            if let scope, let todoExternalID,
               let resolved = findUniqueTask(in: state, taskSource: proposal.envelope.taskSource, scope: scope, externalID: todoExternalID),
               !snapshottedIDs.contains(resolved.id) {
                return true
            }
        case let .proposeReflection(_, _, _, _, scope, todoExternalID):
            if let scope, let todoExternalID,
               let resolved = findUniqueTask(in: state, taskSource: proposal.envelope.taskSource, scope: scope, externalID: todoExternalID),
               !snapshottedIDs.contains(resolved.id) {
                return true
            }
        }
        return false
    }

    private static func archiveSyncTodo(at index: Int, in state: inout FocusState, at now: Date) {
        let id = state.todos[index].id
        state.todos[index].isArchivedBySync = true
        state.todos[index].archivedBySyncAt = now
        // Preserve activeTodoID during live work (REQ-B2), while preventing next-round inheritance.
        if state.seriesTodoID == id { state.seriesTodoID = nil }
        if state.currentTodoID == id { state.currentTodoID = nil }
    }

    static func applyConfirmedProposal(
        _ proposal: BridgePendingProposal,
        userChoices: [String: BridgeConflictChoice]? = nil,
        to state: inout FocusState,
        at now: Date
    ) -> Result<BridgeReceipt, BridgeErrorCode> {
        let env = proposal.envelope
        if !isWithinAcceptanceWindow(createdAt: env.createdAt, at: now) {
            return .failure(.EXPIRED_REQUEST)
        }

        let ledgerKey = "\(env.source)|\(env.idempotencyKey)"
        if let existing = state.appliedRequestLedger[ledgerKey] {
            if existing.localPayloadSHA256 == proposal.localComputedContentHash, existing.status == .applied {
                return .success(makeReceipt(
                    idempotencyKey: env.idempotencyKey,
                    source: env.source,
                    op: env.op.rawValue,
                    status: "duplicate_ignored",
                    at: now,
                    targetID: existing.targetID,
                    localPayloadSHA256: existing.localPayloadSHA256
                ))
            }
            return .failure(.IDEMPOTENCY_CONFLICT)
        }

        if hasPreviewDrift(proposal: proposal, in: state) {
            if case let .syncTasks(scope, _, _, _) = env.payload {
                let currentExtVersion = state.appliedSnapshotVersions["\(env.source)|\(scope)"] ?? 0
                if currentExtVersion != proposal.expectedExternalVersion {
                    return .failure(.STALE_SNAPSHOT_VERSION)
                }
            }
            return .failure(.PREVIEW_STALE)
        }

        if case let .syncTasks(scope, _, _, tasks) = env.payload {
            let incomingIDs = Set(tasks.map(\.externalID))
            let previewArchivedIDs = Set((proposal.syncDiff?.archived ?? []).map(\.todoID))
            let actualToArchiveIDs = Set(state.todos.compactMap { todo -> UUID? in
                guard todo.source == env.taskSource,
                      todo.externalScope == scope,
                      !todo.isArchivedBySync,
                      let extID = todo.externalID,
                      !incomingIDs.contains(extID) else { return nil }
                return todo.id
            })
            if actualToArchiveIDs != previewArchivedIDs {
                return .failure(.PREVIEW_STALE)
            }
        }

        let resolvedChoices = userChoices ?? proposal.userConflictChoices
        var targetID: UUID? = nil

        switch env.payload {
        case let .syncTasks(scope, snapshotVersion, _, tasks):
            var incomingIDs = Set<String>()
            for item in tasks {
                incomingIDs.insert(item.externalID)
                let choice = resolvedChoices[item.externalID] ?? .applyIncoming
                if let index = state.todos.firstIndex(where: {
                    $0.source == env.taskSource && $0.externalScope == scope && $0.externalID == item.externalID
                }) {
                    if choice == .applyIncoming {
                        state.todos[index].title = item.title
                        state.todos[index].tags = state.canonicalizedTags(item.tags)
                        state.todos[index].isArchivedBySync = false
                        state.todos[index].archivedBySyncAt = nil
                    }
                    if targetID == nil { targetID = state.todos[index].id }
                } else {
                    let created = FocusTodo(
                        title: item.title,
                        isCompleted: false,
                        createdAt: now,
                        completedAt: nil,
                        tags: state.canonicalizedTags(item.tags),
                        projectID: nil,
                        source: env.taskSource,
                        externalScope: scope,
                        externalID: item.externalID,
                        isArchivedBySync: false,
                        archivedBySyncAt: nil
                    )
                    state.todos.append(created)
                    if targetID == nil { targetID = created.id }
                }
            }
            for index in state.todos.indices {
                if state.todos[index].source == env.taskSource,
                   state.todos[index].externalScope == scope,
                   !state.todos[index].isArchivedBySync,
                   let extID = state.todos[index].externalID,
                   !incomingIDs.contains(extID) {
                    archiveSyncTodo(at: index, in: &state, at: now)
                }
            }
            state.appliedSnapshotVersions["\(env.source)|\(scope)"] = snapshotVersion

        case let .upsertTask(scope, item):
            let choice = resolvedChoices[item.externalID] ?? .applyIncoming
            if let index = state.todos.firstIndex(where: {
                $0.source == env.taskSource && $0.externalScope == scope && $0.externalID == item.externalID
            }) {
                if choice == .applyIncoming {
                    state.todos[index].title = item.title
                    state.todos[index].tags = state.canonicalizedTags(item.tags)
                    state.todos[index].isArchivedBySync = false
                    state.todos[index].archivedBySyncAt = nil
                }
                targetID = state.todos[index].id
            } else {
                let created = FocusTodo(
                    title: item.title,
                    isCompleted: false,
                    createdAt: now,
                    completedAt: nil,
                    tags: state.canonicalizedTags(item.tags),
                    projectID: nil,
                    source: env.taskSource,
                    externalScope: scope,
                    externalID: item.externalID,
                    isArchivedBySync: false,
                    archivedBySyncAt: nil
                )
                state.todos.append(created)
                targetID = created.id
            }

        case let .archiveTask(scope, externalID):
            if let index = state.todos.firstIndex(where: {
                $0.source == env.taskSource && $0.externalScope == scope && $0.externalID == externalID
            }) {
                archiveSyncTodo(at: index, in: &state, at: now)
                targetID = state.todos[index].id
            }

        case let .proposeManualSession(title, occurredDayKey, tzID, minutes, isEstimated, tags, scope, todoExternalID):
            let linkedTodoID: UUID?
            if let scope, let todoExternalID {
                linkedTodoID = findUniqueTask(
                    in: state,
                    taskSource: env.taskSource,
                    scope: scope,
                    externalID: todoExternalID
                )?.id
            } else {
                linkedTodoID = nil
            }
            let resolvedTags: [String]? = tags.isEmpty ? nil : tags
            guard let inserted = try? state.addDurationOnlyBackfill(
                name: title,
                occurredDayKey: occurredDayKey,
                timeZoneIdentifier: tzID,
                minutes: minutes,
                tags: resolvedTags,
                todoID: linkedTodoID,
                source: env.taskSource.confirmedBackfillSource,
                isEstimated: isEstimated,
                completed: false,
                at: now
            ) else {
                return .failure(.INVALID_SCHEMA)
            }
            targetID = inserted.id

        case let .proposeReflection(dayKey, takeaway, blocker, moodTag, scope, todoExternalID):
            let linkedTodoID: UUID?
            if let scope, let todoExternalID {
                linkedTodoID = findUniqueTask(
                    in: state,
                    taskSource: env.taskSource,
                    scope: scope,
                    externalID: todoExternalID
                )?.id
            } else {
                linkedTodoID = nil
            }
            // Enforce privacy default (B4 / §6.1): proposals ALWAYS land as local-only shareWithMuse = false.
            guard let createdID = state.addReflection(
                dayKey: dayKey,
                todoID: linkedTodoID,
                takeaway: takeaway,
                blocker: blocker,
                moodTag: moodTag,
                shareWithMuse: false,
                source: env.taskSource,
                at: now
            ) else {
                return .failure(.INVALID_SCHEMA)
            }
            targetID = createdID
        }

        state.appliedRequestLedger[ledgerKey] = AppliedRequestRecord(
            localPayloadSHA256: proposal.localComputedContentHash,
            status: .applied,
            appliedAt: now,
            requestCreatedAt: env.createdAt,
            targetID: targetID
        )
        state.pruneExpiredLedgerEntries(at: now, retentionSeconds: ledgerRetentionSeconds)
        state.localStateRevision += 1

        return .success(makeReceipt(
            idempotencyKey: env.idempotencyKey,
            source: env.source,
            op: env.op.rawValue,
            status: "applied",
            at: now,
            targetID: targetID,
            localPayloadSHA256: proposal.localComputedContentHash
        ))
    }

    @discardableResult
    static func rejectProposal(
        _ proposal: BridgePendingProposal,
        in state: inout FocusState,
        at now: Date
    ) -> Result<BridgeReceipt, BridgeErrorCode> {
        let env = proposal.envelope
        guard isWithinAcceptanceWindow(createdAt: env.createdAt, at: now) else {
            return .failure(.EXPIRED_REQUEST)
        }
        let ledgerKey = "\(env.source)|\(env.idempotencyKey)"
        if let existing = state.appliedRequestLedger[ledgerKey] {
            if existing.status == .applied || existing.status == .rejectedByUser {
                return .failure(.IDEMPOTENCY_CONFLICT)
            }
        }
        state.appliedRequestLedger[ledgerKey] = AppliedRequestRecord(
            localPayloadSHA256: proposal.localComputedContentHash,
            status: .rejectedByUser,
            appliedAt: now,
            requestCreatedAt: env.createdAt,
            targetID: nil
        )
        state.pruneExpiredLedgerEntries(at: now, retentionSeconds: ledgerRetentionSeconds)
        state.localStateRevision += 1
        return .success(makeReceipt(
            idempotencyKey: env.idempotencyKey,
            source: env.source,
            op: env.op.rawValue,
            status: "rejected_by_user",
            at: now,
            localPayloadSHA256: proposal.localComputedContentHash
        ))
    }

    // MARK: - Row-Level Scope Filter & Field-Level Allowlist Export Builders (§5.4 & B4)

    static func buildManualTasksExport(
        state: FocusState, provider: ManualBridgeProvider
    ) -> ManualBridgeTasksExport {
        let scope = "daily_study_plan"
        let tasks = state.todos.compactMap { todo -> ManualBridgeTasksExport.Task? in
            guard todo.source == provider.taskSource, todo.externalScope == scope,
                  let externalID = todo.externalID else { return nil }
            return .init(
                external_id: externalID, title: todo.title,
                is_completed: todo.isCompleted, is_archived: todo.isArchivedBySync
            )
        }
        return .init(schema_version: supportedSchemaVersion, source: provider.rawValue, scope: scope, tasks: tasks)
    }

    static func isTodoAuthorizedForExport(_ todo: FocusTodo, authorizedScopes: Set<String>) -> Bool {
        guard todo.source == .muse, let scope = todo.externalScope else { return false }
        return authorizedScopes.contains(scope)
    }

    static func buildSummaryExport(
        state: FocusState,
        day: Date,
        authorizedScopes: Set<String>,
        exportedAt: Date,
        calendar: Calendar = .current,
        freshnessHint: String = "snapshot_only"
    ) -> BridgeSummaryExport {
        let dayKey = FocusRecord.dayKey(for: day, calendar: calendar)
        var liveSeconds = 0
        var confirmedBackfillSeconds = 0
        var hasEstimatedEntries = false
        var categoryBuckets: [String: (display: String, seconds: TimeInterval)] = [:]
        let otherProviderTaskIDs = Set(state.todos.filter { $0.source.isManualAssistantOnly }.map(\.id))

        for record in state.records
        where !record.excludeFromMuseExport && record.todoID.map({ !otherProviderTaskIDs.contains($0) }) != false {
            let secs = record.seconds(on: day, calendar: calendar)
            guard secs > 0 else { continue }
            if record.source == .liveTimer {
                liveSeconds += Int(secs.rounded())
            } else {
                confirmedBackfillSeconds += Int(secs.rounded())
            }
            if record.isEstimated {
                hasEstimatedEntries = true
            }
            let catKey = FocusRecord.tagIdentity(record.category)
            let existing = categoryBuckets[catKey] ?? (record.category, 0)
            categoryBuckets[catKey] = (existing.display, existing.seconds + secs)
        }

        var byCategorySeconds: [String: Int] = [:]
        for entry in categoryBuckets.values {
            byCategorySeconds[entry.display] = Int(entry.seconds.rounded())
        }

        let authorizedTodos = state.todos.filter { isTodoAuthorizedForExport($0, authorizedScopes: authorizedScopes) }
        // Count authorized completions occurring on day even after archive-by-sync (REQ-F1 / B5).
        let completedAuthorizedCount = authorizedTodos.filter { todo in
            guard todo.isCompleted, let completedAt = todo.completedAt else { return false }
            return FocusRecord.dayKey(for: completedAt, calendar: calendar) == dayKey
        }.count

        let sharedReflectionsCount = state.reflections.filter {
            $0.shareWithMuse && !$0.source.isManualAssistantOnly && $0.dayKey == dayKey
        }.count

        return BridgeSummaryExport(
            schema_version: supportedSchemaVersion,
            exported_at: formatISO8601UTC(exportedAt),
            freshness_hint: freshnessHint,
            day_key: dayKey,
            live_seconds: liveSeconds,
            confirmed_backfill_seconds: confirmedBackfillSeconds,
            has_estimated_entries: hasEstimatedEntries,
            by_category_seconds: byCategorySeconds,
            completed_tasks_count: completedAuthorizedCount,
            authorized_scope_tasks_count: authorizedTodos.count,
            shared_reflections_count: sharedReflectionsCount
        )
    }

    static func buildTasksExport(
        state: FocusState,
        authorizedScopes: Set<String>,
        exportedAt: Date,
        calendar: Calendar = .current
    ) -> BridgeTasksExport {
        let items = state.todos.compactMap { todo -> BridgeTaskExportItem? in
            guard isTodoAuthorizedForExport(todo, authorizedScopes: authorizedScopes) else { return nil }
            let completedDayKey = (todo.isCompleted ? todo.completedAt : nil).map {
                FocusRecord.dayKey(for: $0, calendar: calendar)
            }
            return BridgeTaskExportItem(
                id: todo.id.uuidString,
                external_id: todo.externalID,
                scope: todo.externalScope,
                title: todo.title,
                tags: todo.tags,
                isCompleted: todo.isCompleted,
                completedDayKey: completedDayKey,
                isArchivedBySync: todo.isArchivedBySync
            )
        }
        return BridgeTasksExport(
            schema_version: supportedSchemaVersion,
            exported_at: formatISO8601UTC(exportedAt),
            tasks: items
        )
    }

    static func buildRecentSessionsExport(
        state: FocusState,
        referenceDate: Date,
        authorizedScopes: Set<String>,
        exportedAt: Date,
        calendar: Calendar = .current
    ) -> BridgeRecentSessionsExport {
        let endDayStart = calendar.startOfDay(for: referenceDate)
        let startDay = calendar.date(byAdding: .day, value: -13, to: endDayStart) ?? endDayStart
        let startKey = FocusRecord.dayKey(for: startDay, calendar: calendar)
        let endKey = FocusRecord.dayKey(for: endDayStart, calendar: calendar)

        let todoByID = Dictionary(uniqueKeysWithValues: state.todos.map { ($0.id, $0) })
        let eligible = state.records
            .compactMap { record -> (sort: Date, item: BridgeRecentSessionExportItem)? in
                guard !record.excludeFromMuseExport, record.seconds > 0,
                      record.todoID.flatMap({ todoByID[$0] })?.source.isManualAssistantOnly != true,
                      let dayKey = record.resolvedOccurredDayKey(calendar: calendar),
                      dayKey >= startKey, dayKey <= endKey else {
                    return nil
                }
                let authorizedExtID: String?
                if let tid = record.todoID,
                   let todo = todoByID[tid],
                   isTodoAuthorizedForExport(todo, authorizedScopes: authorizedScopes) {
                    authorizedExtID = todo.externalID
                } else {
                    authorizedExtID = nil
                }
                let item = BridgeRecentSessionExportItem(
                    id: record.id.uuidString,
                    occurred_day_key: dayKey,
                    primary_category: record.category,
                    actual_seconds: Int(record.seconds.rounded()),
                    source: record.source.rawValue,
                    precision: record.precision.rawValue,
                    is_estimated: record.isEstimated,
                    todo_external_id: authorizedExtID
                )
                return (record.sortTimestamp, item)
            }
            .sorted { $0.sort > $1.sort }
            .prefix(50)
            .map(\.item)

        return BridgeRecentSessionsExport(
            schema_version: supportedSchemaVersion,
            exported_at: formatISO8601UTC(exportedAt),
            sessions: Array(eligible)
        )
    }

    static func buildSharedReflectionsExport(
        state: FocusState,
        authorizedScopes: Set<String>,
        exportedAt: Date
    ) -> BridgeSharedReflectionsExport {
        let todoByID = Dictionary(uniqueKeysWithValues: state.todos.map { ($0.id, $0) })
        let items = state.reflections
            .filter { $0.shareWithMuse && !$0.source.isManualAssistantOnly }
            .map { reflection in
                let authorizedExtID: String?
                if let tid = reflection.todoID,
                   let todo = todoByID[tid],
                   isTodoAuthorizedForExport(todo, authorizedScopes: authorizedScopes) {
                    authorizedExtID = todo.externalID
                } else {
                    authorizedExtID = nil
                }
                return BridgeSharedReflectionExportItem(
                    id: reflection.id.uuidString,
                    day_key: reflection.dayKey,
                    todo_external_id: authorizedExtID,
                    takeaway: reflection.takeaway,
                    blocker: reflection.blocker,
                    mood_tag: reflection.moodTag
                )
            }
        return BridgeSharedReflectionsExport(
            schema_version: supportedSchemaVersion,
            exported_at: formatISO8601UTC(exportedAt),
            reflections: items
        )
    }
}
