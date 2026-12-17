import Foundation

enum FocusPhase: String, Codable { case idle, work, rest, workFinished, restFinished }
enum FocusRestKind: String, Codable, Equatable { case short, long }
enum FocusTimingMode: String, Codable, Equatable, CaseIterable { case fixed, countUp }
enum FocusRecordSource: String, Codable, Equatable {
    case liveTimer, manualLocal, museAssistedConfirmed, chatGPTAssistedConfirmed, geminiAssistedConfirmed

    var isManualAssistantOnly: Bool {
        self == .chatGPTAssistedConfirmed || self == .geminiAssistedConfirmed
    }

    var backfillLabel: String {
        switch self {
        case .liveTimer, .manualLocal: return "补录"
        case .museAssistedConfirmed: return "Muse补录"
        case .chatGPTAssistedConfirmed: return "ChatGPT补录"
        case .geminiAssistedConfirmed: return "Gemini补录"
        }
    }
}
enum FocusRecordPrecision: String, Codable, Equatable { case timedSegments, durationOnly }
enum FocusTaskSource: String, Codable, Equatable {
    case local, muse, chatgpt, gemini

    var isManualAssistantOnly: Bool { self == .chatgpt || self == .gemini }

    var confirmedBackfillSource: FocusRecordSource {
        switch self {
        case .local: return .manualLocal
        case .muse: return .museAssistedConfirmed
        case .chatgpt: return .chatGPTAssistedConfirmed
        case .gemini: return .geminiAssistedConfirmed
        }
    }
}

enum AppliedRequestStatus: String, Codable, Equatable {
    case applied
    case rejectedByUser = "rejected_by_user"
    case queued
}

struct AppliedRequestRecord: Codable, Equatable {
    let localPayloadSHA256: String
    let status: AppliedRequestStatus
    let appliedAt: Date
    let requestCreatedAt: Date
    let targetID: UUID?
}

struct FocusReflection: Codable, Identifiable, Equatable {
    let id: UUID
    let createdAt: Date
    var updatedAt: Date
    var dayKey: String
    var todoID: UUID?
    var recordID: UUID?
    var takeaway: String
    var blocker: String?
    var moodTag: String?
    /// Privacy default (Decision 4 / B4): always local-only unless explicitly opted in.
    var shareWithMuse: Bool
    var source: FocusTaskSource

    init(id: UUID = UUID(), createdAt: Date, updatedAt: Date? = nil, dayKey: String,
         todoID: UUID? = nil, recordID: UUID? = nil, takeaway: String,
         blocker: String? = nil, moodTag: String? = nil,
         shareWithMuse: Bool = false, source: FocusTaskSource = .local) {
        self.id = id
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.dayKey = dayKey
        self.todoID = todoID
        self.recordID = recordID
        self.takeaway = takeaway.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBlocker = blocker?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.blocker = (trimmedBlocker?.isEmpty == true) ? nil : trimmedBlocker
        let trimmedMood = moodTag?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.moodTag = (trimmedMood?.isEmpty == true) ? nil : trimmedMood
        self.shareWithMuse = shareWithMuse
        self.source = source
    }

    private enum CodingKeys: String, CodingKey {
        case id, createdAt, updatedAt, dayKey, todoID, recordID, takeaway, blocker, moodTag, shareWithMuse, source
    }

    init(from decoder: Decoder) throws {
        let v = try decoder.container(keyedBy: CodingKeys.self)
        id = try v.decode(UUID.self, forKey: .id)
        createdAt = try v.decode(Date.self, forKey: .createdAt)
        updatedAt = try v.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        dayKey = try v.decode(String.self, forKey: .dayKey)
        todoID = try v.decodeIfPresent(UUID.self, forKey: .todoID)
        recordID = try v.decodeIfPresent(UUID.self, forKey: .recordID)
        takeaway = try v.decode(String.self, forKey: .takeaway)
        blocker = try v.decodeIfPresent(String.self, forKey: .blocker)
        moodTag = try v.decodeIfPresent(String.self, forKey: .moodTag)
        shareWithMuse = try v.decodeIfPresent(Bool.self, forKey: .shareWithMuse) ?? false
        source = try v.decodeIfPresent(FocusTaskSource.self, forKey: .source) ?? .local
    }
}

struct FocusOverlapInfo: Equatable {
    let recordID: UUID
    let recordName: String
    let overlapSeconds: TimeInterval
}

enum BackfillError: LocalizedError, Equatable {
    case emptyName, invalidDayKey, invalidDuration, invalidTimeRange
    var errorDescription: String? {
        switch self {
        case .emptyName: return "请输入补录内容名称。"
        case .invalidDayKey: return "补录日期格式无效。"
        case .invalidDuration: return "补录时长需在 1 至 600 分钟之间。"
        case .invalidTimeRange: return "结束时间必须晚于开始时间。"
        }
    }
}

final class LegacyDecodeTracker {
    var sawUntaggedRecord = false
    var sawPreV17Schema = false
}

extension CodingUserInfoKey {
    static let legacyDecodeTracker = CodingUserInfoKey(rawValue: "com.dilyar.TomatoBarPersonal.legacyDecodeTracker")!
}

struct FocusSegment: Codable, Equatable {
    let start: Date
    let end: Date
    var seconds: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

struct FocusRecord: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    let createdAt: Date?
    var updatedAt: Date?
    let startedAt: Date?
    let endedAt: Date?
    let plannedSeconds: TimeInterval?
    let recordedSeconds: TimeInterval?
    let completed: Bool
    let segments: [FocusSegment]
    var tags: [String]
    /// Optional task link. Older records decode with nil, so existing history stays intact.
    let todoID: UUID?
    /// Optional parent project link. Older records decode with nil.
    let projectID: UUID?
    /// Sticky so deleting, moving or completing the linked task cannot later
    /// disclose the original assistant-derived timing/category to Muse.
    private let museExportExcluded: Bool?
    var excludeFromMuseExport: Bool { museExportExcluded == true || source.isManualAssistantOnly }
    let source: FocusRecordSource
    let precision: FocusRecordPrecision
    let isEstimated: Bool
    let occurredDayKey: String?
    let timeZoneIdentifier: String?

