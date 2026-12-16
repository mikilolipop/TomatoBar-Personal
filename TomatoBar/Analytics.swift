import Foundation

enum FocusPeriod: String, CaseIterable, Identifiable {
    case day = "日", week = "周", month = "月", year = "年"
    var id: String { rawValue }
    var component: Calendar.Component {
        switch self { case .day: return .day; case .week: return .weekOfYear; case .month: return .month; case .year: return .year }
    }
    func interval(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        var calendar = calendar
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar.dateInterval(of: component, for: date)!
    }
}

extension FocusRecord {
    var category: String { tags.first ?? "未分类" }
    func seconds(in interval: DateInterval, calendar: Calendar = .current) -> TimeInterval {
        if precision == .durationOnly {
            guard let dayKey = resolvedOccurredDayKey(calendar: calendar),
                  let parsed = Self.parseDayKey(dayKey) else { return 0 }
            var comps = DateComponents()
            comps.year = parsed.year
            comps.month = parsed.month
            comps.day = parsed.day
            comps.hour = 12
            guard let dayNoon = calendar.date(from: comps) else { return 0 }
            let dayStart = calendar.startOfDay(for: dayNoon)
            return (interval.start <= dayStart && dayStart < interval.end) ? seconds : 0
        }
        return segments.reduce(0) { sum, segment in
            sum + max(0, min(segment.end, interval.end).timeIntervalSince(max(segment.start, interval.start)))
        }
    }
}

struct CategoryTotal: Identifiable {
    let name: String
    let seconds: TimeInterval
    let reportedSeconds: Int
    var id: String { FocusRecord.tagIdentity(name) }
}

/// Raw seconds drive chart geometry. Only the reported values are integer seconds.
/// The caller applies visibility and calendar rules before a record can earn a share.
struct FocusTotals {
    let categories: [CategoryTotal]
    let liveSeconds: Int
    let backfillSeconds: Int
    let hasEstimated: Bool
    var reportedSeconds: Int { liveSeconds + backfillSeconds }

    init(records: [FocusRecord], seconds: (FocusRecord) -> TimeInterval) {
        struct Cell: Hashable {
            let category: String
            let live: Bool
        }
        var parts: [Cell: [TimeInterval]] = [:]
        var names: [String: String] = [:]
        var estimated = false
        for record in records {
            let value = seconds(record)
            guard value > 0 else { continue }
            let name = record.category
            let key = FocusRecord.tagIdentity(name)
            // Case-fold aliases share one bucket. Use a stable original spelling,
            // including when Swift considers different Unicode byte strings equal.
            if names[key].map({ name.utf8.lexicographicallyPrecedes($0.utf8) }) ?? true {
                names[key] = name
            }
            parts[Cell(category: key, live: record.source == .liveTimer), default: []].append(value)
            estimated = estimated || record.isEstimated
        }

        // Fixed addition order also makes floating-point input permutations agree.
        // Largest remainder: nearest second, positive halves up, then category
        // identity ascending and live before backfill for exact ties.
        let cells = parts.map { key, values in
            (key: key, raw: values.sorted().reduce(0, +))
        }.sorted { a, b in
            let left = a.raw - floor(a.raw), right = b.raw - floor(b.raw)
            if left != right { return left > right }
            if a.key.category != b.key.category { return a.key.category < b.key.category }
            return a.key.live && !b.key.live
        }
        let total = Int(cells.reduce(0) { $0 + $1.raw }.rounded(.toNearestOrAwayFromZero))
        let extras = total - cells.reduce(0) { $0 + Int($1.raw) }
        var live = 0, backfill = 0
        var rows: [String: (raw: TimeInterval, allocated: Int)] = [:]
        for (index, cell) in cells.enumerated() {
            let allocated = Int(cell.raw) + (index < extras ? 1 : 0)
            if cell.key.live { live += allocated } else { backfill += allocated }
            rows[cell.key.category, default: (0, 0)].raw += cell.raw
            rows[cell.key.category, default: (0, 0)].allocated += allocated
        }
        categories = rows.map { key, row in
            CategoryTotal(name: names[key]!, seconds: row.raw, reportedSeconds: row.allocated)
        }.sorted { $0.seconds == $1.seconds ? $0.name < $1.name : $0.seconds > $1.seconds }
        liveSeconds = live
        backfillSeconds = backfill
        hasEstimated = estimated
    }
}

struct FocusDay: Identifiable {
    let date: Date
    let categories: [CategoryTotal]
    var id: Date { date }
    var reportedSeconds: Int { categories.reduce(0) { $0 + $1.reportedSeconds } }
    var seconds: TimeInterval { categories.reduce(0) { $0 + $1.seconds } }
}

struct FocusSummary {
    let interval: DateInterval
    let records: [FocusRecord]
    let totals: FocusTotals
    var categories: [CategoryTotal] { totals.categories }
    let days: [FocusDay]
    var seconds: TimeInterval { categories.reduce(0) { $0 + $1.seconds } }

    init(records: [FocusRecord], period: FocusPeriod, date: Date, category: String? = nil,
         calendar: Calendar = .current) {
        let interval = period.interval(containing: date, calendar: calendar)
        let categoryIdentity = category.map(FocusRecord.tagIdentity)
        self.interval = interval
        self.records = records.filter {
            $0.seconds(in: interval, calendar: calendar) > 0
            && (categoryIdentity == nil || FocusRecord.tagIdentity($0.category) == categoryIdentity)
        }.sorted { $0.sortTimestamp < $1.sortTimestamp }
        totals = FocusTotals(records: self.records) { $0.seconds(in: interval, calendar: calendar) }
        // Bucket once for long periods, retaining the same per-day attribution and rounding.
        var buckets: [Date: [FocusRecord]] = [:]
        if period == .year {
            for record in self.records {
                if record.precision == .durationOnly {
                    if let key = record.resolvedOccurredDayKey(calendar: calendar), let parts = FocusRecord.parseDayKey(key),
                       let stamp = calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: 12)) {
                        buckets[calendar.startOfDay(for: stamp), default: []].append(record)
                    }
                    continue
                }
                var seen = Set<Date>()
                for segment in record.segments {
                    var day = calendar.startOfDay(for: max(interval.start, segment.start))
                    while day < min(interval.end, segment.end) {
                        if seen.insert(day).inserted { buckets[day, default: []].append(record) }
                        guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                        day = next
                    }
                }
            }
        }
        var days: [FocusDay] = []
        var cursor = interval.start
        while cursor < interval.end {
            let next = calendar.date(byAdding: .day, value: 1, to: cursor)!
            let range = DateInterval(start: cursor, end: min(next, interval.end))
            let candidates = period == .year ? (buckets[cursor] ?? []) : self.records
            let daily = range == interval ? totals : FocusTotals(records: candidates) {
                $0.seconds(in: range, calendar: calendar)
            }
            days.append(FocusDay(date: cursor, categories: daily.categories))
            cursor = next
        }
        self.days = days
    }
}

func focusDuration(_ seconds: TimeInterval) -> String {
    let seconds = max(0, Int(seconds))
    if seconds < 60 { return "\(seconds)秒" }
    let minutes = seconds / 60
    if minutes < 60 { return "\(minutes)分钟" }
    return minutes % 60 == 0 ? "\(minutes / 60)小时" : "\(minutes / 60)小时\(minutes % 60)分"
}
