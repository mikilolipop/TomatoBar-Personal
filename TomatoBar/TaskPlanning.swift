import Foundation

/// Task goals span sessions. They never replace the clock's per-round duration.
struct TaskPlan: Codable, Equatable {
    enum Priority: Int, Codable, CaseIterable {
        case none, low, medium, high
        var label: String { ["无", "低", "中", "高"][rawValue] }
    }
    enum RepeatRule: String, Codable, CaseIterable {
        case never = "永不", daily = "每天", weekly = "每周"
    }
    var note = ""
    var priority = Priority.none
    var pinned = false
    var goalMinutes: Int?
    var start: Date?
    var due: Date?
    var rule = RepeatRule.never
    var successorID: UUID?
    // Legacy tasks used day precision. Retain it even after a time-zone change.
    var startHasTime: Bool?
    var dueHasTime: Bool?

    func upcoming(at date: Date, calendar: Calendar) -> Bool {
        guard let start else { return false }
        return calendar.startOfDay(for: start) > calendar.startOfDay(for: date)
    }
}

enum TaskOrder: String, CaseIterable {
    case manual = "手动", priority = "重要性", due = "截止日期", title = "标题"
    case short = "时长从短到长", long = "时长从长到短"

    func sorted(_ tasks: [FocusTodo], seconds: [UUID: TimeInterval]) -> [FocusTodo] {
        tasks.sorted { left, right in
            let a = left.plan, b = right.plan
            if a.pinned != b.pinned { return a.pinned }
            switch self {
            case .manual: return false
            case .priority: return a.priority.rawValue > b.priority.rawValue
            case .due: return (a.due ?? .distantFuture) < (b.due ?? .distantFuture)
            case .title: return left.title.localizedStandardCompare(right.title) == .orderedAscending
            case .short: return seconds[left.id, default: 0] < seconds[right.id, default: 0]
            case .long: return seconds[left.id, default: 0] > seconds[right.id, default: 0]
            }
        }
    }
}

enum TaskPlanError: String, LocalizedError {
    case changed = "任务已变动，请重新打开后再编辑。"
    case invalid = "请检查标题、目标时长和起止日期。"
    var errorDescription: String? { rawValue }
}

extension FocusState {
    @discardableResult
    mutating func saveTask(_ original: FocusTodo?, title: String, tags: [String],
                           plan: TaskPlan, at now: Date) throws -> UUID {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let start = plan.start ?? .distantPast
        let due = plan.due ?? .distantFuture
        let sameDay = plan.dueHasTime != true && Calendar.current.isDate(start, inSameDayAs: due)
        guard !title.isEmpty, (1...525600).contains(plan.goalMinutes ?? 1),
              start <= due || sameDay else {
            throw TaskPlanError.invalid
        }
        let index: Int
        if let original {
            guard let i = todos.firstIndex(of: original), !original.isArchivedBySync else {
                throw TaskPlanError.changed
            }
            index = i
            todos[i].title = title
            todos[i].tags = FocusRecord.normalizedTags(tags)
            localStateRevision += 1
        } else {
            guard addTodo(title: title, tags: tags, at: now) != nil else { throw TaskPlanError.invalid }
            index = todos.count - 1
        }
        todos[index].plan = plan
        return todos[index].id
    }

    /// Reopening and completing a task again must not duplicate its successor.
    mutating func scheduleSuccessor(for index: Int, at now: Date, calendar: Calendar) {
        let todo = todos[index]
        var next = todo.plan
        guard todo.isCompleted, todo.source == .local, next.rule != .never,
              next.successorID == nil else { return }
        let from = calendar.startOfDay(for: max(now, next.start ?? now))
        guard let nextDay = calendar.date(byAdding: .day, value: next.rule == .daily ? 1 : 7, to: from) else { return }
        func carryingTime(_ source: Date?, to date: Date) -> Date {
            guard let source else { return date }
            let parts = calendar.dateComponents([.hour, .minute], from: source)
            return calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: date) ?? date
        }
        let start = carryingTime(next.startHasTime == true ? next.start : nil, to: nextDay)
        if let due = next.due {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: next.start ?? from),
                                               to: calendar.startOfDay(for: due)).day ?? 0
            if let dueDay = calendar.date(byAdding: .day, value: max(0, days), to: nextDay) {
                next.due = max(start, carryingTime(next.dueHasTime == true ? due : nil, to: dueDay))
            }
        }
        next.start = start
        var item = FocusTodo(title: todo.title, createdAt: now, tags: todo.tags, projectID: todo.projectID)
        item.plan = next
        todos[index].plan.successorID = item.id
        todos.append(item)
    }
}

/// One pass over saved segments, split at calendar midnights (including DST).
struct FocusActivity {
    private(set) var days: [Date: TimeInterval] = [:]
    private(set) var byTask: [UUID: TimeInterval] = [:]
    private(set) var count = 0

    init(records: [FocusRecord], calendar: Calendar = .current) {
        for record in records where record.seconds > 0 {
            count += 1
            if let id = record.todoID { byTask[id, default: 0] += record.seconds }
            if record.precision == .durationOnly {
                guard let key = record.resolvedOccurredDayKey(calendar: calendar),
                      let p = FocusRecord.parseDayKey(key),
                      let date = calendar.date(from: DateComponents(year: p.year, month: p.month, day: p.day))
                else { continue }
                days[calendar.startOfDay(for: date), default: 0] += record.seconds
            } else {
                for segment in record.segments {
                    var cursor = segment.start
                    while cursor < segment.end, let day = calendar.dateInterval(of: .day, for: cursor),
                          day.end > cursor {
                        let next = min(segment.end, day.end)
                        days[day.start, default: 0] += next.timeIntervalSince(cursor)
                        cursor = next
                    }
                }
            }
        }
    }

    func streak(through now: Date, calendar: Calendar = .current) -> Int {
        var day = calendar.startOfDay(for: now)
        var result = 0
        while days[day, default: 0] > 0 {
            result += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return result
    }
}

/// The rail slides under a stationary index. Zero means an open-ended round.
enum FocusRuler {
    static let maximum = 240
    static let spacing: Double = 6

    static func minutes(from initial: Int, translation: Double) -> Int {
        let value = Double(initial) - translation / spacing
        return Int(min(Double(maximum), max(0, value)).rounded())
    }

    static func label(_ minutes: Int) -> String {
        if minutes == 0 { return "正计时" }
        if minutes < 60 { return "\(minutes) 分钟" }
        let remainder = minutes % 60
        return "\(minutes / 60) 小时" + (remainder == 0 ? "" : " \(remainder) 分钟")
    }
}

/// Unwrap an angle across noon using the previous minute, including multi-hour rounds.
enum RoundDial {
    static func minutes(turn: Double, near previous: Int) -> Int {
        guard turn.isFinite else { return previous }
        let point = turn.truncatingRemainder(dividingBy: 1) * 60
        let lap = ((Double(previous) - point) / 60).rounded()
        return min(FocusRuler.maximum, max(1, Int((lap * 60 + point).rounded())))
    }

    static func clock(_ value: Int) -> String {
        let t = max(value, 0)
        return (t >= 3600 ? "\(t / 3600):" : "") + String(format: "%02d:%02d", t / 60 % 60, t % 60)
    }
}