    init(id: UUID, name: String, startedAt: Date?, endedAt: Date?, plannedSeconds: TimeInterval?,
         completed: Bool, segments: [FocusSegment], tags: [String] = [], todoID: UUID? = nil, projectID: UUID? = nil,
         createdAt: Date? = nil, updatedAt: Date? = nil, recordedSeconds: TimeInterval? = nil,
         source: FocusRecordSource = .liveTimer, precision: FocusRecordPrecision = .timedSegments,
         excludeFromMuseExport: Bool = false, isEstimated: Bool = false, occurredDayKey: String? = nil, timeZoneIdentifier: String? = nil) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.completed = completed
        self.tags = Self.normalizedTags(tags)
        self.todoID = todoID
        self.projectID = projectID
        self.source = source
        self.museExportExcluded = excludeFromMuseExport ? true : nil
        self.precision = precision
        self.isEstimated = isEstimated
        self.occurredDayKey = occurredDayKey
        self.timeZoneIdentifier = timeZoneIdentifier
        if precision == .durationOnly {
            // Honest .durationOnly invariant (B3): never fabricate clock timestamps or segments.
            self.startedAt = nil
            self.endedAt = nil
            self.plannedSeconds = nil
            self.segments = []
            self.recordedSeconds = max(0, recordedSeconds ?? 0)
        } else {
            self.startedAt = startedAt
            self.endedAt = endedAt
            self.plannedSeconds = plannedSeconds
            self.segments = segments
            self.recordedSeconds = nil
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, createdAt, updatedAt, startedAt, endedAt, plannedSeconds, recordedSeconds,
             completed, segments, tags, todoID, projectID, source, precision, isEstimated,
             occurredDayKey, timeZoneIdentifier
        case museExportExcluded = "excludeFromMuseExport"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        createdAt = try values.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try values.decodeIfPresent(Date.self, forKey: .updatedAt)
        completed = try values.decode(Bool.self, forKey: .completed)
        let decodedTags = try values.decodeIfPresent([String].self, forKey: .tags)
        if decodedTags == nil,
           let tracker = decoder.userInfo[.legacyDecodeTracker] as? LegacyDecodeTracker {
            tracker.sawUntaggedRecord = true
        }
        tags = Self.normalizedTags(decodedTags ?? [])
        todoID = try values.decodeIfPresent(UUID.self, forKey: .todoID)
        projectID = try values.decodeIfPresent(UUID.self, forKey: .projectID)
        source = try values.decodeIfPresent(FocusRecordSource.self, forKey: .source) ?? .liveTimer
        museExportExcluded = try values.decodeIfPresent(Bool.self, forKey: .museExportExcluded) == true ? true : nil
        precision = try values.decodeIfPresent(FocusRecordPrecision.self, forKey: .precision) ?? .timedSegments
        isEstimated = try values.decodeIfPresent(Bool.self, forKey: .isEstimated) ?? false
        occurredDayKey = try values.decodeIfPresent(String.self, forKey: .occurredDayKey)
        timeZoneIdentifier = try values.decodeIfPresent(String.self, forKey: .timeZoneIdentifier)
        if precision == .durationOnly {
            startedAt = nil
            endedAt = nil
            plannedSeconds = nil
            segments = []
            recordedSeconds = max(0, (try values.decodeIfPresent(TimeInterval.self, forKey: .recordedSeconds)) ?? 0)
        } else {
            startedAt = try values.decode(Date.self, forKey: .startedAt)
            endedAt = try values.decode(Date.self, forKey: .endedAt)
            plannedSeconds = try values.decodeIfPresent(TimeInterval.self, forKey: .plannedSeconds)
            segments = try values.decode([FocusSegment].self, forKey: .segments)
            recordedSeconds = nil
        }
    }

    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    static func parseDayKey(_ key: String) -> (year: Int, month: Int, day: Int)? {
        guard key.utf8.count == 10 else { return nil }
        let bytes = Array(key.utf8)
        guard bytes[4] == 45, bytes[7] == 45 else { return nil }
        for (idx, b) in bytes.enumerated() where idx != 4 && idx != 7 {
            guard b >= 48 && b <= 57 else { return nil }
        }
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]),
              (1...9999).contains(year),
              (1...12).contains(month),
              (1...31).contains(day)
        else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        var comps = DateComponents()
        comps.calendar = cal
        comps.timeZone = cal.timeZone
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 12
        guard let date = cal.date(from: comps) else { return nil }
        let roundTrip = cal.dateComponents([.year, .month, .day], from: date)
        guard roundTrip.year == year, roundTrip.month == month, roundTrip.day == day else { return nil }
        return (year, month, day)
    }

    static func dayInterval(for key: String, timeZoneIdentifier: String?,
                            fallbackCalendar: Calendar = .current) -> DateInterval? {
        guard let parsed = parseDayKey(key) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? fallbackCalendar.timeZone
        var comps = DateComponents()
        comps.year = parsed.year
        comps.month = parsed.month
        comps.day = parsed.day
        comps.hour = 12
        guard let noon = cal.date(from: comps) else { return nil }
        return cal.dateInterval(of: .day, for: noon)
    }

    static func normalizedTags(_ tags: [String]) -> [String] {
        var result: [String] = []
        var identities = Set<String>()
        for raw in tags {
            let tag = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !tag.isEmpty && identities.insert(tagIdentity(tag)).inserted {
                result.append(tag)
            }
        }
        return result
    }

    /// Case folding preserves display spelling while giving tags, filters and totals
    /// the same identity, including Unicode aliases such as Straße/STRASSE.
    static func tagIdentity(_ tag: String) -> String {
        tag.folding(options: .caseInsensitive, locale: nil)
    }

    static func sameTag(_ lhs: String, _ rhs: String) -> Bool {
        tagIdentity(lhs) == tagIdentity(rhs)
    }

    /// Key `categoryStyles` stores an override under for a *newly written* override.
    /// `lowercased()` is kept because existing sessions.json files already use it, but it
    /// is only half the contract: matching an existing key must use `sameTag`, otherwise
    /// editor and save path can disagree on the spelling of the same category.
    static func styleStorageKey(for category: String) -> String { category.lowercased() }

    static func togglingTag(_ tag: String, in tags: [String]) -> [String] {
        let tag = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        let tags = normalizedTags(tags)
        guard !tag.isEmpty else { return tags }
        if tags.contains(where: { sameTag($0, tag) }) {
            return tags.filter { !sameTag($0, tag) }
        }
        return tags + [tag]
    }

    /// The statistics category *is* the first tag, so changing category means moving the
    /// chosen tag to the front. Every other tag is kept, and the previous first tag stays
    /// on as an ordinary tag the user can remove separately — removing a tag and changing
    /// the category must stay visibly different operations. Dedupe is case-insensitive,
    /// matching normalizedTags.
    ///
    /// An empty category is a no-op, not a way to clear tags: "未分类" is merely what an
    /// empty tag list displays as, so it is never offered as a choice. Clearing every tag
    /// to reach it would destroy the other tags this method exists to preserve.
    static func tags(withPrimaryCategory category: String, in tags: [String]) -> [String] {
        let primary = category.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = normalizedTags(tags)
        guard !primary.isEmpty else { return normalized }
        return [primary] + normalized.filter { !sameTag($0, primary) }
    }

    func hasTag(_ tag: String) -> Bool {
        tags.contains { Self.sameTag($0, tag) }
    }
    var seconds: TimeInterval {
        precision == .durationOnly
            ? max(0, recordedSeconds ?? 0)
            : segments.reduce(0) { $0 + $1.seconds }
    }
    var sortTimestamp: Date {
        if let startedAt { return startedAt }
        if let dayKey = occurredDayKey,
           let interval = Self.dayInterval(for: dayKey, timeZoneIdentifier: timeZoneIdentifier) {
            return interval.start
        }
        return createdAt ?? .distantPast
    }
    func resolvedOccurredDayKey(calendar: Calendar = .current) -> String? {
        if let occurredDayKey, Self.parseDayKey(occurredDayKey) != nil {
            return occurredDayKey
        }
        if let startedAt { return Self.dayKey(for: startedAt, calendar: calendar) }
        if let endedAt { return Self.dayKey(for: endedAt, calendar: calendar) }
        return nil
    }
    func seconds(on day: Date, calendar: Calendar = .current) -> TimeInterval {
        if precision == .durationOnly {
            return resolvedOccurredDayKey(calendar: calendar) == Self.dayKey(for: day, calendar: calendar)
                ? seconds : 0
        }
        guard let interval = calendar.dateInterval(of: .day, for: day) else { return 0 }
        return segments.reduce(0) { sum, segment in
            sum + max(0, min(segment.end, interval.end).timeIntervalSince(max(segment.start, interval.start)))
        }
    }
}

struct FocusProject: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var tags: [String]
    var color: String?
    var isCompleted: Bool
    var completedAt: Date?
    var isArchived: Bool {
        get { isCompleted }
        set { isCompleted = newValue }
    }
    let createdAt: Date

    init(id: UUID = UUID(), name: String, tags: [String] = [], color: String? = nil,
         isCompleted: Bool = false, isArchived: Bool = false, completedAt: Date? = nil, createdAt: Date) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.tags = FocusRecord.normalizedTags(tags)
        self.color = color
        self.isCompleted = isCompleted || isArchived
        self.completedAt = self.isCompleted ? completedAt : nil
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, tags, color, isArchived, isCompleted, completedAt, createdAt
    }

    init(from decoder: Decoder) throws {
        let v = try decoder.container(keyedBy: CodingKeys.self)
        id = try v.decode(UUID.self, forKey: .id)
        name = try v.decode(String.self, forKey: .name)
        tags = FocusRecord.normalizedTags(try v.decodeIfPresent([String].self, forKey: .tags) ?? [])
        color = try v.decodeIfPresent(String.self, forKey: .color)
        let legacyArchived = try v.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
        isCompleted = try v.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? legacyArchived
        completedAt = try v.decodeIfPresent(Date.self, forKey: .completedAt)
        createdAt = try v.decode(Date.self, forKey: .createdAt)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(tags, forKey: .tags)
        try container.encodeIfPresent(color, forKey: .color)
        try container.encode(isCompleted, forKey: .isArchived)
        try container.encode(isCompleted, forKey: .isCompleted)
        try container.encodeIfPresent(completedAt, forKey: .completedAt)
        try container.encode(createdAt, forKey: .createdAt)
    }
}

