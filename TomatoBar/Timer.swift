import AVFoundation
import KeyboardShortcuts
import SwiftUI

struct FocusReviewStats: Equatable {
    let liveSeconds: TimeInterval
    let backfillSeconds: TimeInterval
    let hasEstimated: Bool
    let completedTodosCount: Int
    let reflections: [FocusReflection]
}

final class FocusHistory: ObservableObject {
    private(set) var activity = FocusActivity(records: [])
    @Published var records: [FocusRecord] = [] {
        didSet {
            if records != oldValue {
                activity = FocusActivity(records: records, calendar: calendarContext.calendar)
                summaries.removeAll(keepingCapacity: true)
                todayCache = nil
            }
        }
    }
    @Published private(set) var reflections: [FocusReflection] = []
    /// Coarse session state the main window's row controls gate on. The deadline itself
    /// stays out: a per-second tick must not publish to the statistics parent.
    struct Session: Equatable {
        var phase: FocusPhase = .idle
        var paused = false
        var storageError: String?
        var isTiming: Bool { phase == .work || phase == .rest }
        var needsAttention: Bool { phase == .workFinished || phase == .restFinished }
    }
    private struct Context: Equatable {
        var todos: [FocusTodo] = []
        var projects: [FocusProject] = []
        var currentTodoID: UUID?
        var draftTags: [String] = []
        var styles: [String: String] = [:]
        var reflections: [FocusReflection] = []
        var session = Session()
    }
    @Published private(set) var session = Session()
    @Published private var context = Context()
    private struct CalendarContext: Equatable {
        let day: Date
        let calendar: Calendar
        init(at date: Date, calendar: Calendar) {
            day = calendar.startOfDay(for: date)
            self.calendar = calendar
        }
    }
    @Published private var calendarContext = CalendarContext(at: Date(), calendar: .current)
    private struct SummaryKey: Hashable {
        let period: String
        let interval: DateInterval
        let category: String?
        let calendar: Calendar
    }
    private var summaries: [SummaryKey: FocusSummary] = [:]
    private(set) var summaryBuildCount = 0
    private struct TodayCache {
        let day: Date
        let calendar: Calendar
        let seconds: TimeInterval
        let count: Int
    }
    private var todayCache: TodayCache?
    private(set) var todayRecomputeCount = 0

    func update(from state: FocusState, storageError: String? = nil) {
        if records != state.records { records = state.records }
        if reflections != state.reflections { reflections = state.reflections }
        // The main window needs task/style changes, but never the ticking deadline. Phase,
        // pause and storage failure do belong here: row controls gate on them, and they
        // change on transitions, not every tick.
        let live = Session(phase: state.phase, paused: state.paused, storageError: storageError)
        if live != session { session = live }
        let next = Context(todos: state.todos, projects: state.projects,
                           currentTodoID: state.currentTodoID, draftTags: state.draftTags,
                           styles: state.categoryStyles, reflections: state.reflections, session: live)
        if context != next { context = next }
    }

    /// Returns true when the day or calendar (time zone) changed. A change drops the today
    /// cache at once, and a calendar swap also evicts summaries keyed to the old zone, so no
    /// stale entry survives a midnight rollover, clock jump or time-zone switch.
    @discardableResult
    func updateCalendar(at date: Date, calendar: Calendar = .current) -> Bool {
        let next = CalendarContext(at: date, calendar: calendar)
        guard next != calendarContext else { return false }
        if next.calendar != calendarContext.calendar {
            summaries.removeAll(keepingCapacity: true)
            activity = FocusActivity(records: records, calendar: calendar)
        }
        todayCache = nil
        calendarContext = next
        return true
    }
    /// Read-only view of the last calendar boundary the statistics parent rendered for.
    var calendarDay: Date { calendarContext.day }
    var calendarTimeZone: TimeZone { calendarContext.calendar.timeZone }
    var cachedSummaryCount: Int { summaries.count }

    func todayTotals(at date: Date, calendar: Calendar = .current) -> (seconds: TimeInterval, count: Int) {
        let day = calendar.startOfDay(for: date)
        if let cache = todayCache, cache.day == day, cache.calendar == calendar {
            return (cache.seconds, cache.count)
        }
        let totals = FocusTotals(records: records) { $0.seconds(on: day, calendar: calendar) }
        let seconds = TimeInterval(totals.reportedSeconds)
        let count = records.reduce(0) { total, record in
            let completedLiveToday = record.source == .liveTimer
                && record.completed
                && (record.endedAt.map { calendar.isDate($0, inSameDayAs: day) } ?? false)
            return total + (completedLiveToday ? 1 : 0)
        }
        todayCache = TodayCache(day: day, calendar: calendar, seconds: seconds, count: count)
        todayRecomputeCount += 1
        return (seconds, count)
    }

    func reviewStats(period: FocusPeriod, date: Date, calendar: Calendar = .current) -> FocusReviewStats {
        let interval = period.interval(containing: date, calendar: calendar)
        let totals = summary(period: period, date: date, calendar: calendar).totals
        // REQ-F1 / B5: count completed todos whose completedAt falls inside period even if archived by sync.
        let completedTodosCount = context.todos.filter { todo in
            guard todo.isCompleted, let completedAt = todo.completedAt else { return false }
            return completedAt >= interval.start && completedAt < interval.end
        }.count

        let periodReflections: [FocusReflection]
        if period == .day {
            let dayKey = FocusRecord.dayKey(for: date, calendar: calendar)
            periodReflections = reflections.filter { $0.dayKey == dayKey }
        } else {
            let startKey = FocusRecord.dayKey(for: interval.start, calendar: calendar)
            let endInclusiveKey = FocusRecord.dayKey(for: interval.end.addingTimeInterval(-1), calendar: calendar)
            periodReflections = reflections.filter { $0.dayKey >= startKey && $0.dayKey <= endInclusiveKey }
        }

        return FocusReviewStats(
            liveSeconds: TimeInterval(totals.liveSeconds),
            backfillSeconds: TimeInterval(totals.backfillSeconds),
            hasEstimated: totals.hasEstimated,
            completedTodosCount: completedTodosCount,
            reflections: periodReflections
        )
    }

    func summary(period: FocusPeriod, date: Date, category: String? = nil,
                 calendar: Calendar = .current) -> FocusSummary {
        let key = SummaryKey(period: period.rawValue, interval: period.interval(containing: date, calendar: calendar),
                             category: category.map(FocusRecord.tagIdentity), calendar: calendar)
        if let cached = summaries[key] { return cached }
        // Bound the cache by evicting old filtered summaries only. The unfiltered summary
        // is read by several panels in one body evaluation (heading, sidebar, record list)
        // while the chart reads the filtered one, so clearing the whole map on every
        // category switch forced a second full aggregation in the same render pass.
        if summaries.count >= 16 {
            summaries = summaries.filter { $0.key.category == nil }
            if summaries.count >= 16 { summaries.removeAll(keepingCapacity: true) }
        }
        let result = FocusSummary(records: records, period: period, date: date, category: category, calendar: calendar)
        summaries[key] = result
        summaryBuildCount += 1
        return result
    }
}

final class WindowActivity: ObservableObject {
    @Published var visible = false
    @Published var paused = false
}

// Synthesized locally, with no microphone, files or network. One player per
// timer so opening a second window cannot start another audio stream.
enum FocusSound: String, CaseIterable {
    case off = "关闭", white = "白噪声", brown = "棕噪声"

