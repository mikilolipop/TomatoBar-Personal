import Foundation

enum FocusPhase: String, Codable { case idle, work, rest, workFinished, restFinished }
enum FocusRestKind: String, Codable, Equatable { case short, long }

final class LegacyDecodeTracker {
    var sawUntaggedRecord = false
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
    let startedAt: Date
    let endedAt: Date
    let plannedSeconds: TimeInterval
    let completed: Bool
    let segments: [FocusSegment]
    var tags: [String]
    /// Optional task link. Older records decode with nil, so existing history stays intact.
    let todoID: UUID?
    /// Optional parent project link. Older records decode with nil.
    let projectID: UUID?

    init(id: UUID, name: String, startedAt: Date, endedAt: Date, plannedSeconds: TimeInterval,
         completed: Bool, segments: [FocusSegment], tags: [String] = [], todoID: UUID? = nil, projectID: UUID? = nil) {
        self.id = id
        self.name = name
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.plannedSeconds = plannedSeconds
        self.completed = completed
        self.segments = segments
        self.tags = Self.normalizedTags(tags)
        self.todoID = todoID
        self.projectID = projectID
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, startedAt, endedAt, plannedSeconds, completed, segments, tags, todoID, projectID
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        startedAt = try values.decode(Date.self, forKey: .startedAt)
        endedAt = try values.decode(Date.self, forKey: .endedAt)
        plannedSeconds = try values.decode(TimeInterval.self, forKey: .plannedSeconds)
        completed = try values.decode(Bool.self, forKey: .completed)
        segments = try values.decode([FocusSegment].self, forKey: .segments)
        let decodedTags = try values.decodeIfPresent([String].self, forKey: .tags)
        if decodedTags == nil,
           let tracker = decoder.userInfo[.legacyDecodeTracker] as? LegacyDecodeTracker {
            tracker.sawUntaggedRecord = true
        }
        tags = Self.normalizedTags(decodedTags ?? [])
        todoID = try values.decodeIfPresent(UUID.self, forKey: .todoID)
        projectID = try values.decodeIfPresent(UUID.self, forKey: .projectID)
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
    var seconds: TimeInterval { segments.reduce(0) { $0 + $1.seconds } }
    func seconds(on day: Date, calendar: Calendar = .current) -> TimeInterval {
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

    init(id: UUID = UUID(), title: String, isCompleted: Bool = false,
         createdAt: Date, completedAt: Date? = nil, tags: [String] = [], projectID: UUID? = nil) {
        self.id = id
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.tags = FocusRecord.normalizedTags(tags)
        self.projectID = projectID
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, isCompleted, createdAt, completedAt, tags, projectID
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
    var checkpoint = Date.distantPast
    /// Per-category visual overrides, keyed by lowercased category name. Values keep the
    /// original bare-SF-Symbol format and may also carry a colour palette index, so old
    /// sessions.json files remain compatible while icon and colour can be edited separately.
    var categoryStyles: [String: String] = [:]
    /// Distinguishes short vs long rest for the active break so menu-bar icon semantics stay
    /// stable across pause, recovery, and mid-break setting edits. Nil outside `.rest` and
    /// for pre-existing `.rest` saves (which treat nil as `.short`).
    var restKind: FocusRestKind?

    private enum CodingKeys: String, CodingKey {
        case phase, paused, name, startedAt, segmentStart, deadline, remaining, planned,
             segments, rounds, records, todos, projects, activeTodoID, seriesTodoID, currentTodoID,
             draftTags, activeTags, checkpoint, categoryStyles, restKind
    }

    /// Declaring any init suppresses the implicit memberwise one, and every property has
    /// a default, so this restores the `FocusState()` callers rely on.
    init() {}

    /// Hand-written so `categoryStyles` can be optional on decode. A synthesized decoder
    /// would require the key and fail on every pre-existing sessions.json, which would
    /// surface as a corrupt file and block all timing.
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
        checkpoint = try v.decode(Date.self, forKey: .checkpoint)
        categoryStyles = try v.decodeIfPresent([String: String].self, forKey: .categoryStyles) ?? [:]
        restKind = try v.decodeIfPresent(FocusRestKind.self, forKey: .restKind)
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
        return todos.first { $0.id == id && !$0.isCompleted && !isProjectCompleted($0.projectID) }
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
        todos.filter { !$0.isCompleted && !isProjectCompleted($0.projectID) }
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
        return todo.id
    }

    mutating func renameTodo(id: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = todos.firstIndex(where: { $0.id == id }) else { return }
        todos[index].title = trimmed
    }

    mutating func toggleTodo(id: UUID, at now: Date) {
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return }
        todos[index].isCompleted.toggle()
        todos[index].completedAt = todos[index].isCompleted ? now : nil
        // Completing a task means the NEXT round should not keep inheriting it. Preserve
        // activeTodoID so a currently running focus still records the task it started from.
        if todos[index].isCompleted, seriesTodoID == id { seriesTodoID = nil }
        if todos[index].isCompleted, currentTodoID == id { currentTodoID = nil }
    }

    mutating func deleteTodo(id: UUID) {
        todos.removeAll { $0.id == id }
        if activeTodoID == id { activeTodoID = nil }
        if seriesTodoID == id { seriesTodoID = nil }
        if currentTodoID == id { currentTodoID = nil }
    }

    mutating func setTodoTags(id: UUID, tags: [String]) {
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return }
        todos[index].tags = FocusRecord.normalizedTags(tags)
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
            return
        }
        todos.insert(item, at: target)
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
    }

    @discardableResult
    mutating func addProject(name: String, tags: [String] = [], color: String? = nil, at now: Date) -> UUID? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let project = FocusProject(name: trimmed, tags: tags, color: color, createdAt: now)
        projects.append(project)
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
    }

    mutating func deleteProject(id: UUID) {
        projects.removeAll { $0.id == id }
        // Keep tasks safe by detaching them into loose tasks rather than deleting
        for index in todos.indices where todos[index].projectID == id {
            todos[index].projectID = nil
        }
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
    }

    mutating func toggleProjectArchived(id: UUID) {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { return }
        projects[index].isCompleted.toggle()
        if !projects[index].isCompleted {
            projects[index].completedAt = nil
        } else {
            clearSelection(forProject: id)
        }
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
    mutating func editRecord(id: UUID, name: String, tags: [String],
                             styleChanges: [String: String?]? = nil,
                             expected: FocusRecord? = nil) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw RecordEditError.emptyName }
        guard let index = records.firstIndex(where: { $0.id == id }) else { throw RecordEditError.missingRecord }
        if let expected = expected {
            let current = records[index]
            guard current.name == expected.name, current.tags == expected.tags else {
                throw RecordEditError.concurrentEdit
            }
        }
        let known = allTags
        let canonicalTags = FocusRecord.normalizedTags(tags).map { tag in
            known.first { FocusRecord.sameTag($0, tag) } ?? tag
        }
        records[index].name = trimmed
        records[index].tags = canonicalTags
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
        guard let index = records.firstIndex(where: { $0.id == id }) else { throw RecordEditError.missingRecord }
        records.remove(at: index)
    }

    var isTiming: Bool { phase == .work || phase == .rest }
    var needsAttention: Bool { phase == .workFinished || phase == .restFinished }
    func timeLeft(at now: Date) -> TimeInterval {
        max(0, deadline?.timeIntervalSince(now) ?? remaining)
    }

    /// `tags == nil` means "use the linked task's tags". Free focus passes its draft tags
    /// explicitly. Spelling is canonicalized against existing record tags, matching
    /// editRecord, so starting with 「学习」 never forks a second 「学习」 category.
    mutating func startWork(name: String, seconds: TimeInterval, todoID: UUID? = nil,
                            tags: [String]? = nil, at now: Date) {
        guard phase == .idle || phase == .restFinished else { return }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = trimmedName.isEmpty ? "未命名专注" : trimmedName
        // An explicit task selection wins. Otherwise continuation only follows a still-valid
        // active series or sticky current task when the name is not empty or manually changed.
        let resolvedTodoID: UUID?
        if let explicitID = todoID {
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
        let known = allTags
        activeTags = FocusRecord.normalizedTags(tags ?? todoTags).map { tag in
            known.first { FocusRecord.sameTag($0, tag) } ?? tag
        }
        phase = .work
        restKind = nil
        startedAt = now
        segments = []
        begin(seconds: seconds, at: now)
    }

    mutating func startRest(seconds: TimeInterval, kind: FocusRestKind = .short, at now: Date) {
        guard phase == .workFinished else { return }
        phase = .rest
        restKind = kind
        begin(seconds: seconds, at: now)
    }

    /// Skip (the rest of) a break without ending the set: rounds, the carried task and
    /// the long-rest schedule all survive. Lands in `.restFinished`, the same
    /// 「准备下一轮」 state a naturally finished rest reaches, so the next round still
    /// waits for an explicit start. Rest time is never focus time, so nothing is recorded.
    mutating func skipRest(at now: Date) {
        guard phase == .rest || phase == .workFinished else { return }
        phase = .restFinished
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
            addRecord(completed: true, at: end)
            rounds += 1
            phase = .workFinished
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
        deadline = now.addingTimeInterval(remaining)
        if phase == .work { segmentStart = now }
        paused = false
    }

    mutating func stop(at now: Date) {
        tick(at: now)
        if phase == .work {
            closeSegment(at: now)
            addRecord(completed: false, at: now)
        }
        phase = .idle
        restKind = nil
        deadline = nil
        segmentStart = nil
        remaining = 0
        paused = false
        activeTodoID = nil
        seriesTodoID = nil
        activeTags = []
        rounds = 0
    }

    /// Aborts the running focus without keeping anything. Unlike stop, no record is
    /// written and `rounds` survives: an abandoned session was never a completed round,
    /// so the rest schedule stays untouched. Paused work is included — `paused` is only
    /// a flag, `phase` stays `.work`.
    mutating func cancel(at now: Date) {
        guard phase == .work else { return }
        phase = .idle
        restKind = nil
        startedAt = nil
        segments = []
        activeTodoID = nil
        seriesTodoID = nil
        activeTags = []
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
        records.insert(FocusRecord(id: UUID(), name: name, startedAt: start, endedAt: now,
                                   plannedSeconds: planned, completed: completed, segments: segments,
                                   tags: activeTags, todoID: activeTodoID, projectID: projectID), at: 0)
        startedAt = nil
        segments = []
        activeTodoID = nil
        activeTags = []
    }
}

enum RecordEditError: LocalizedError {
    case emptyName, missingRecord, concurrentEdit
    var errorDescription: String? {
        switch self {
        case .emptyName: return "事件名称不能为空。"
        case .missingRecord: return "这条记录已不存在，请重新打开记录列表。"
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