struct FocusTodo: Codable, Identifiable, Equatable {
    let id: UUID
    var title: String
    var isCompleted: Bool
    let createdAt: Date
    var completedAt: Date?
    /// Tags every focus started from this task inherits. The first one becomes the
    /// record's statistics category, exactly like a record's own tags.
    var tags: [String]
    /// Optional parent project / goal ID.
    var projectID: UUID?
    var source: FocusTaskSource
    var externalScope: String?
    var externalID: String?
    var isArchivedBySync: Bool
    var archivedBySyncAt: Date?
    var plan = TaskPlan()

    init(id: UUID = UUID(), title: String, isCompleted: Bool = false,
         createdAt: Date, completedAt: Date? = nil, tags: [String] = [], projectID: UUID? = nil,
         source: FocusTaskSource = .local, externalScope: String? = nil, externalID: String? = nil,
         isArchivedBySync: Bool = false, archivedBySyncAt: Date? = nil) {
        self.id = id
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.tags = FocusRecord.normalizedTags(tags)
        self.projectID = projectID
        self.source = source
        self.externalScope = externalScope
        self.externalID = externalID
        self.isArchivedBySync = isArchivedBySync
        self.archivedBySyncAt = archivedBySyncAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, isCompleted, createdAt, completedAt, tags, projectID,
             source, externalScope, externalID, isArchivedBySync, archivedBySyncAt, plan
    }

    /// Todos written before tags or projects existed decode with empty list and nil.
    init(from decoder: Decoder) throws {
        let v = try decoder.container(keyedBy: CodingKeys.self)
        id = try v.decode(UUID.self, forKey: .id)
        title = try v.decode(String.self, forKey: .title)
        isCompleted = try v.decode(Bool.self, forKey: .isCompleted)
        createdAt = try v.decode(Date.self, forKey: .createdAt)
        completedAt = try v.decodeIfPresent(Date.self, forKey: .completedAt)
        tags = FocusRecord.normalizedTags(try v.decodeIfPresent([String].self, forKey: .tags) ?? [])
        projectID = try v.decodeIfPresent(UUID.self, forKey: .projectID)
        source = try v.decodeIfPresent(FocusTaskSource.self, forKey: .source) ?? .local
        externalScope = try v.decodeIfPresent(String.self, forKey: .externalScope)
        externalID = try v.decodeIfPresent(String.self, forKey: .externalID)
        isArchivedBySync = try v.decodeIfPresent(Bool.self, forKey: .isArchivedBySync) ?? false
        archivedBySyncAt = try v.decodeIfPresent(Date.self, forKey: .archivedBySyncAt)
        plan = try v.decodeIfPresent(TaskPlan.self, forKey: .plan) ?? TaskPlan()
    }

    /// Parses inline #tag expressions from quick user input (e.g. "阅读章节 #学习").
    static func parseInput(_ raw: String) -> (title: String, tags: [String]) {
        let parts = raw.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        var tags: [String] = []
        var titleWords: [String] = []
        for part in parts {
            if part.hasPrefix("#") && part.count > 1 {
                let tag = String(part.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
                if !tag.isEmpty { tags.append(tag) }
            } else {
                titleWords.append(part)
            }
        }
        let title = titleWords.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return (title.isEmpty ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : title, FocusRecord.normalizedTags(tags))
    }
}

/// All timing decisions accept a clock value so pause, completion and recovery are testable.
struct FocusState: Codable {
    var phase: FocusPhase = .idle
    var paused = false
    var name = ""
    var startedAt: Date?
    var segmentStart: Date?
    var deadline: Date?
    var remaining: TimeInterval = 0
    var planned: TimeInterval = 0
    var segments: [FocusSegment] = []
    var rounds = 0
    var records: [FocusRecord] = []
    /// Lightweight task list shared by the main window and the menu-bar popover.
    /// Array order is the user's manual order; completion never auto-deletes an item.
    var todos: [FocusTodo] = []
    /// Project / Goal containers grouping subtasks (Bluebird-style).
    var projects: [FocusProject] = []
    /// The task associated with the currently running focus, if any.
    var activeTodoID: UUID?
    /// The task context for the current Pomodoro set. Unlike `activeTodoID`, this survives
    /// work completion and rest so 「开始下一轮」 keeps attributing later rounds to the same
    /// task. It is cleared when the set ends, the focus is cancelled, the task is completed
    /// or deleted, or the user explicitly prepares a different/manual target.
    var seriesTodoID: UUID?
    /// The task the user has chosen to keep working on (Bluebird-style). Unlike
    /// `seriesTodoID` it is sticky across sets: ending a set or the app restarting keeps it.
    /// Cleared only when the user picks free focus / another task, or completes or
    /// deletes the task.
    var currentTodoID: UUID?
    /// Tags chosen up front for free focus (no task selected). Sticky like currentTodoID.
    var draftTags: [String] = []
    /// Tags of the running work, frozen at start and written into its record.
    var activeTags: [String] = []
    private var activeMuseExportExcluded: Bool?
    private(set) var activeAssistantFocusID: UUID?
    private var activeSessionExcludesMuse: Bool {
        get { activeMuseExportExcluded == true }
        set { activeMuseExportExcluded = newValue ? true : nil }
    }
    var checkpoint = Date.distantPast
    /// Per-category visual overrides, keyed by lowercased category name. Values keep the
    /// original bare-SF-Symbol format and may also carry a colour palette index, so old
    /// sessions.json files remain compatible while icon and colour can be edited separately.
    var categoryStyles: [String: String] = [:]
    /// Distinguishes short vs long rest for the active break so menu-bar icon semantics stay
    /// stable across pause, recovery, and mid-break setting edits. Nil outside `.rest` and
    /// for pre-existing `.rest` saves (which treat nil as `.short`).
    var restKind: FocusRestKind?
    /// Process-local source version used by FocusStore; intentionally not a CodingKey.
    var storageSnapshot: FocusStore.Snapshot?
    static let currentSchemaVersion = 2
    var schemaVersion: Int = FocusState.currentSchemaVersion
    /// Monotonically incremented whenever local tasks, projects, records, or reflections change.
    var localStateRevision: Int = 0
    var appliedSnapshotVersions: [String: Int] = [:]
    var appliedRequestLedger: [String: AppliedRequestRecord] = [:]
    var reflections: [FocusReflection] = []
    var timingMode: FocusTimingMode = .fixed
    // Keep the completed base on disk until a continuation replaces it in place.
    private(set) var roundRecordID: UUID?
    var roundRecord: FocusRecord? {
        guard let id = roundRecordID else { return nil }
        return records.first { $0.id == id }
    }
    private enum LegacyKeys: String, CodingKey { case reachedTarget }

    private enum CodingKeys: String, CodingKey {
        case phase, paused, name, startedAt, segmentStart, deadline, remaining, planned,
             segments, rounds, records, todos, projects, activeTodoID, seriesTodoID, currentTodoID,
             draftTags, activeTags, checkpoint, categoryStyles, restKind,
             schemaVersion, localStateRevision, appliedSnapshotVersions, appliedRequestLedger,
             reflections, timingMode, roundRecordID, activeAssistantFocusID
        case activeMuseExportExcluded = "activeSessionExcludesMuse"
    }

    /// Declaring any init suppresses the implicit memberwise one, and every property has
    /// a default, so this restores the `FocusState()` callers rely on.
    init() {}