    func buffer() -> AVAudioPCMBuffer? {
        guard self != .off,
              let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1),
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 192000),
              let samples = pcm.floatChannelData?[0] else { return nil }
        pcm.frameLength = pcm.frameCapacity
        var seed: UInt32 = 0xD1357B
        var low: Float = 0
        let count = Int(pcm.frameLength)
        // Warm the filter with the tail's samples for a continuous loop.
        for i in 0..<count {
            seed = seed &* 1664525 &+ 1013904223
            samples[i] = Float(seed >> 8) / 8388608 - 1
        }
        if self == .brown {
            for i in -1024..<count {
                low = 0.98 * low + 0.12 * samples[(count + i) % count]
                if i >= 0 { samples[i] = min(1, max(-1, low)) }
            }
        }
        return pcm
    }
}

private final class FocusAudio {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()

    init?(_ sound: FocusSound) {
        guard let buffer = sound.buffer() else { return nil }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: buffer.format)
        node.volume = 0.065
        node.scheduleBuffer(buffer, at: nil, options: .loops)
    }

    func play() throws {
        if !engine.isRunning { try engine.start() }
        if !node.isPlaying { node.play() }
    }

    func pause() {
        node.pause()
        engine.pause()
    }

    deinit {
        node.stop()
        engine.stop()
    }
}

final class TBTimer: ObservableObject {
    let history = FocusHistory()
    let windowActivity = WindowActivity()
    @AppStorage("automaticRestAfterFocus") var automaticRest = false
    @AppStorage("showTimerInMenuBar") var showTimerInMenuBar = true
    @AppStorage("smokeBreakEasterEgg") private var smokeBreakEasterEgg = false
    @AppStorage("workIntervalLength") var workIntervalLength = 25
    @AppStorage("shortRestIntervalLength") var shortRestIntervalLength = 5
    @AppStorage("longRestIntervalLength") var longRestIntervalLength = 15
    @AppStorage("workIntervalsInSet") var workIntervalsInSet = 4
    @AppStorage("eventName") var eventName = ""
    @Published private(set) var state = FocusState()
    // During a running segment, now is the last validated instant on its wall-time
    // timeline. Calendar boundaries always use the actual wall sample.
    @Published private(set) var now: Date
    typealias ClockSample = (wall: Date, uptime: TimeInterval)
    private let clock: () -> ClockSample
    private var anchor: ClockSample?
    private(set) var pausedForClock = false
    private static let clockTolerance: TimeInterval = 2
    @Published private(set) var storageError: String? {
        didSet { if storageError != nil { syncSound() } }
    }
    @Published var quietFocus = false
    @Published private(set) var sound: FocusSound = .off
    @Published private(set) var soundFailed = false
    private var audio: FocusAudio?

    func selectSound(_ choice: FocusSound) {
        guard choice == .off || (state.phase == .work && storageError == nil) else { return }
        audio = nil
        sound = choice
        soundFailed = false
        if choice != .off {
            audio = FocusAudio(choice)
            syncSound()
        }
    }

    private func syncSound() {
        guard state.phase == .work, storageError == nil else {
            if sound != .off || soundFailed { selectSound(.off) }
            return
        }
        guard sound != .off else { return }
        if state.paused { audio?.pause(); return }
        if let audio {
            do { try audio.play(); return } catch { /* Keep the timer running silently. */ }
        }
        selectSound(.off)
        soundFailed = true
    }
    private var completionAnchor: ClockSample?
    private var repeatMinutes: Int?
    private var breakOrigin: FocusRecord?
    var showingCompletion: Bool { state.phase == .workFinished && state.roundRecordID != nil }
    var canPickTask: Bool {
        state.phase == .idle || (state.phase == .work && state.activeAssistantFocusID == nil)
    }
    var canExtend: Bool {
        storageError == nil && state.extensionTarget(at: now, continuous: completionAnchor != nil) != nil
    }
    var canFinishBreak: Bool {
        state.phase == .rest && !state.paused && state.timeLeft(at: now) <= 60 && state.timeLeft(at: now) > 0
    }
    @Published var nextSessionTimingMode: FocusTimingMode = .fixed
    // A local draft shared by the status item, workspace and focus view.
    @Published private var roundOverride: Int?
    @Published var resumeAfterBreak = false
    @Published private(set) var independentBreak = false
    var draftMinutes: Int {
        get { nextSessionTimingMode == .countUp ? 0 : (roundOverride ?? workIntervalLength) }
        set {
            guard state.phase == .idle, storageError == nil else { return }
            if newValue <= 0 { nextSessionTimingMode = .countUp; return }
            if nextSessionTimingMode == .countUp { nextSessionTimingMode = .fixed }
            roundOverride = min(FocusRuler.maximum, newValue)
        }
    }
    func resetDraftDuration() {
        roundOverride = nil
        nextSessionTimingMode = .fixed
    }
    func takeBreak() {
        guard state.phase == .idle, storageError == nil else { return }
        // An independent break belongs to the idle draft, never to a previous set.
        repeatMinutes = nil
        resumeAfterBreak = false
        let seconds = Double(shortRestIntervalLength) * 60
        change { $0.takeBreak(seconds: seconds, at: $1) }
        independentBreak = state.phase == .rest
    }
    func adjustBreak(byMinutes minutes: Int) {
        guard storageError == nil, state.phase == .rest else { return }
        change { $0.adjustBreak(byMinutes: minutes, at: $1) }
    }
    private let store: FocusStore
    private var ticker: Foundation.Timer?
    private var calendarObservers: [NSObjectProtocol] = []
    var isTickerRunning: Bool { ticker != nil }
    private var lastSave = Date.distantPast
    // After a failed write the 0.25s tick would otherwise re-attempt persist() four times
    // a second forever (lastSave never advances, so the 5s condition stays true). The
    // auto path backs off 30s between failures; the user's 「重试保存」 button bypasses this.
    // Every successful write — here or in editRecord/deleteRecord — must clear the backoff,
    // or recovery silently costs up to 30s of checkpoints anyway (P24). Getter is internal
    // so the bridge suite can assert the reset without waiting out the 30s window.
    private(set) var lastFailedSave = Date.distantPast
    private var loadFailed = false
    private var storageConflict = false
    private var conflictHasUnpreservedChanges = false
    private var lastCommittedRevision = 0
    var onAttention: (() -> Void)?
    var onWorkCancelled: (() -> Void)?
    var onStateCommitted: (() -> Void)?