    /// Hand-written so `categoryStyles` and V1.7 fields can be optional on decode. A synthesized
    /// decoder would fail on pre-existing sessions.json, blocking all timing.
    init(from decoder: Decoder) throws {
        let v = try decoder.container(keyedBy: CodingKeys.self)
        phase = try v.decode(FocusPhase.self, forKey: .phase)
        paused = try v.decode(Bool.self, forKey: .paused)
        name = try v.decode(String.self, forKey: .name)
        startedAt = try v.decodeIfPresent(Date.self, forKey: .startedAt)
        segmentStart = try v.decodeIfPresent(Date.self, forKey: .segmentStart)
        deadline = try v.decodeIfPresent(Date.self, forKey: .deadline)
        remaining = try v.decode(TimeInterval.self, forKey: .remaining)
        planned = try v.decode(TimeInterval.self, forKey: .planned)
        segments = try v.decode([FocusSegment].self, forKey: .segments)
        rounds = try v.decode(Int.self, forKey: .rounds)
        records = try v.decode([FocusRecord].self, forKey: .records)
        todos = try v.decodeIfPresent([FocusTodo].self, forKey: .todos) ?? []
        projects = try v.decodeIfPresent([FocusProject].self, forKey: .projects) ?? []
        activeTodoID = try v.decodeIfPresent(UUID.self, forKey: .activeTodoID)
        seriesTodoID = try v.decodeIfPresent(UUID.self, forKey: .seriesTodoID)
        // Compatibility for states written before seriesTodoID existed. A live work can
        // reuse its active link; finished/rest states can reuse the newest record's link.
        if seriesTodoID == nil {
            if phase == .work {
                seriesTodoID = activeTodoID
            } else if phase == .workFinished || phase == .rest || phase == .restFinished {
                seriesTodoID = records.first?.todoID
            }
        }
        currentTodoID = try v.decodeIfPresent(UUID.self, forKey: .currentTodoID)
        draftTags = FocusRecord.normalizedTags(try v.decodeIfPresent([String].self, forKey: .draftTags) ?? [])
        activeTags = FocusRecord.normalizedTags(try v.decodeIfPresent([String].self, forKey: .activeTags) ?? [])
        let savedMuseExclusion = try v.decodeIfPresent(Bool.self, forKey: .activeMuseExportExcluded)
        let linkedManualSource = activeTodoID.flatMap { id in todos.first { $0.id == id } }?.source.isManualAssistantOnly
        activeAssistantFocusID = try v.decodeIfPresent(UUID.self, forKey: .activeAssistantFocusID)
        activeMuseExportExcluded = savedMuseExclusion == true || linkedManualSource == true || activeAssistantFocusID != nil ? true : nil
        checkpoint = try v.decode(Date.self, forKey: .checkpoint)
        categoryStyles = try v.decodeIfPresent([String: String].self, forKey: .categoryStyles) ?? [:]
        restKind = try v.decodeIfPresent(FocusRestKind.self, forKey: .restKind)
        let decodedSchema = try v.decodeIfPresent(Int.self, forKey: .schemaVersion)
        let resolvedSchema = decodedSchema ?? 1
        if resolvedSchema < FocusState.currentSchemaVersion,
           let tracker = decoder.userInfo[.legacyDecodeTracker] as? LegacyDecodeTracker {
            tracker.sawPreV17Schema = true
        }
        schemaVersion = max(resolvedSchema, FocusState.currentSchemaVersion)
        localStateRevision = try v.decodeIfPresent(Int.self, forKey: .localStateRevision) ?? 0
        appliedSnapshotVersions = try v.decodeIfPresent([String: Int].self, forKey: .appliedSnapshotVersions) ?? [:]
        appliedRequestLedger = try v.decodeIfPresent([String: AppliedRequestRecord].self, forKey: .appliedRequestLedger) ?? [:]
        reflections = try v.decodeIfPresent([FocusReflection].self, forKey: .reflections) ?? []
        roundRecordID = try v.decodeIfPresent(UUID.self, forKey: .roundRecordID)
        let mode = try v.decodeIfPresent(String.self, forKey: .timingMode)
        // An extension can replace a saved record. Refuse a stale or mismatched
        // link before recovery has a chance to save to that identity.
        if roundRecordID != nil {
            guard mode == FocusTimingMode.fixed.rawValue, activeAssistantFocusID == nil,
                  let base = roundRecord, base.source == .liveTimer, base.completed,
                  base.startedAt != nil, base.endedAt != nil, let original = base.plannedSeconds,
                  (phase == .workFinished && planned == original) ||
                  (phase == .work && startedAt == base.startedAt && planned > original &&
                   segments.starts(with: base.segments)) else {
                throw DecodingError.dataCorruptedError(forKey: .roundRecordID, in: v,
                                                       debugDescription: "Invalid countdown continuation")
            }
        }
        if mode == "gentle" {
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
            if phase == .work, try legacy.decodeIfPresent(Bool.self, forKey: .reachedTarget) == true {
                // Preserve earned overtime without crediting any time offline.
                finishOpenWork(at: checkpoint)
            }
        } else {
            timingMode = try v.decodeIfPresent(FocusTimingMode.self, forKey: .timingMode) ?? .fixed
        }
    }

    /// Every tag the user has ever typed: records, task tags and the free-focus draft.
    /// Offered by the start-time tag picker so a tag is reusable before any record has it.
    var knownTags: [String] {
        FocusRecord.normalizedTags(records.flatMap(\.tags) + todos.flatMap(\.tags) + projects.flatMap(\.tags) + draftTags)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func isProjectCompleted(_ projectID: UUID?) -> Bool {
        guard let projectID else { return false }
        return project(for: projectID)?.isCompleted ?? false
    }

    func validTodo(for id: UUID?) -> FocusTodo? {
        guard let id else { return nil }
        return todos.first { $0.id == id && !$0.isCompleted && !$0.isArchivedBySync && !isProjectCompleted($0.projectID) }
    }

    func matchesTodoName(_ rawName: String, todo: FocusTodo) -> Bool {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        return FocusRecord.sameTag(trimmed, displayName(for: todo)) || FocusRecord.sameTag(trimmed, todo.title)
    }

    /// The selected task, if it still exists, is unfinished, and its parent project is active.
    var currentTodo: FocusTodo? {
        validTodo(for: currentTodoID)
    }

    var allTags: [String] {
        FocusRecord.normalizedTags(records.flatMap(\.tags)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Categories that ACTUALLY serve as some record's primary tag — the "已有主分类"
    /// menu. Distinct from `allTags` by design: an ordinary secondary tag must not show
    /// up as a category choice unless a record really counts towards it (the editor's
    /// two menus keep the two meanings apart). Records with no tags contribute nothing:
    /// "未分类" is the display form of an empty tag list, never a selectable category
    /// (rejected design, see HANDOFF). Dedupe and spelling reuse `normalizedTags`; the
    /// sort matches `allTags`. Derived, not stored — no Codable or migration change.
    /// (Contract completed locally 2026-09-30: the external AI's Drive-side State.swift
    /// never arrived; View/MainWindow referenced this, so the derivation is reconstructed
    /// from their described intent and call sites. If their file syncs in later, diff it.)
    var allCategories: [String] {
        FocusRecord.normalizedTags(records.compactMap { $0.tags.first })
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func filteredRecords(tag: String?) -> [FocusRecord] {
        guard let tag = tag else { return records }
        return records.filter { $0.hasTag(tag) }
    }

    var pendingTodos: [FocusTodo] {
        todos.filter { !$0.isCompleted && !$0.isArchivedBySync && !isProjectCompleted($0.projectID) }
    }

    func focusSeconds(forTodo id: UUID) -> TimeInterval {
        records.filter { $0.todoID == id }.reduce(0) { $0 + $1.seconds }
    }

    @discardableResult
    mutating func addTodo(title: String, tags: [String] = [], projectID: UUID? = nil, at now: Date) -> UUID? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var resolvedTags = tags
        if let pid = projectID, let proj = project(for: pid) {
            if resolvedTags.isEmpty {
                resolvedTags = proj.tags
            } else {
                resolvedTags = FocusRecord.normalizedTags(proj.tags + resolvedTags)
            }
        }
        let todo = FocusTodo(title: trimmed, createdAt: now, tags: resolvedTags, projectID: projectID)
        todos.append(todo)
        localStateRevision += 1
        return todo.id
    }

    mutating func renameTodo(id: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = todos.firstIndex(where: { $0.id == id }) else { return }
        todos[index].title = trimmed
        localStateRevision += 1
    }

    mutating func toggleTodo(id: UUID, at now: Date) {
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return }
        todos[index].isCompleted.toggle()
        todos[index].completedAt = todos[index].isCompleted ? now : nil
        scheduleSuccessor(for: index, at: now, calendar: .current)
        // Completing a task means the NEXT round should not keep inheriting it. Preserve
        // activeTodoID so a currently running focus still records the task it started from.
        if todos[index].isCompleted, seriesTodoID == id { seriesTodoID = nil }
        if todos[index].isCompleted, currentTodoID == id { currentTodoID = nil }
        localStateRevision += 1
    }

    mutating func deleteTodo(id: UUID) {
        let prevCount = todos.count
        todos.removeAll { $0.id == id }
        if activeTodoID == id { activeTodoID = nil }
        if seriesTodoID == id { seriesTodoID = nil }
        if currentTodoID == id { currentTodoID = nil }
        if todos.count != prevCount { localStateRevision += 1 }
    }

    mutating func setTodoTags(id: UUID, tags: [String]) {
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return }
        todos[index].tags = FocusRecord.normalizedTags(tags)
        localStateRevision += 1
    }

    mutating func setDraftTags(_ tags: [String]) {
        draftTags = FocusRecord.normalizedTags(tags)
    }

    /// Choose the task later rounds focus on, or nil for free focus. Selecting a different
    /// task or free focus during an active set updates `seriesTodoID` too, so deleting or
    /// completing the newly picked task never falls back to an earlier task in the set.
    /// The running work keeps its own `activeTodoID`, so its record is never rewritten.
    mutating func selectCurrentTodo(_ id: UUID?) {
        if let id = id {
            guard let todo = validTodo(for: id) else { return }
            currentTodoID = todo.id
        } else {
            currentTodoID = nil
        }
        if phase != .idle {
            seriesTodoID = currentTodoID
        }
    }

    /// Reorder by identity so drag/drop remains stable even when completion state changes.
    mutating func moveTodo(id: UUID, before targetID: UUID?) {
        guard id != targetID, let source = todos.firstIndex(where: { $0.id == id }) else { return }
        let item = todos.remove(at: source)
        guard let targetID = targetID,
              let target = todos.firstIndex(where: { $0.id == targetID }) else {
            todos.append(item)
            localStateRevision += 1
            return
        }
        todos.insert(item, at: target)
        localStateRevision += 1
    }

    /// Moves a todo across project boundaries (or into loose todos) and updates order.
    mutating func relocateTodo(id: UUID, toProject projectID: UUID?, before targetID: UUID? = nil) {
        guard let sourceIndex = todos.firstIndex(where: { $0.id == id }) else { return }
        if let projectID, project(for: projectID) == nil { return }
        if todos[sourceIndex].projectID != projectID {
            setTodoProject(todoID: id, projectID: projectID)
        }
        if targetID != id {
            moveTodo(id: id, before: targetID)
        }
    }

    /// Removes completed loose todos while preserving active todos and project subtasks.
    mutating func clearCompletedLooseTodos() {
        let removedIDs = Set(todos.filter { $0.projectID == nil && $0.isCompleted }.map(\.id))
        guard !removedIDs.isEmpty else { return }
        todos.removeAll { removedIDs.contains($0.id) }
        if let id = activeTodoID, removedIDs.contains(id) { activeTodoID = nil }
        if let id = seriesTodoID, removedIDs.contains(id) { seriesTodoID = nil }
        if let id = currentTodoID, removedIDs.contains(id) { currentTodoID = nil }
        localStateRevision += 1
    }

    @discardableResult
    mutating func addProject(name: String, tags: [String] = [], color: String? = nil, at now: Date) -> UUID? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let project = FocusProject(name: trimmed, tags: tags, color: color, createdAt: now)
        projects.append(project)
        localStateRevision += 1
        return project.id
    }

    mutating func renameProject(id: UUID, name: String) {
        updateProject(id: id, name: name)
    }

    mutating func updateProject(id: UUID, name: String, tags: [String]? = nil, color: String? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = projects.firstIndex(where: { $0.id == id }) else { return }
        projects[index].name = trimmed
        if let tags = tags {
            projects[index].tags = FocusRecord.normalizedTags(tags)
        }
        if let color = color {
            projects[index].color = color
        }
        localStateRevision += 1
    }

    mutating func deleteProject(id: UUID) {
        let prevCount = projects.count
        projects.removeAll { $0.id == id }
        // Keep tasks safe by detaching them into loose tasks rather than deleting
        for index in todos.indices where todos[index].projectID == id {
            todos[index].projectID = nil
        }
        if projects.count != prevCount { localStateRevision += 1 }
    }

    private mutating func clearSelection(forProject projectID: UUID) {
        if let curID = currentTodoID, todos.first(where: { $0.id == curID })?.projectID == projectID {
            currentTodoID = nil
        }
        if let serID = seriesTodoID, todos.first(where: { $0.id == serID })?.projectID == projectID {
            seriesTodoID = nil
        }
    }

    /// Completes or reopens a project without mutating its subtasks' own completion state,
    /// so reopening restores the exact previous subtask checklist.
    mutating func toggleProjectCompleted(id: UUID, at now: Date) {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { return }
        projects[index].isCompleted.toggle()
        projects[index].completedAt = projects[index].isCompleted ? now : nil
        if projects[index].isCompleted {
            clearSelection(forProject: id)
        }
        localStateRevision += 1
    }

    mutating func toggleProjectArchived(id: UUID) {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { return }
        projects[index].isCompleted.toggle()
        if !projects[index].isCompleted {
            projects[index].completedAt = nil
        } else {
            clearSelection(forProject: id)
        }
        localStateRevision += 1
    }

    mutating func setTodoProject(todoID: UUID, projectID: UUID?) {
        guard let index = todos.firstIndex(where: { $0.id == todoID }) else { return }
        if let projectID = projectID {
            guard let proj = project(for: projectID) else { return }
            todos[index].projectID = projectID
            if todos[index].tags.isEmpty && !proj.tags.isEmpty {
                todos[index].tags = proj.tags
            }
        } else {
            todos[index].projectID = nil
        }
        localStateRevision += 1
    }

    func project(for id: UUID?) -> FocusProject? {
        guard let id = id else { return nil }
        return projects.first { $0.id == id }
    }

    func focusSeconds(forProject id: UUID) -> TimeInterval {
        records.reduce(0) { sum, record in
            // A saved project is the record's historical ownership, and a record without
            // one was free or project-less work at the time. Falling back to the linked
            // task's *current* project would retroactively move old sessions into a
            // project the task only joined later, so attribution is strict here.
            sum + (record.projectID == id ? record.seconds : 0)
        }
    }

    func displayName(for todo: FocusTodo) -> String {
        guard let project = project(for: todo.projectID) else { return todo.title }
        return "[\(project.name)] · \(todo.title)"
    }

    /// `categoryStyles` defaults to nil so callers that only rename or retag leave the
    /// icon overrides untouched.
    ///
    /// `expected` is the record snapshot the editor loaded when it opened. When present,
    /// a mismatch in name or tags against the stored record means another surface saved
    /// this record in the meantime, and this draft would silently revert it (a lost
    /// update) — refuse the write instead. Style-only edits never trip it: overrides live
    /// in `categoryStyles`, and P13's key-level delta merge already makes them concurrent
    /// safe without touching these two fields.
    func canonicalizedTags(_ tags: [String]) -> [String] {
        let known = allTags
        return FocusRecord.normalizedTags(tags).map { tag in
            known.first { FocusRecord.sameTag($0, tag) } ?? tag
        }
    }

    mutating func editRecord(id: UUID, name: String, tags: [String],
                             styleChanges: [String: String?]? = nil,
                             expected: FocusRecord? = nil,
                             at updatedAt: Date? = nil) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard phase != .work || roundRecordID != id else { throw RecordEditError.extending }
        guard !trimmed.isEmpty else { throw RecordEditError.emptyName }
        guard let index = records.firstIndex(where: { $0.id == id }) else { throw RecordEditError.missingRecord }
        if let expected = expected {
            let current = records[index]
            guard current.name == expected.name, current.tags == expected.tags else {
                throw RecordEditError.concurrentEdit
            }
        }
        let canonicalTags = canonicalizedTags(tags)
        let recordFieldsChanged = (records[index].name != trimmed) || (records[index].tags != canonicalTags)
        records[index].name = trimmed
        records[index].tags = canonicalTags
        if let updatedAt, recordFieldsChanged {
            // Preserve createdAt & occurredDayKey; only record edit wall time when record fields change.
            records[index].updatedAt = updatedAt
        }
        // Merge only the keys this edit touched, so two editors holding separate drafts
        // cannot wipe each other's saved overrides (P13). Keys are re-spelled to the
        // canonical tag before storage, because caseInsensitiveCompare and lowercased()
        // disagree on Unicode pairs such as Straße/STRASSE (P12). Removal matches every
        // alias of the touched identity first: a reset spelled differently from the
        // stored key (old builds wrote one, the new spelling reads another) used to leave
        // the old override resolving, so 恢复全部自动 silently did nothing.
        if let styleChanges = styleChanges {
            let canonicalKeys = styleChanges.keys.map { key in
                canonicalTags.first { FocusRecord.sameTag($0, key) } ?? key
            }
            categoryStyles = categoryStyles.filter { existing in
                !canonicalKeys.contains { FocusRecord.sameTag($0, existing.key) }
            }
            for (key, value) in styleChanges {
                guard let value = value else { continue }
                let canonical = canonicalTags.first { FocusRecord.sameTag($0, key) } ?? key
                categoryStyles[FocusRecord.styleStorageKey(for: canonical)] = value
            }
        }
        localStateRevision += 1
    }