    init(store: FocusStore = FocusStore(), clock: @escaping () -> ClockSample = {
        (Date(), ProcessInfo.processInfo.systemUptime)
    }) {
        self.clock = clock
        now = clock().wall
        self.store = store
        do {
            state = try store.load()
            state.recover()
        } catch let error as FocusStoreError {
            loadFailed = true
            storageError = error.errorDescription
        } catch {
            loadFailed = true
            storageError = "无法读取专注记录，已保留原文件未覆盖。可打开记录文件夹检查，修复后点「重新读取」。"
        }
        lastCommittedRevision = state.localStateRevision
        history.updateCalendar(at: now)
        history.update(from: state, storageError: storageError)
        // Keep the event field in step with the loaded selection. A leftover name from an
        // earlier session would otherwise be recorded for a task whose UI hides the field.
        if let current = state.currentTodo { eventName = state.displayName(for: current) }
        sanitizeSettings()
        KeyboardShortcuts.onKeyUp(for: .startStopTimer) { [weak self] in
            DispatchQueue.main.async { self?.primaryAction() }
        }
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange] {
            let token = NotificationCenter.default.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] note in
                if note.name == .NSSystemTimeZoneDidChange { NSTimeZone.resetSystemTimeZone() }
                if note.name == .NSSystemClockDidChange {
                    self?.systemClockDidChange()
                } else {
                    self?.refreshCalendarIfNeeded()
                }
            }
            calendarObservers.append(token)
        }
        syncTicker()
    }

    deinit {
        ticker?.invalidate()
        for observer in calendarObservers { NotificationCenter.default.removeObserver(observer) }
    }

    private static func clamped(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }

    private func sanitizeSettings() {
        workIntervalLength = Self.clamped(workIntervalLength, to: 1...180)
        shortRestIntervalLength = Self.clamped(shortRestIntervalLength, to: 1...60)
        longRestIntervalLength = Self.clamped(longRestIntervalLength, to: 1...60)
        workIntervalsInSet = Self.clamped(workIntervalsInSet, to: 1...10)
    }

    // The status item keeps its compact minute format. Both window surfaces use hours.
    var displayClock: String {
        if state.phase == .idle { return RoundDial.clock(draftMinutes * 60) }
        if state.timingMode == .countUp { return RoundDial.clock(Int(state.elapsedWorkSeconds(at: now))) }
        if showingCompletion, let end = state.roundRecord?.endedAt {
            guard completionAnchor != nil else { return "已完成" }
            return "+" + RoundDial.clock(Int(max(0, now.timeIntervalSince(end))))
        }
        return RoundDial.clock(Int(ceil(state.timeLeft(at: now))))
    }

    var timeLeft: String {
        if state.phase == .work && state.timingMode == .countUp {
            let seconds = Int(state.elapsedWorkSeconds(at: now))
            return String(format: "%02d:%02d", seconds / 60, seconds % 60)
        }
        if showingCompletion { return displayClock }
        let seconds = Int(ceil(state.timeLeft(at: now)))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
    var phaseLabel: String {
        if pausedForClock { return "系统时间变化，已暂停，请确认后继续" }
        if state.phase == .work && state.timingMode == .countUp {
            return state.paused ? "正计时已暂停" : "正计时"
        }
        switch state.phase {
        case .idle: return "准备开始"
        case .work: return state.paused ? "专注已暂停" : "正在专注"
        case .rest: return state.paused ? "休息已暂停" : "正在休息"
        case .workFinished: return "专注完成"
        case .restFinished: return "休息结束"
        }
    }
    var todaySeconds: TimeInterval { history.todayTotals(at: history.calendarDay).seconds }
    var todayCount: Int { history.todayTotals(at: history.calendarDay).count }
    var isLongRestNext: Bool {
        let groupSize = Self.clamped(workIntervalsInSet, to: 1...10)
        return state.rounds % groupSize == 0
    }
    var restMinutes: Int {
        let short = Self.clamped(shortRestIntervalLength, to: 1...60)
        let long = Self.clamped(longRestIntervalLength, to: 1...60)
        return isLongRestNext ? long : short
    }

    /// The event field mirrors the selected task's *display* name, which carries the
    /// project prefix. Comparing it against the raw title would treat the field's own
    /// auto-filled value as a manual edit and drop the task selection.
    private func eventNameMatches(_ todo: FocusTodo) -> Bool {
        FocusRecord.sameTag(eventName, state.displayName(for: todo))
    }

    func setEventName(_ value: String) {
        guard storageError == nil else { return }
        eventName = value
        if let id = state.currentTodoID {
            let todo = state.todos.first(where: { $0.id == id })
            if todo == nil || !eventNameMatches(todo!) {
                change { state, _ in
                    state.selectCurrentTodo(nil)
                }
            }
        }
        // During an active set (work, rest, or between rounds), editing away from the
        // carried task is an explicit switch to manual work. Clear the persisted series
        // context immediately so the next round cannot be attributed to the previous Todo.
        if state.phase != .idle,
           let id = state.seriesTodoID {
            let todo = state.todos.first(where: { $0.id == id })
            if todo == nil || !eventNameMatches(todo!) {
                change { state, _ in
                    if state.seriesTodoID == id { state.seriesTodoID = nil }
                }
            }
        }
    }

    private func clearEventNameIfMatching(_ previousDisplay: String?) {
        guard let previousDisplay, FocusRecord.sameTag(eventName, previousDisplay) else { return }
        eventName = ""
    }

    // Only the on-dial picker changes the active attribution. Selecting the
    // next task elsewhere must not rewrite a running or an assistant session.
    func pickForRound(_ id: UUID?) {
        guard canPickTask, storageError == nil else { return }
        if state.phase == .idle {
            selectCurrentTodo(id)
            if id == nil { setEventName(""); setDraftTags([]) }
            return
        }
        if !state.paused { tick() }
        guard state.phase == .work, !pausedForClock, storageError == nil else { return }
        let error = commitAtomicMutation { snapshot, _ in snapshot.retargetWork(id) }
        if error == nil { eventName = state.currentTodo.map { state.displayName(for: $0) } ?? "" }
        else if storageError == nil { storageError = error }
    }

    func selectCurrentTodo(_ id: UUID?) {
        guard storageError == nil else { return }
        let previousDisplay = state.currentTodo.map { state.displayName(for: $0) }
        change { state, _ in
            state.selectCurrentTodo(id)
            if let id = id, let todo = state.currentTodo, todo.id == id {
                self.eventName = state.displayName(for: todo)
            } else if id == nil {
                self.clearEventNameIfMatching(previousDisplay)
            }
        }
    }

    func saveTask(_ original: FocusTodo?, title: String, tags: [String], plan: TaskPlan,
                  select: Bool = false) -> String? {
        if select && state.phase == .work && !state.paused { tick() }
        let error = commitAtomicMutation { state, date in
            let id = try state.saveTask(original, title: title, tags: tags, plan: plan, at: date)
            if select && state.phase == .idle { state.selectCurrentTodo(id) }
            else if select && state.phase == .work { state.retargetWork(id) }
        }
        if error == nil, let current = state.currentTodo,
           current.id == original?.id || (select && canPickTask) {
            eventName = state.displayName(for: current)
        }
        return error
    }

    private enum TaskFormError: LocalizedError {
        case emptyTodo, emptyProject, missingTodo, missingProject

        var errorDescription: String? {
            switch self {
            case .emptyTodo: return "请输入待办名称。"
            case .emptyProject: return "请输入大任务名称。"
            case .missingTodo: return "这条待办已不存在，未保存修改。"
            case .missingProject: return "这个大任务已不存在，未保存修改。"
            }
        }
    }

    /// Form endpoints publish changes only after durable storage acknowledges them.
    /// nil means committed; errors let the caller keep the user's unsaved input.
    @discardableResult
    func addTodo(_ title: String, tags: [String] = [], projectID: UUID? = nil) -> String? {
        commitAtomicMutation(lockedMessage: storageError ?? "记录未能读取或存储锁定，暂时无法保存。") { state, date in
            if let projectID, state.project(for: projectID) == nil {
                throw TaskFormError.missingProject
            }
            guard state.addTodo(title: title, tags: tags, projectID: projectID, at: date) != nil else {
                throw TaskFormError.emptyTodo
            }
        }
    }

    @discardableResult
    func addProject(name: String, tags: [String] = [], color: String? = nil) -> String? {
        commitAtomicMutation(lockedMessage: storageError ?? "记录未能读取或存储锁定，暂时无法保存。") { state, date in
            guard state.addProject(name: name, tags: tags, color: color, at: date) != nil else {
                throw TaskFormError.emptyProject
            }
        }
    }

    @discardableResult
    func updateProject(id: UUID, name: String, tags: [String]? = nil, color: String? = nil) -> String? {
        let error = commitAtomicMutation(lockedMessage: storageError ?? "记录未能读取或存储锁定，暂时无法保存。") { state, _ in
            guard state.project(for: id) != nil else { throw TaskFormError.missingProject }
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw TaskFormError.emptyProject
            }
            state.updateProject(id: id, name: name, tags: tags, color: color)
        }
        if error == nil, let todo = state.currentTodo, todo.projectID == id {
            eventName = state.displayName(for: todo)
        }
        return error
    }

    func renameProject(id: UUID, name: String) {
        updateProject(id: id, name: name)
    }

    func deleteProject(id: UUID) {
        guard storageError == nil else { return }
        change { state, _ in
            state.deleteProject(id: id)
            if let todo = state.currentTodo {
                self.eventName = state.displayName(for: todo)
            }
        }
    }

    func toggleProjectCompleted(id: UUID) {
        guard storageError == nil else { return }
        let previousDisplay = (state.currentTodo?.projectID == id)
            ? state.currentTodo.map { state.displayName(for: $0) }
            : nil
        change { state, date in
            state.toggleProjectCompleted(id: id, at: date)
            if state.currentTodoID == nil {
                self.clearEventNameIfMatching(previousDisplay)
            }
        }
    }

    func toggleProjectArchived(id: UUID) {
        toggleProjectCompleted(id: id)
    }

    func setTodoProject(todoID: UUID, projectID: UUID?) {
        guard storageError == nil else { return }
        change { state, _ in
            state.setTodoProject(todoID: todoID, projectID: projectID)
            if let todo = state.currentTodo, todo.id == todoID {
                self.eventName = state.displayName(for: todo)
            }
        }
    }

    func setTodoTags(id: UUID, tags: [String]) {
        guard storageError == nil else { return }
        change { state, _ in state.setTodoTags(id: id, tags: tags) }
    }

    func setDraftTags(_ tags: [String]) {
        guard storageError == nil else { return }
        change { state, _ in state.setDraftTags(tags) }
    }

    func toggleDraftTag(_ tag: String) {
        setDraftTags(FocusRecord.togglingTag(tag, in: state.draftTags))
    }

    @discardableResult
    func renameTodo(id: UUID, title: String) -> String? {
        let error = commitAtomicMutation(lockedMessage: storageError ?? "记录未能读取或存储锁定，暂时无法保存。") { state, _ in
            guard state.todos.contains(where: { $0.id == id }) else { throw TaskFormError.missingTodo }
            guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw TaskFormError.emptyTodo
            }
            state.renameTodo(id: id, title: title)
        }
        // The selected current task, not a prior round's series task, owns the
        // event field. Wait until its new name has been durably committed.
        if error == nil, let todo = state.currentTodo, todo.id == id {
            eventName = state.displayName(for: todo)
        }
        return error
    }

    func toggleTodo(id: UUID) {
        guard storageError == nil else { return }
        let previousDisplay = (state.currentTodoID == id)
            ? state.currentTodo.map { state.displayName(for: $0) }
            : nil
        change { state, date in
            state.toggleTodo(id: id, at: date)
            if state.currentTodoID == nil {
                self.clearEventNameIfMatching(previousDisplay)
            }
        }
    }

    func deleteTodo(id: UUID) {
        guard storageError == nil else { return }
        let previousDisplay = (state.currentTodoID == id)
            ? state.currentTodo.map { state.displayName(for: $0) }
            : nil
        change { state, _ in
            state.deleteTodo(id: id)
            if state.currentTodoID == nil {
                self.clearEventNameIfMatching(previousDisplay)
            }
        }
    }

    func moveTodo(id: UUID, before targetID: UUID?) {
        guard storageError == nil else { return }
        change { state, _ in state.moveTodo(id: id, before: targetID) }
    }

    func relocateTodo(id: UUID, toProject projectID: UUID?, before targetID: UUID? = nil) {
        guard storageError == nil else { return }
        let previousDisplay = (state.currentTodoID == id)
            ? state.currentTodo.map { state.displayName(for: $0) }
            : nil
        change { state, _ in
            state.relocateTodo(id: id, toProject: projectID, before: targetID)
            if let todo = state.currentTodo, todo.id == id {
                self.eventName = state.displayName(for: todo)
            } else if state.currentTodo == nil {
                self.clearEventNameIfMatching(previousDisplay)
            }
        }
    }

    func clearCompletedLooseTodos() {
        guard storageError == nil else { return }
        change { state, _ in state.clearCompletedLooseTodos() }
    }

    func primaryAction() {
        if state.isTiming { togglePause() }
        else if showingCompletion { startRest() }
        else if state.needsAttention { onAttention?() }
        else { startWork() }
    }
    /// Consume the shared draft once, independently of the default duration.
    func startWork(timingMode: FocusTimingMode? = nil, roundMinutes: Int? = nil) {
        guard storageError == nil else { return }
        guard state.phase == .idle || state.phase == .restFinished else { return }
        let roundMinutes = roundMinutes ?? (state.phase == .restFinished ? repeatMinutes : nil) ?? roundOverride
        repeatMinutes = nil
        roundOverride = nil
        independentBreak = false
        resumeAfterBreak = false
        let effectiveMode = timingMode ?? nextSessionTimingMode
        nextSessionTimingMode = .fixed
        let todoID: UUID?
        if let current = state.currentTodo {
            todoID = current.id
        } else if state.phase == .restFinished,
                  let seriesTodo = state.validTodo(for: state.seriesTodoID),
                  state.matchesTodoName(eventName, todo: seriesTodo) {
            todoID = seriesTodo.id
        } else {
            todoID = nil
        }
        let minutes = roundMinutes.map { Self.clamped($0, to: 1...FocusRuler.maximum) }
            ?? Self.clamped(workIntervalLength, to: 1...180)
        if let todoID {
            change { $0.startWork(name: eventName, seconds: Double(minutes * 60),
                                  todoID: todoID, tags: nil, timingMode: effectiveMode, at: $1) }
        } else {
            let (parsedName, inlineTags) = FocusTodo.parseInput(eventName)
            let effectiveTags = FocusRecord.normalizedTags(state.draftTags + inlineTags)
            change { $0.startWork(name: parsedName, seconds: Double(minutes * 60),
                                  todoID: nil, tags: effectiveTags, timingMode: effectiveMode, at: $1) }
        }
    }

    // Atomic save first, so a failed bridge request never leaves a half-started timer.
    func startAssistantFocus(id: UUID, minutes: Int, label: String) -> ChatGPTFocusOutcome {
        guard !loadFailed, storageError == nil else { return .storageUnavailable }
        guard state.phase == .idle, !state.paused else { return .busy }
        guard (1...120).contains(minutes), ChatGPTFocusWire.clean(label, byteLimit: 240) == label,
              !state.records.contains(where: { $0.id == id }),
              !state.reflections.contains(where: { $0.id == id }) else { return .invalid }
        guard commitAtomicMutation({ state, date in
            state.startWork(name: label, seconds: Double(minutes * 60), tags: [],
                            timingMode: .fixed, assistantFocusID: id, at: date)
        }) == nil else { return .storageUnavailable }
        syncTicker()
        updateStatus()
        return .started
    }

    func assistantFocusStatus(id: UUID, at date: Date? = nil) -> (ChatGPTFocusOutcome, Int?) {
        guard !loadFailed, storageError == nil else { return (.storageUnavailable, nil) }
        if state.phase == .work, state.activeAssistantFocusID == id {
            // A request can arrive before the 1 Hz tick or clock notification.
            if !state.paused { tick(at: date) }
            guard storageError == nil else { return (.storageUnavailable, nil) }
            if state.phase == .work {
                return (state.paused ? .paused : .running, Int(ceil(state.timeLeft(at: now))))
            }
        }
        guard let record = state.records.first(where: { $0.id == id }) else { return (.outcomeUnavailable, nil) }
        return (record.completed ? .completed : .endedWithoutCompletion, nil)
    }

    func recordAssistantProgress(id: UUID, note: String) -> ChatGPTFocusOutcome {
        guard !loadFailed, storageError == nil else { return .storageUnavailable }
        guard ChatGPTFocusWire.clean(note, byteLimit: 800) == note else { return .invalid }
        guard let record = state.records.first(where: { $0.id == id && $0.completed && $0.excludeFromMuseExport }),
              let finishedAt = record.endedAt else { return .notCompleted }
        guard !state.reflections.contains(where: { $0.id == id }) else { return .alreadyRecorded }
        guard commitAtomicMutation({ state, date in
            guard state.addReflection(id: id, dayKey: FocusRecord.dayKey(for: finishedAt),
                                      recordID: id, takeaway: note, source: .chatgpt,
                                      at: date) != nil else { throw RecordEditError.emptyName }
        }) == nil else { return .storageUnavailable }
        return .recorded
    }

    func adjustWork(byMinutes minutes: Int) {
        guard storageError == nil, state.canAdjustWork(byMinutes: minutes, at: now) else { return }
        change { $0.adjustWork(byMinutes: minutes, at: $1) }
    }

    func extendRound() {
        guard showingCompletion, storageError == nil else { return }
        let sample = clock()
        refreshCompletion(sample)
        let continuous = completionAnchor != nil
        guard canExtend else { return }
        let error = commitAtomicMutation(at: (now, sample.uptime)) { snapshot, date in
            snapshot.extendRound(at: date, continuous: continuous)
        }
        if let error, storageError == nil { storageError = error }
        syncTicker()
        updateStatus()
    }

    func returnFromBreak() {
        guard state.phase == .rest, storageError == nil else { return }
        if independentBreak { skipRest(); return }
        resumeAfterBreak = false
        let origin = breakOrigin
        change { $0.returnFromBreak(to: origin, at: $1) }
    }

    func endBreakNow(startNext: Bool) {
        guard state.phase == .rest, storageError == nil else { return }
        guard startNext else { skipRest(); return }
        // Use the same post-save transition as natural expiry. A separate
        // skip followed by startWork would briefly bring the reminder forward.
        resumeAfterBreak = true
        change { $0.skipRest(at: $1) }
    }

    func startRest() {
        // Same storageError gate as startWork: if the just-completed focus is still only
        // in memory, advancing into rest would let a crash bury it under a stale disk
        // checkpoint. The user must clear the error via 「重试保存」 before the cycle may
        // move on. 「结束本组」→stop is NOT a way around this: stop() does not discard the
        // completed record — it keeps it in memory and retries the write, and
        // hasUnsavedChanges still guards quitting until the record lands on disk.
        guard storageError == nil else { return }
        guard state.phase == .workFinished else { return }
        breakOrigin = state.roundRecord
        repeatMinutes = showingCompletion ? Int(state.planned / 60) : nil
        let kind: FocusRestKind = isLongRestNext ? .long : .short
        let seconds = Double(max(1, restMinutes) * 60)
        change { $0.startRest(seconds: seconds, kind: kind, at: $1) }
    }
    func endWork() {
        guard state.phase == .work, storageError == nil else { return }
        change { state, date in
            // The deadline can pass while a confirmation is still on screen.
            state.tick(at: date)
            guard state.phase == .work else { return }
            if state.timingMode == .countUp { state.finishCountUp(at: date) }
            else { state.stop(at: date) }
        }
    }
    func skipRest() {
        if showingCompletion { repeatMinutes = Int(state.planned / 60) }
        resumeAfterBreak = false
        if independentBreak && state.phase == .rest {
            guard storageError == nil else { return }
            independentBreak = false
            change { $0.stop(at: $1) }
            return
        }
        guard storageError == nil else { return }
        change { $0.skipRest(at: $1) }
    }
    func togglePause() {
        change { state, date in
            if state.paused { state.resume(at: date) } else { state.pause(at: date) }
        }
    }
    func pause() { change { $0.pause(at: $1) } }

    /// Sleep and quit must not manufacture a write from an idle/paused snapshot.
    func pauseForLifecycle() {
        defer { completionAnchor = nil }
        guard state.isTiming, !state.paused, !storageConflict else { return }
        pause()
    }
    func stop() {
        independentBreak = false
        resumeAfterBreak = false
        nextSessionTimingMode = .fixed
        change { $0.stop(at: $1) }
    }
    // Not gated on storageError like startWork: cancelling only leaves the running state,
    // so it must work even when the disk is unwritable (persist() handles the failure).
    func discardFromDial() {
        guard state.phase == .work else { return }
        let mode = state.timingMode
        let local = state.activeAssistantFocusID == nil
        let minutes = Int(state.planned / 60)
        change { state, date in
            state.tick(at: date)
            if state.phase == .work { state.cancel(at: date) }
        }
        guard state.phase == .idle else { return }
        if local {
            nextSessionTimingMode = mode
            roundOverride = mode == .fixed ? minutes : nil
        }
        if storageError == nil { onWorkCancelled?() }
    }

    func cancel() {
        let wasWork = (state.phase == .work)
        nextSessionTimingMode = .fixed
        change { $0.cancel(at: $1) }
        if wasWork && state.phase == .idle {
            onWorkCancelled?()
        }
    }
    /// Freezes the clock while the user decides in the 「取消专注」 dialog, and reports
    /// whether the session is still cancellable. `FocusState.pause()` ticks first, so
    /// clicking exactly at the deadline completes the focus instead of pausing it; the
    /// dialog must not open over a phase where 「放弃这段」 would be a silent no-op that
    /// keeps the record anyway (P22's residual boundary, closed by P25). When this
    /// returns false the caller shows nothing — the completion already raises the
    /// reminder through change().
    @discardableResult
    func freezeForCancel() -> Bool {
        guard state.phase == .work else { return false }
        if !state.paused {
            pause()
            // Dismissing a cancel dialog for previously running work resumes it.
            if pausedForClock { return false }
        }
        return state.phase == .work
    }
    /// Commit edits only after the atomic disk write succeeds; a failed edit stays in the editor.
    /// `expected` is the record the editor loaded when it opened — see FocusState.editRecord (P26).
    func editRecord(id: UUID, name: String, tags: [String], styleChanges: [String: String?]? = nil,
                    expected: FocusRecord? = nil) -> String? {
        guard !loadFailed, !storageConflict else { return storageError ?? "记录未能读取，暂时无法编辑。" }
        var updated = state
        do {
            let editNow = clock().wall
            try updated.editRecord(id: id, name: name, tags: tags, styleChanges: styleChanges, expected: expected, at: editNow)
            updated.checkpoint = anchor == nil ? editNow : now
            updated = try store.save(updated)
            state = updated
            storageError = nil
            history.update(from: updated, storageError: storageError)
            lastSave = updated.checkpoint
            lastFailedSave = .distantPast
            notifyStateCommittedIfNeeded()
            return nil
        } catch let error as RecordEditError {
            return error.localizedDescription
        } catch FocusStoreError.staleSnapshot, FocusStoreError.unsupportedSchemaVersion(_) {
            return markStorageConflict(hasUnsavedState: storageError != nil)
        } catch FocusStoreError.writeLockBusy {
            return "另一实例正在保存，本次修改未写入。可稍后重试。"
        } catch {
            return "保存失败，修改尚未写入。请检查磁盘空间后重试。"
        }
    }

    /// Commit the deletion only after the atomic disk write succeeds, so a failed delete
    /// never leaves the UI treating the record as gone. Mirrors editRecord.
    ///
    /// A failed save deliberately does not set storageError: `state` is assigned only
    /// after the write succeeds, so memory and disk still agree and nothing is unsaved.
    /// Setting it would make hasUnsavedChanges true and block quitting over a delete that
    /// simply did not happen. The caller surfaces the returned message instead.
    func deleteRecord(id: UUID) -> String? {
        guard !loadFailed, !storageConflict else { return storageError ?? "记录未能读取，暂时无法删除。" }
        var updated = state
        do {
            try updated.deleteRecord(id: id)
            updated.checkpoint = anchor == nil ? clock().wall : now
            updated = try store.save(updated)
            state = updated
            storageError = nil
            history.update(from: updated, storageError: storageError)
            lastSave = updated.checkpoint
            lastFailedSave = .distantPast
            notifyStateCommittedIfNeeded()
            return nil
        } catch let error as RecordEditError {
            return error.localizedDescription
        } catch FocusStoreError.staleSnapshot, FocusStoreError.unsupportedSchemaVersion(_) {
            return markStorageConflict(hasUnsavedState: storageError != nil)
        } catch FocusStoreError.writeLockBusy {
            return "另一实例正在保存，本次删除未写入。可稍后重试。"
        } catch {
            return "保存失败，记录尚未删除。请检查磁盘空间后重试。"
        }
    }

    private func commitAtomicMutation(
        at instant: ClockSample? = nil,
        lockedMessage: String = "记录未能读取或存储锁定，暂时无法保存。",
        saveFailMessage: String = "保存失败，修改尚未写入。请检查磁盘空间后重试。",
        _ mutate: (inout FocusState, Date) throws -> Void
    ) -> String? {
        guard !loadFailed, storageError == nil else { return lockedMessage }
        let sample = instant ?? clock()
        let freshNow = sample.wall
        var updated = state
        do {
            try mutate(&updated, freshNow)
            updated.checkpoint = anchor == nil ? freshNow : now
            updated = try store.save(updated)
            if anchor == nil {
                now = freshNow
                if updated.isTiming && !updated.paused { anchor = sample }
            }
            state = updated
            storageError = nil
            history.updateCalendar(at: freshNow)
            history.update(from: updated, storageError: storageError)
            lastSave = updated.checkpoint
            lastFailedSave = .distantPast
            notifyStateCommittedIfNeeded()
            return nil
        } catch FocusStoreError.staleSnapshot, FocusStoreError.unsupportedSchemaVersion(_) {
            return markStorageConflict(hasUnsavedState: false)
        } catch let error as LocalizedError {
            return error.errorDescription ?? saveFailMessage
        } catch {
            return saveFailMessage
        }
    }

    func overlappingTimedRecords(start: Date, end: Date) -> [FocusOverlapInfo] {
        state.overlappingTimedRecords(start: start, end: end)
    }

    func similarDurationOnlyCandidates(occurredDayKey: String, todoID: UUID?, name: String) -> [FocusRecord] {
        state.similarDurationOnlyCandidates(occurredDayKey: occurredDayKey, todoID: todoID, name: name)
    }

    @discardableResult
    func addDurationOnlyBackfill(
        name: String,
        occurredDayKey: String,
        timeZoneIdentifier: String = TimeZone.current.identifier,
        minutes: Int,
        tags: [String]? = nil,
        todoID: UUID? = nil,
        isEstimated: Bool = true
    ) -> String? {
        commitAtomicMutation { state, freshNow in
            _ = try state.addDurationOnlyBackfill(
                name: name,
                occurredDayKey: occurredDayKey,
                timeZoneIdentifier: timeZoneIdentifier,
                minutes: minutes,
                tags: tags,
                todoID: todoID,
                source: .manualLocal,
                isEstimated: isEstimated,
                completed: false,
                at: freshNow
            )
        }
    }

    @discardableResult
    func addTimedBackfill(
        name: String,
        startedAt: Date,
        endedAt: Date,
        tags: [String]? = nil,
        todoID: UUID? = nil,
        isEstimated: Bool = false
    ) -> String? {
        commitAtomicMutation { state, freshNow in
            _ = try state.addTimedBackfill(
                name: name,
                startedAt: startedAt,
                endedAt: endedAt,
                tags: tags,
                todoID: todoID,
                source: .manualLocal,
                isEstimated: isEstimated,
                completed: false,
                timeZoneIdentifier: TimeZone.current.identifier,
                at: freshNow
            )
        }
    }

    @discardableResult
    func addReflection(
        dayKey: String,
        todoID: UUID? = nil,
        recordID: UUID? = nil,
        takeaway: String,
        blocker: String? = nil,
        moodTag: String? = nil,
        shareWithMuse: Bool = false
    ) -> String? {
        commitAtomicMutation { state, freshNow in
            guard state.addReflection(
                dayKey: dayKey,
                todoID: todoID,
                recordID: recordID,
                takeaway: takeaway,
                blocker: blocker,
                moodTag: moodTag,
                shareWithMuse: shareWithMuse,
                source: .local,
                at: freshNow
            ) != nil else {
                throw RecordEditError.emptyName
            }
        }
    }

    @discardableResult
    func updateReflection(
        id: UUID,
        takeaway: String?,
        blocker: String?,
        moodTag: String?,
        shareWithMuse: Bool?
    ) -> String? {
        commitAtomicMutation { state, freshNow in
            guard state.updateReflection(
                id: id,
                takeaway: takeaway,
                blocker: blocker,
                moodTag: moodTag,
                shareWithMuse: shareWithMuse,
                at: freshNow
            ) else {
                throw RecordEditError.emptyName
            }
        }
    }

    @discardableResult
    func setReflectionShared(id: UUID, shared: Bool) -> String? {
        commitAtomicMutation { state, freshNow in
            _ = state.setReflectionShared(id: id, shared: shared, at: freshNow)
        }
    }

    @discardableResult
    func deleteReflection(id: UUID) -> String? {
        commitAtomicMutation { state, _ in
            _ = state.deleteReflection(id: id)
        }
    }

    private func notifyStateCommittedIfNeeded() {
        guard state.localStateRevision != lastCommittedRevision else { return }
        lastCommittedRevision = state.localStateRevision
        onStateCommitted?()
    }

    func applyConfirmedBridgeProposal(
        _ proposal: BridgePendingProposal,
        userChoices: [String: BridgeConflictChoice]? = nil,
        clock: () -> Date = Date.init
    ) -> Result<BridgeReceipt, BridgeErrorCode> {
        guard !loadFailed, storageError == nil else {
            return .failure(.STORAGE_LOCKED)
        }
        let freshNow = clock()
        var updated = state
        let result = BridgeContract.applyConfirmedProposal(
            proposal,
            userChoices: userChoices,
            to: &updated,
            at: freshNow
        )
        guard case let .success(receipt) = result else {
            return result
        }
        updated.checkpoint = anchor == nil ? freshNow : now
        do {
            updated = try store.save(updated)
            state = updated
            storageError = nil
            if anchor == nil { now = freshNow }
            history.updateCalendar(at: freshNow)
            history.update(from: updated, storageError: nil)
            lastSave = updated.checkpoint
            lastFailedSave = .distantPast
            notifyStateCommittedIfNeeded()
            return .success(receipt)
        } catch FocusStoreError.staleSnapshot, FocusStoreError.unsupportedSchemaVersion(_) {
            markStorageConflict(hasUnsavedState: false)
            return .failure(.STORAGE_LOCKED)
        } catch {
            return .failure(.STORAGE_LOCKED)
        }
    }

    func rejectBridgeProposal(_ proposal: BridgePendingProposal) -> Result<BridgeReceipt, BridgeErrorCode> {
        guard !loadFailed, storageError == nil else {
            return .failure(.STORAGE_LOCKED)
        }
        let freshNow = clock().wall
        var updated = state
        let result = BridgeContract.rejectProposal(proposal, in: &updated, at: freshNow)
        guard case let .success(receipt) = result else {
            return result
        }
        updated.checkpoint = anchor == nil ? freshNow : now
        do {
            updated = try store.save(updated)
            state = updated
            storageError = nil
            if anchor == nil { now = freshNow }
            history.updateCalendar(at: freshNow)
            history.update(from: updated, storageError: nil)
            lastSave = updated.checkpoint
            lastFailedSave = .distantPast
            notifyStateCommittedIfNeeded()
            return .success(receipt)
        } catch FocusStoreError.staleSnapshot, FocusStoreError.unsupportedSchemaVersion(_) {
            markStorageConflict(hasUnsavedState: false)
            return .failure(.STORAGE_LOCKED)
        } catch {
            return .failure(.STORAGE_LOCKED)
        }
    }

    /// A category's icon: the user's override when they set one, otherwise the automatic
    /// glyph. Resolution lives here rather than in State.swift because Garden imports
    /// SwiftUI while State.swift must stay in the Foundation-only test compile set.
    func categorySymbol(_ category: String) -> String {
        FocusState.styleSymbol(in: state.categoryStyles, forCategory: category) ?? Garden.symbol(category)
    }

    /// A failed read and a failed write recover differently, so both the action and its
    /// label depend on which happened. Offering "retry save" after a failed load used to
    /// render a button that could never do anything, because persist() guards on loadFailed.
    func retryStorage() {
        if storageConflict && conflictHasUnpreservedChanges {
            preserveConflictingLocalState()
        } else if loadFailed || storageConflict {
            reload()
        } else {
            persist()
        }
    }

    var storageRetryTitle: String {
        if storageConflict && conflictHasUnpreservedChanges { return "保存本机恢复副本" }
        return loadFailed || storageConflict ? "重新读取" : "重试保存"
    }

    var hasUnsavedChanges: Bool {
        if storageConflict { return conflictHasUnpreservedChanges }
        return storageError != nil && !loadFailed
    }

    @discardableResult
    private func markStorageConflict(hasUnsavedState: Bool) -> String {
        storageConflict = true
        conflictHasUnpreservedChanges = conflictHasUnpreservedChanges || hasUnsavedState ||
            (state.isTiming && !state.paused)
        let message = conflictHasUnpreservedChanges
            ? "磁盘上的专注记录已改变或来自较新版本。计时已冻结，当前修改仍在内存中；请先保存本机恢复副本。"
            : "磁盘上的专注记录已改变或来自较新版本，本次操作未写入。请先重新读取或使用兼容版本。"
        storageError = message
        history.update(from: state, storageError: message)
        syncTicker()
        updateStatus()
        return message
    }

    /// Preserve local changes without touching the canonical file, and never
    /// automatically merge or resume from this recovery copy.
    private func preserveConflictingLocalState() {
        do {
            let folder = store.url.deletingLastPathComponent()
                .appendingPathComponent("storage-recovery-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let file = folder.appendingPathComponent("sessions.json")
            let bytes = try encoder.encode(state)
            try bytes.write(to: file, options: .atomic)
            guard try Data(contentsOf: file) == bytes else { throw CocoaError(.fileWriteUnknown) }
            conflictHasUnpreservedChanges = false
            storageError = "本机恢复副本已保存（记录文件夹内 \(folder.lastPathComponent)）。未覆盖磁盘记录；可重新读取。"
        } catch {
            storageError = "无法保存本机恢复副本，当前修改仍在内存中。磁盘记录未覆盖，请检查目录权限或空间。"
        }
        history.update(from: state, storageError: storageError)
    }

    /// Adopting freshly loaded state cannot discard user data: while loadFailed is set,
    /// startWork is blocked by storageError and editRecord and persist are blocked by
    /// loadFailed, so phase stays .idle and every remaining mutation is a no-op.
    /// This deliberately does not weaken the guard that stops persist() overwriting a
    /// corrupt file — reloading only reads.
    private func reload() {
        do {
            var loaded = try store.load()
            loaded.recover()
            pausedForClock = false
            completionAnchor = nil
            breakOrigin = nil
            repeatMinutes = nil
            independentBreak = false
            resumeAfterBreak = false
            state = loaded
            // Same rule as init: a recovered selection owns the event field, so a name
            // left from the failed-load period cannot be recorded for that task.
            if let current = state.currentTodo { eventName = state.displayName(for: current) }
            loadFailed = false
            storageConflict = false
            conflictHasUnpreservedChanges = false
            storageError = nil
            let freshNow = clock().wall
            now = freshNow
            lastSave = freshNow
            lastCommittedRevision = state.localStateRevision
            history.updateCalendar(at: freshNow)
            history.update(from: state, storageError: storageError)
            syncTicker()
            updateStatus()
        } catch let error as FocusStoreError {
            storageError = error.errorDescription
            history.update(from: state, storageError: storageError)
        } catch {
            storageError = "仍然无法读取专注记录，原文件已保留。请修复文件后重试，或重启应用。"
            history.update(from: state, storageError: storageError)
        }
    }
    func openRecordsFolder() {
        let folder = store.url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(folder)
        } catch {
            // Never overwrite an existing storage error: it is the user's only signal that
            // their records are at risk, and this button now sits right beside that message.
            if storageError == nil { storageError = "无法打开记录文件夹，请检查磁盘空间和权限。" }
        }
    }

    private func syncTicker() {
        syncSound()
        if !state.isTiming || state.paused || storageError != nil { quietFocus = false }
        if showingCompletion {
            // A minus action can return to an earlier completion. Never use
            // a post-pause or post-restart anchor to bridge the gap.
            if breakOrigin == nil, let anchor, let end = state.roundRecord?.endedAt, anchor.wall <= end {
                completionAnchor = anchor
            }
            anchor = nil
        } else if state.phase != .work || state.paused || state.roundRecordID == nil {
            completionAnchor = nil
        }
        if state.phase != .rest { breakOrigin = nil }
        let shouldRun = !storageConflict && ((state.isTiming && !state.paused) || showingCompletion)
        if shouldRun {
            guard ticker == nil else { return }
            let timer = Foundation.Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                self?.tick()
            }
            timer.tolerance = 0.1
            ticker = timer
        } else {
            anchor = nil
            ticker?.invalidate()
            ticker = nil
        }
    }

    /// Idle and paused states run no ticker, so day, wake, time-zone and clock boundaries
    /// arrive here instead. A time-zone switch updates history even at the same instant;
    /// running segments advance only through the paired clock check.
    func refreshCalendarIfNeeded(at date: Date? = nil, calendar: Calendar = .current) {
        let wall = date ?? clock().wall
        let changed = history.updateCalendar(at: wall, calendar: calendar)
        if anchor == nil && (changed || !calendar.isDate(now, inSameDayAs: wall)) { now = wall }
    }

    func systemClockDidChange(at date: Date? = nil, calendar: Calendar = .current) {
        guard !storageConflict else { return }
        if (state.isTiming && !state.paused) || showingCompletion {
            tick(at: date, calendar: calendar)
        } else {
            let wall = date ?? clock().wall
            history.updateCalendar(at: wall, calendar: calendar)
            if now != wall { now = wall }
        }
    }


    // Compare elapsed clocks since start/resume, not the time since the last
    // callback. A late callback advances both clocks by the same amount.
    private func validatedTime(_ sample: ClockSample, calendar: Calendar) -> Date? {
        history.updateCalendar(at: sample.wall, calendar: calendar)
        guard let anchor else { return sample.wall }
        let elapsed = sample.uptime - anchor.uptime
        let projected = anchor.wall.addingTimeInterval(elapsed)
        guard elapsed >= 0, abs(sample.wall.timeIntervalSince(projected)) < Self.clockTolerance else {
            // Close at the last good sample. Never feed the suspect instant to
            // tick, or let the same button press immediately resume the session.
            state.pause(at: now)
            pausedForClock = state.paused
            now = sample.wall
            persist()
            syncTicker()
            updateStatus()
            return nil
        }
        return projected
    }

    private func change(_ mutation: (inout FocusState, Date) -> Void) {
        guard !storageConflict else { return }
        let sample = clock()
        guard let instant = validatedTime(sample, calendar: .current) else { return }
        let previous = state.phase
        let assistantRound = state.activeAssistantFocusID != nil
        now = instant
        mutation(&state, now)
        if !state.paused { pausedForClock = false }
        if anchor == nil && state.isTiming && !state.paused { anchor = sample }
        persist()
        syncTicker()
        updateStatus()
        handleCompletion(from: previous, assistantRound: assistantRound)
    }

    private func handleCompletion(from previous: FocusPhase, assistantRound: Bool) {
        guard state.needsAttention, previous != state.phase else { return }
        if previous == .rest, state.phase == .restFinished {
            let shouldStart = resumeAfterBreak
            resumeAfterBreak = false
            if shouldStart, storageError == nil, !assistantRound {
                startWork()
                return
            }
        }
        // Automatic rest is opt-in. An assistant's one-shot authorization never
        // includes another timer. A failed save must leave the reminder available.
        if previous == .work, state.phase == .workFinished, automaticRest,
           storageError == nil, !assistantRound {
            startRest()
        } else if !showingCompletion || storageError != nil {
            onAttention?()
        }
    }

    private func refreshCompletion(_ sample: ClockSample) {
        if let origin = completionAnchor {
            let elapsed = sample.uptime - origin.uptime
            if elapsed < 0 || abs(sample.wall.timeIntervalSince(origin.wall) - elapsed) >= Self.clockTolerance {
                completionAnchor = nil
            }
        }
        if let origin = completionAnchor {
            now = origin.wall.addingTimeInterval(sample.uptime - origin.uptime)
        } else {
            now = sample.wall
        }
        history.updateCalendar(at: sample.wall)
        updateStatus()
    }

    private func tick(at date: Date? = nil, calendar: Calendar = .current) {
        guard !storageConflict else { return }
        if showingCompletion {
            var sample = clock()
            if let date { sample.wall = date }
            refreshCompletion(sample)
            return
        }
        guard state.isTiming && !state.paused else {
            refreshCalendarIfNeeded(at: date, calendar: calendar)
            syncTicker()
            return
        }
        var sample = clock()
        if let date { sample.wall = date }
        guard let instant = validatedTime(sample, calendar: calendar) else { return }
        let previous = state.phase
        let assistantRound = state.activeAssistantFocusID != nil
        now = instant
        state.tick(at: now)
        if previous != state.phase ||
            (now.timeIntervalSince(lastSave) >= 5 && now.timeIntervalSince(lastFailedSave) >= 30) {
            persist()
        }
        if previous != state.phase { syncTicker() }
        updateStatus()
        handleCompletion(from: previous, assistantRound: assistantRound)
    }

    private func persist() {
        guard !loadFailed, !storageConflict else {
            // The session's storage-error gate lives in the history context too, so a
            // failed load must reach the main window's row controls. Only an actual
            // change publishes; the per-tick persist below stays silent.
            if history.session.storageError != storageError { history.update(from: state, storageError: storageError) }
            return
        }
        state.checkpoint = now
        do {
            state = try store.save(state)
            storageError = nil
            lastSave = now
            lastFailedSave = .distantPast
            notifyStateCommittedIfNeeded()
        } catch FocusStoreError.staleSnapshot, FocusStoreError.unsupportedSchemaVersion(_) {
            markStorageConflict(hasUnsavedState: true)
            return
        } catch FocusStoreError.writeLockBusy {
            storageError = "另一实例正在保存，当前修改仍保留在内存中。可稍后重试。"
            lastFailedSave = now
        } catch {
            storageError = "记录保存失败，请检查磁盘空间。当前记录仍保留在内存中。"
            lastFailedSave = now
        }
        // Publish a failure (and its recovery) even when every other context field is
        // unchanged, so the row controls disable and re-enable with the save state.
        history.update(from: state, storageError: storageError)
    }
    /// Hidden visual easter egg. Kept outside FocusState because this is a UI preference,
    /// not persisted focus-domain data. Returns the new state so the settings surface can
    /// give a one-shot acknowledgement without exposing a permanent toggle.
    @discardableResult
    func toggleSmokeBreakEasterEgg() -> Bool {
        smokeBreakEasterEgg.toggle()
        updateStatus()
        return smokeBreakEasterEgg
    }

    var statusTitle: String? {
        if storageConflict { return "记录冲突" }
        if showingCompletion && storageError == nil { return showTimerInMenuBar ? displayClock : nil }
        if state.needsAttention { return "请确认" }
        if state.isTiming && showTimerInMenuBar { return timeLeft }
        return nil
    }

    var isStatusPaused: Bool {
        state.isTiming && (state.paused || storageConflict)
    }

    var statusIcon: TBStatusItem.StatusIcon {
        if state.phase == .rest && smokeBreakEasterEgg { return .emoji("🚬") }
        switch state.phase {
        case .work: return .asset(.work)
        case .rest: return .asset(state.restKind == .long ? .longRest : .shortRest)
        case .idle, .workFinished, .restFinished: return .asset(.idle)
        }
    }

    func updateStatus() {
        if windowActivity.paused != state.paused { windowActivity.paused = state.paused }
        TBStatusItem.shared?.setStatus(
            icon: statusIcon,
            title: statusTitle,
            paused: isStatusPaused,
            phaseLabel: phaseLabel
        )
    }
}