    /// Whether an active category filter still matches anything. The overview filters by
    /// the primary tag (the statistics category) while history and the popover filter by
    /// any tag, so the test differs per surface. It lives here, not inside the SwiftUI
    /// view, so both semantics are testable — a stale-filter bug there is invisible to
    /// the whole domain suite otherwise.
    func categoryFilterStillMatches(_ category: String, primaryOnly: Bool) -> Bool {
        if primaryOnly {
            return records.contains { FocusRecord.sameTag($0.category, category) }
        }
        return records.contains { $0.hasTag(category) }
    }

    /// Resolve the raw style payload for a category: exact lowercased key first, then a
    /// case-insensitive scan. The scan is the alias fallback that keeps an override
    /// written from a draft spelling reachable after the tag is canonicalized on save.
    private static func styleValue(in styles: [String: String], forCategory category: String) -> String? {
        let key = category.lowercased()
        if let exact = styles[key] { return exact }
        return styles.first { FocusRecord.sameTag($0.key, key) }?.value
    }

    /// `categoryStyles` originally stored a bare SF Symbol name (for example `star`).
    /// Newer values may also carry a colour palette index as `symbol|index`; `@auto`
    /// means keep the automatic symbol while overriding only the colour. Keeping the
    /// legacy bare-symbol form avoids a migration and preserves existing sessions.json.
    static func styleSymbol(in styles: [String: String], forCategory category: String) -> String? {
        guard let raw = styleValue(in: styles, forCategory: category) else { return nil }
        let parts = raw.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return raw }
        return parts[0] == "@auto" ? nil : String(parts[0])
    }

    static func styleColorIndex(in styles: [String: String], forCategory category: String) -> Int? {
        guard let raw = styleValue(in: styles, forCategory: category) else { return nil }
        let parts = raw.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let index = Int(parts[1]), index >= 0 else { return nil }
        return index
    }

    /// Compose the compact, backwards-compatible payload used by `categoryStyles`.
    /// Symbol-only overrides keep the old exact representation so existing tests and
    /// saved data remain stable; a colour-only override uses the `@auto` sentinel.
    static func composedStyle(symbol: String?, colorIndex: Int?) -> String? {
        if let symbol = symbol, let colorIndex = colorIndex { return "\(symbol)|\(colorIndex)" }
        if let symbol = symbol { return symbol }
        if let colorIndex = colorIndex { return "@auto|\(colorIndex)" }
        return nil
    }

    static func hasStyleOverride(in styles: [String: String], forCategory category: String) -> Bool {
        styleValue(in: styles, forCategory: category) != nil
    }

    /// Deletes by UUID only — never by index or name, both of which shift as the list
    /// changes. Touches `records` and nothing else, so the running timer, pause state,
    /// round count and rest schedule are untouched by construction rather than by
    /// remembering to restore them.
    mutating func deleteRecord(id: UUID) throws {
        guard phase != .work || roundRecordID != id else { throw RecordEditError.extending }
        if roundRecordID == id { roundRecordID = nil }
        guard let index = records.firstIndex(where: { $0.id == id }) else { throw RecordEditError.missingRecord }
        records.remove(at: index)
        localStateRevision += 1
    }

    var isTiming: Bool { phase == .work || phase == .rest }
    var needsAttention: Bool { phase == .workFinished || phase == .restFinished }
    func timeLeft(at now: Date) -> TimeInterval {
        max(0, min(planned, remaining, deadline?.timeIntervalSince(now) ?? remaining))
    }

    func elapsedWorkSeconds(at now: Date) -> TimeInterval {
        let closed = segments.reduce(0) { $0 + $1.seconds }
        guard phase == .work, !paused, let segStart = segmentStart else { return closed }
        let effectiveEnd = (timingMode == .fixed) ? min(now, deadline ?? now) : now
        return closed + max(0, effectiveEnd.timeIntervalSince(segStart))
    }

    // The stop sheet gains a shortcut after one active minute. The direct
    // checkmark remains available for deliberately saving a shorter session.
    func offersEarlyFinish(at now: Date) -> Bool {
        phase == .work && elapsedWorkSeconds(at: now) >= 60
    }

    mutating func retargetWork(_ id: UUID?) {
        guard phase == .work, activeAssistantFocusID == nil else { return }
        let todo = validTodo(for: id)
        guard id == nil || todo != nil else { return }
        selectCurrentTodo(id)
        activeTodoID = id
        name = todo.map { displayName(for: $0) } ?? "未命名专注"
        var tags = todo?.tags ?? []
        if tags.isEmpty, let pid = todo?.projectID { tags = project(for: pid)?.tags ?? [] }
        activeTags = canonicalizedTags(tags)
        if todo?.source.isManualAssistantOnly == true { activeSessionExcludesMuse = true }
    }

    // Only explicit continuation of an uninterrupted countdown credits the overrun.
    func extensionTarget(at now: Date, continuous: Bool) -> TimeInterval? {
        guard phase == .workFinished, let base = roundRecord, let end = base.endedAt,
              base.completed, let original = base.plannedSeconds, now >= end else { return nil }
        let elapsed = base.seconds + (continuous ? now.timeIntervalSince(end) : 0)
        let next = (floor(max(original, elapsed) / 300) + 1) * 300
        return next <= Double(FocusRuler.maximum * 60) ? next : nil
    }

    mutating func extendRound(at now: Date, continuous: Bool) {
        guard let target = extensionTarget(at: now, continuous: continuous),
              let base = roundRecord, let end = base.endedAt else { return }
        phase = .work
        name = base.name
        activeTodoID = base.todoID
        activeTags = base.tags
        activeSessionExcludesMuse = base.excludeFromMuseExport
        startedAt = base.startedAt
        segments = base.segments
        begin(seconds: target - base.seconds, at: continuous ? end : now)
        planned = target
        checkpoint = now
    }

    private mutating func undoExtension(_ base: FocusRecord, at now: Date) {
        phase = .workFinished
        name = base.name
        planned = base.plannedSeconds ?? base.seconds
        paused = false
        remaining = 0
        deadline = nil
        startedAt = nil
        segments = []
        segmentStart = nil
        activeTodoID = nil
        activeTags = []
        activeSessionExcludesMuse = false
        checkpoint = now
    }

    /// `tags == nil` means "use the linked task's tags". Free focus passes its draft tags
    /// explicitly. Spelling is canonicalized against existing record tags, matching
    /// editRecord, so starting with 「学习」 never forks a second 「学习」 category.
    mutating func startWork(name: String, seconds: TimeInterval, todoID: UUID? = nil,
                            tags: [String]? = nil, timingMode: FocusTimingMode = .fixed,
                            assistantFocusID: UUID? = nil, at now: Date) {
        guard phase == .idle || phase == .restFinished else { return }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = trimmedName.isEmpty ? "未命名专注" : trimmedName
        // An explicit task selection wins. Otherwise continuation only follows a still-valid
        // active series or sticky current task when the name is not empty or manually changed.
        let resolvedTodoID: UUID?
        if assistantFocusID != nil {
            resolvedTodoID = nil
        } else if let explicitID = todoID {
            resolvedTodoID = validTodo(for: explicitID)?.id
        } else if !trimmedName.isEmpty,
                  let fallback = validTodo(for: phase == .restFinished ? (seriesTodoID ?? currentTodoID) : currentTodoID),
                  matchesTodoName(trimmedName, todo: fallback) {
            resolvedTodoID = fallback.id
        } else {
            resolvedTodoID = nil
        }
        activeTodoID = resolvedTodoID
        seriesTodoID = resolvedTodoID
        let todo = resolvedTodoID.flatMap { id in todos.first { $0.id == id } }
        var todoTags = todo?.tags ?? []
        if todoTags.isEmpty, let pid = todo?.projectID, let proj = project(for: pid) {
            todoTags = proj.tags
        }
        activeTags = canonicalizedTags(tags ?? todoTags)
        activeAssistantFocusID = assistantFocusID
        activeSessionExcludesMuse = assistantFocusID != nil || todo?.source.isManualAssistantOnly == true
        phase = .work
        self.timingMode = timingMode
        roundRecordID = nil
        restKind = nil
        startedAt = now
        segments = []
        begin(seconds: seconds, at: now)
        if timingMode == .countUp {
            planned = 0
            remaining = 0
            deadline = nil
        }
    }

    // Adjust this round only. Neither the active segment nor saved seconds move.
    func canAdjustWork(byMinutes minutes: Int, at now: Date) -> Bool {
        guard phase == .work, timingMode != .countUp,
              activeAssistantFocusID == nil, minutes == 5 || minutes == -5 else { return false }
        let delta = Double(minutes * 60)
        let left = timeLeft(at: now)
        if minutes < 0, let base = roundRecord, planned + delta <= (base.plannedSeconds ?? 0) { return left > 0 }
        // Extended rounds from the task card can still be shortened above three hours.
        let maximum = planned > 10800 ? Double(FocusRuler.maximum * 60) : 10800
        return left > 0 && left + delta > 0 && (60...maximum).contains(planned + delta)
    }

    mutating func adjustWork(byMinutes minutes: Int, at now: Date) {
        guard phase == .work, activeAssistantFocusID == nil else { return }
        tick(at: now)
        guard canAdjustWork(byMinutes: minutes, at: now) else { return }
        let delta = Double(minutes * 60)
        if minutes < 0, let base = roundRecord, planned + delta <= (base.plannedSeconds ?? 0) {
            undoExtension(base, at: now)
            return
        }
        remaining = timeLeft(at: now) + delta
        planned += delta
        if !paused { deadline = now.addingTimeInterval(remaining) }
        checkpoint = now
    }

    mutating func finishCountUp(at now: Date) {
        guard phase == .work, timingMode == .countUp, elapsedWorkSeconds(at: now) > 0 else { return }
        finishOpenWork(at: now)
    }

    private mutating func finishOpenWork(at now: Date) {
        closeSegment(at: now)
        addRecord(completed: true, at: now)
        rounds += 1
        phase = .workFinished
        timingMode = .fixed
        roundRecordID = nil
        remaining = 0
        deadline = nil
        paused = false
        checkpoint = now
    }

    mutating func takeBreak(seconds: TimeInterval, at now: Date) {
        guard phase == .idle else { return }
        phase = .rest
        timingMode = .fixed
        roundRecordID = nil
        restKind = .short
        begin(seconds: min(3600, max(60, seconds)), at: now)
    }

    func canAdjustBreak(byMinutes minutes: Int, at now: Date) -> Bool {
        let delta = Double(minutes) * 60
        return phase == .rest && (60...3600).contains(planned + delta)
            && timeLeft(at: now) > 0 && timeLeft(at: now) + delta > 0
    }

    mutating func adjustBreak(byMinutes minutes: Int, at now: Date) {
        guard phase == .rest else { return }
        tick(at: now)
        guard canAdjustBreak(byMinutes: minutes, at: now) else { return }
        let delta = Double(minutes) * 60
        remaining = timeLeft(at: now) + delta
        planned += delta
        if !paused { deadline = now.addingTimeInterval(remaining) }
        checkpoint = now
    }

    mutating func startRest(seconds: TimeInterval, kind: FocusRestKind = .short, at now: Date) {
        guard phase == .workFinished else { return }
        phase = .rest
        timingMode = .fixed
        roundRecordID = nil
        restKind = kind
        begin(seconds: seconds, at: now)
    }

    /// Only the unchanged local completion that opened this break may be resumed.
    /// A missing snapshot (including relaunch) falls back to the next-round screen.
    mutating func returnFromBreak(to origin: FocusRecord?, at now: Date) {
        guard phase == .rest else { return }
        skipRest(at: now)
        guard let origin, origin.completed, origin.source == .liveTimer,
              origin.plannedSeconds != nil, origin.startedAt != nil, origin.endedAt != nil,
              records.contains(origin) else { return }
        roundRecordID = origin.id
        undoExtension(origin, at: now)
    }

    /// Skip (the rest of) a break without ending the set: rounds, the carried task and
    /// the long-rest schedule all survive. Lands in `.restFinished`, the same
    /// 「准备下一轮」 state a naturally finished rest reaches, so the next round still
    /// waits for an explicit start. Rest time is never focus time, so nothing is recorded.
    mutating func skipRest(at now: Date) {
        guard phase == .rest || phase == .workFinished else { return }
        phase = .restFinished
        timingMode = .fixed
        roundRecordID = nil
        restKind = nil
        deadline = nil
        segmentStart = nil
        remaining = 0
        paused = false
        checkpoint = now
    }

    private mutating func begin(seconds: TimeInterval, at now: Date) {
        planned = max(1, seconds)
        remaining = planned
        deadline = now.addingTimeInterval(planned)
        segmentStart = phase == .work ? now : nil
        paused = false
        checkpoint = now
    }

    mutating func tick(at now: Date) {
        guard isTiming, !paused, let end = deadline, now >= end else { return }
        if phase == .work {
            closeSegment(at: end)
            let extending = roundRecordID != nil
            addRecord(completed: true, at: end)
            if !extending { rounds += 1 }
            phase = .workFinished
            timingMode = .fixed
        } else {
            phase = .restFinished
            restKind = nil
        }
        remaining = 0
        deadline = nil
        paused = false
    }

    mutating func pause(at now: Date) {
        tick(at: now)
        guard isTiming, !paused else { return }
        remaining = timeLeft(at: now)
        closeSegment(at: now)
        deadline = nil
        paused = true
    }

    mutating func resume(at now: Date) {
        guard isTiming, paused else { return }
        if phase == .work && timingMode == .countUp {
            deadline = nil
            remaining = 0
            segmentStart = now
        } else {
            deadline = now.addingTimeInterval(remaining)
            if phase == .work { segmentStart = now }
        }
        paused = false
    }

    mutating func stop(at now: Date) {
        tick(at: now)
        if phase == .work {
            closeSegment(at: now)
            addRecord(completed: roundRecordID != nil, at: now)
        }
        phase = .idle
        timingMode = .fixed
        roundRecordID = nil
        restKind = nil
        deadline = nil
        segmentStart = nil
        remaining = 0
        paused = false
        activeTodoID = nil
        seriesTodoID = nil
        activeTags = []
        activeSessionExcludesMuse = false
        activeAssistantFocusID = nil
        rounds = 0
    }

    /// Aborts the running focus without keeping anything. Unlike stop, no record is
    /// written and `rounds` survives: an abandoned session was never a completed round,
    /// so the rest schedule stays untouched. Paused work is included — `paused` is only
    /// a flag, `phase` stays `.work`.
    mutating func cancel(at now: Date) {
        guard phase == .work else { return }
        phase = .idle
        timingMode = .fixed
        roundRecordID = nil
        restKind = nil
        startedAt = nil
        segments = []
        activeTodoID = nil
        seriesTodoID = nil
        activeTags = []
        activeSessionExcludesMuse = false
        activeAssistantFocusID = nil
        deadline = nil
        segmentStart = nil
        remaining = 0
        paused = false
        checkpoint = now
    }

    /// Never count time while the application was not running as focused work.
    mutating func recover() {
        if isTiming && !paused { pause(at: checkpoint) }
    }

    private mutating func closeSegment(at now: Date) {
        guard let start = segmentStart else { return }
        let end = max(start, min(now, deadline ?? now))
        if end > start { segments.append(FocusSegment(start: start, end: end)) }
        segmentStart = nil
    }

    private mutating func addRecord(completed: Bool, at now: Date) {
        guard let start = startedAt else { return }
        let projectID = activeTodoID.flatMap { id in todos.first { $0.id == id }?.projectID }
        let base = roundRecord
        let record = FocusRecord(id: activeAssistantFocusID ?? base?.id ?? UUID(), name: name, startedAt: start, endedAt: now,
                                   plannedSeconds: timingMode == .countUp ? nil : planned, completed: completed, segments: segments,
                                   tags: activeTags, todoID: activeTodoID, projectID: projectID,
                                   createdAt: base?.createdAt ?? now, updatedAt: base?.updatedAt,
                                   source: .liveTimer, precision: .timedSegments,
                                   excludeFromMuseExport: activeSessionExcludesMuse,
                                   isEstimated: false, occurredDayKey: nil, timeZoneIdentifier: nil)
        if let base, let index = records.firstIndex(where: { $0.id == base.id }) {
            records[index] = record
        } else {
            records.insert(record, at: 0)
        }
        roundRecordID = completed && timingMode == .fixed && activeAssistantFocusID == nil ? record.id : nil
        startedAt = nil
        segments = []
        activeTodoID = nil
        activeTags = []
        activeSessionExcludesMuse = false
        activeAssistantFocusID = nil
        localStateRevision += 1
    }

    // MARK: - Backfill, Overlap, Reflections & Bridge Ledger Pruning

    func overlappingTimedRecords(start: Date, end: Date) -> [FocusOverlapInfo] {
        guard end > start else { return [] }
        var result: [FocusOverlapInfo] = []
        for record in records where record.precision == .timedSegments {
            let overlap = record.segments.reduce(0.0) { sum, segment in
                sum + max(0, min(segment.end, end).timeIntervalSince(max(segment.start, start)))
            }
            if overlap > 0 {
                result.append(FocusOverlapInfo(recordID: record.id, recordName: record.name, overlapSeconds: overlap))
            }
        }
        return result
    }

    func similarDurationOnlyCandidates(occurredDayKey: String, todoID: UUID?, name: String) -> [FocusRecord] {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return records.filter { record in
            guard record.precision == .durationOnly,
                  record.resolvedOccurredDayKey() == occurredDayKey else { return false }
            if let todoID, record.todoID == todoID { return true }
            return !trimmed.isEmpty && FocusRecord.sameTag(record.name, trimmed)
        }
    }

    @discardableResult
    mutating func addDurationOnlyBackfill(
        id: UUID = UUID(),
        name: String,
        occurredDayKey: String,
        timeZoneIdentifier: String,
        minutes: Int,
        tags: [String]? = nil,
        todoID: UUID? = nil,
        projectID: UUID? = nil,
        source: FocusRecordSource = .manualLocal,
        isEstimated: Bool = true,
        completed: Bool = false,
        at now: Date
    ) throws -> FocusRecord {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw BackfillError.emptyName }
        guard FocusRecord.parseDayKey(occurredDayKey) != nil else { throw BackfillError.invalidDayKey }
        guard (1...600).contains(minutes) else { throw BackfillError.invalidDuration }
        let linkedTodo = todoID.flatMap { tid in todos.first { $0.id == tid } }
        let resolvedProjectID = projectID ?? linkedTodo?.projectID
        let rawTags = tags ?? linkedTodo?.tags ?? (resolvedProjectID.flatMap { project(for: $0)?.tags } ?? [])
        let record = FocusRecord(
            id: id,
            name: trimmed,
            startedAt: nil,
            endedAt: nil,
            plannedSeconds: nil,
            completed: completed,
            segments: [],
            tags: canonicalizedTags(rawTags),
            todoID: linkedTodo?.id ?? todoID,
            projectID: resolvedProjectID,
            createdAt: now,
            updatedAt: nil,
            recordedSeconds: TimeInterval(minutes * 60),
            source: source,
            precision: .durationOnly,
            excludeFromMuseExport: linkedTodo?.source.isManualAssistantOnly == true,
            isEstimated: isEstimated,
            occurredDayKey: occurredDayKey,
            timeZoneIdentifier: timeZoneIdentifier
        )
        records.insert(record, at: 0)
        localStateRevision += 1
        return record
    }

    @discardableResult
    mutating func addTimedBackfill(
        id: UUID = UUID(),
        name: String,
        startedAt: Date,
        endedAt: Date,
        tags: [String]? = nil,
        todoID: UUID? = nil,
        projectID: UUID? = nil,
        source: FocusRecordSource = .manualLocal,
        isEstimated: Bool = false,
        completed: Bool = false,
        timeZoneIdentifier: String? = nil,
        at now: Date
    ) throws -> FocusRecord {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw BackfillError.emptyName }
        guard endedAt > startedAt else { throw BackfillError.invalidTimeRange }
        let duration = endedAt.timeIntervalSince(startedAt)
        guard duration >= 60, duration <= 36_000 else { throw BackfillError.invalidDuration }
        let linkedTodo = todoID.flatMap { tid in todos.first { $0.id == tid } }
        let resolvedProjectID = projectID ?? linkedTodo?.projectID
        let rawTags = tags ?? linkedTodo?.tags ?? (resolvedProjectID.flatMap { project(for: $0)?.tags } ?? [])
        let record = FocusRecord(
            id: id,
            name: trimmed,
            startedAt: startedAt,
            endedAt: endedAt,
            plannedSeconds: nil,
            completed: completed,
            segments: [FocusSegment(start: startedAt, end: endedAt)],
            tags: canonicalizedTags(rawTags),
            todoID: linkedTodo?.id ?? todoID,
            projectID: resolvedProjectID,
            createdAt: now,
            updatedAt: nil,
            recordedSeconds: nil,
            source: source,
            precision: .timedSegments,
            excludeFromMuseExport: linkedTodo?.source.isManualAssistantOnly == true,
            isEstimated: isEstimated,
            occurredDayKey: nil,
            timeZoneIdentifier: timeZoneIdentifier
        )
        records.insert(record, at: 0)
        localStateRevision += 1
        return record
    }

    @discardableResult
    mutating func addReflection(
        id: UUID = UUID(),
        dayKey: String,
        todoID: UUID? = nil,
        recordID: UUID? = nil,
        takeaway: String,
        blocker: String? = nil,
        moodTag: String? = nil,
        shareWithMuse: Bool = false,
        source: FocusTaskSource = .local,
        at now: Date
    ) -> UUID? {
        guard FocusRecord.parseDayKey(dayKey) != nil else { return nil }
        let trimmed = takeaway.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let item = FocusReflection(
            id: id,
            createdAt: now,
            updatedAt: now,
            dayKey: dayKey,
            todoID: todoID,
            recordID: recordID,
            takeaway: trimmed,
            blocker: blocker,
            moodTag: moodTag,
            shareWithMuse: shareWithMuse,
            source: source
        )
        reflections.insert(item, at: 0)
        localStateRevision += 1
        return item.id
    }

    @discardableResult
    mutating func updateReflection(
        id: UUID,
        takeaway: String? = nil,
        blocker: String? = nil,
        moodTag: String? = nil,
        shareWithMuse: Bool? = nil,
        at now: Date
    ) -> Bool {
        guard let idx = reflections.firstIndex(where: { $0.id == id }) else { return false }
        if shareWithMuse == true && reflections[idx].source.isManualAssistantOnly { return false }
        if let takeaway {
            let trimmed = takeaway.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return false }
            reflections[idx].takeaway = trimmed
        }
        if let blocker {
            let trimmed = blocker.trimmingCharacters(in: .whitespacesAndNewlines)
            reflections[idx].blocker = trimmed.isEmpty ? nil : trimmed
        }
        if let moodTag {
            let trimmed = moodTag.trimmingCharacters(in: .whitespacesAndNewlines)
            reflections[idx].moodTag = trimmed.isEmpty ? nil : trimmed
        }
        if let shareWithMuse {
            reflections[idx].shareWithMuse = shareWithMuse
        }
        reflections[idx].updatedAt = now
        localStateRevision += 1
        return true
    }

    @discardableResult
    mutating func setReflectionShared(id: UUID, shared: Bool, at now: Date) -> Bool {
        updateReflection(id: id, shareWithMuse: shared, at: now)
    }

    @discardableResult
    mutating func deleteReflection(id: UUID) -> Bool {
        let prev = reflections.count
        reflections.removeAll { $0.id == id }
        guard reflections.count != prev else { return false }
        localStateRevision += 1
        return true
    }

    mutating func pruneExpiredLedgerEntries(at now: Date, retentionSeconds: TimeInterval = 45 * 24 * 3600) {
        appliedRequestLedger = appliedRequestLedger.filter { _, entry in
            now.timeIntervalSince(entry.requestCreatedAt) <= retentionSeconds
        }
    }
}

enum RecordEditError: LocalizedError {
    case emptyName, missingRecord, concurrentEdit, extending
    var errorDescription: String? {
        switch self {
        case .emptyName: return "事件名称不能为空。"
        case .missingRecord: return "这条记录已不存在，请重新打开记录列表。"
        case .extending: return "本轮专注仍在继续，请在结束后修改记录。"
        case .concurrentEdit: return "这条记录刚在另一个窗口被修改。请关闭编辑器并重新打开，以免覆盖对方的修改。"
        }
    }
}

enum AppAppearance: String, CaseIterable, Equatable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    static let defaultsKey = "appAppearance"

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    static func fromRaw(_ raw: String?) -> AppAppearance {
        guard let raw, let resolved = AppAppearance(rawValue: raw) else {
            return .system
        }
        return resolved
    }
}
