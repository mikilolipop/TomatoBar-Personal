import Foundation

var checks = 0
func check(_ value: @autoclosure () -> Bool, _ message: String) {
    checks += 1
    if !value() { fatalError("FAIL: \(message)") }
}
let base = Date(timeIntervalSince1970: 1_800_000_000)
var s = FocusState()
s.startWork(name: "  阅读  ", seconds: 60, at: base)
check(s.timeLeft(at: base.addingTimeInterval(-300)) == 60, "wall rollback cannot exceed the segment budget")
s.pause(at: base.addingTimeInterval(20))
check(s.paused && s.timeLeft(at: base.addingTimeInterval(100)) == 40, "pause freezes countdown")
s.tick(at: base.addingTimeInterval(100))
check(s.records.isEmpty, "paused timer cannot complete")
s.resume(at: base.addingTimeInterval(100))
check(s.timeLeft(at: base) == 40, "rollback after resume cannot recover already earned time")
s.tick(at: base.addingTimeInterval(140))
check(s.phase == .workFinished && s.records.count == 1, "completion waits for confirmation")
check(s.records[0].seconds == 60 && s.records[0].name == "阅读", "pause excluded; event retained")
s.tick(at: base.addingTimeInterval(500))
check(s.records.count == 1, "no duplicate completion or automatic next round")
s.startRest(seconds: 10, at: base.addingTimeInterval(500))
s.tick(at: base.addingTimeInterval(510))
check(s.phase == .restFinished && s.records.count == 1, "rest excluded")
s.startWork(name: "第二轮", seconds: 60, at: base.addingTimeInterval(520))
s.stop(at: base.addingTimeInterval(535))
check(s.records.count == 2 && !s.records[0].completed && s.records[0].seconds == 15, "partial work saved")
s.stop(at: base.addingTimeInterval(536))
check(s.records.count == 2, "stop idempotent")
s.startWork(name: "", seconds: 60, at: base)
s.checkpoint = base.addingTimeInterval(12)
s.recover()
check(s.paused && s.remaining == 48 && s.name == "未命名专注", "restart resumes as paused at checkpoint")
s.stop(at: base.addingTimeInterval(1000))
check(s.records[0].seconds == 12, "offline time excluded")
var boundary = FocusState()
boundary.startWork(name: "边界", seconds: 5, at: base)
boundary.pause(at: base.addingTimeInterval(6))
check(boundary.records.count == 1 && boundary.records[0].seconds == 5, "pause at deadline completes once")
boundary.stop(at: base.addingTimeInterval(7))
check(boundary.records.count == 1, "stop after completion doesn't duplicate")
var c = FocusState()
c.startWork(name: "临时开始", seconds: 600, at: base)
c.tick(at: base.addingTimeInterval(120))
c.pause(at: base.addingTimeInterval(121))
c.resume(at: base.addingTimeInterval(130))
c.rounds = 2
c.cancel(at: base.addingTimeInterval(180))
check(c.phase == .idle && c.records.isEmpty && c.startedAt == nil && c.segments.isEmpty, "cancel discards running work without a record")
check(c.rounds == 2, "cancel keeps the round schedule")
c.cancel(at: base.addingTimeInterval(181))
check(c.phase == .idle && c.records.isEmpty, "cancel is a no-op once idle")
c.startWork(name: "取消后重开", seconds: 60, at: base.addingTimeInterval(200))
check(c.phase == .work && c.startedAt == base.addingTimeInterval(200), "restart works right after a cancel")
var p = FocusState()
p.startWork(name: "暂停中取消", seconds: 60, at: base)
p.pause(at: base.addingTimeInterval(10))
p.cancel(at: base.addingTimeInterval(20))
check(p.phase == .idle && p.records.isEmpty && !p.paused, "cancel works from paused work")
var r = FocusState()
r.startWork(name: "先完成一段", seconds: 1, at: base)
r.tick(at: base.addingTimeInterval(1))
r.startRest(seconds: 10, at: base.addingTimeInterval(5))
r.cancel(at: base.addingTimeInterval(6))
check(r.phase == .rest && r.rounds == 1 && r.records.count == 1, "cancel ignores rest and finished states")
r.stop(at: base.addingTimeInterval(7))
check(r.phase == .idle && r.rounds == 0, "stop still clears rounds where cancel does not")
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(secondsFromGMT: 0)!
let midnight = calendar.startOfDay(for: base)
let record = FocusRecord(id: UUID(), name: "跨日", startedAt: midnight.addingTimeInterval(-30), endedAt: midnight.addingTimeInterval(30), plannedSeconds: 60, completed: true, segments: [FocusSegment(start: midnight.addingTimeInterval(-30), end: midnight.addingTimeInterval(30))])
check(record.seconds(on: midnight, calendar: calendar) == 30, "daily totals split at midnight")
let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let store = FocusStore(url: dir.appendingPathComponent("sessions.json"))
try store.save(s)
let restored = try store.load()
check(restored.records.count == s.records.count && restored.records[0].seconds == 12, "records persist across launches")
try Data("broken".utf8).write(to: store.url)
do { _ = try store.load(); fatalError("corrupt data must fail") } catch { checks += 1 }
let raw = try String(contentsOf: store.url, encoding: .utf8)
check(raw == "broken", "load preserves corrupt file")

// V1.1: decode the exact legacy shape (no tags), back it up, and preserve timing data.
let legacyEncoded = try JSONEncoder().encode(s)
var legacyObject = try JSONSerialization.jsonObject(with: legacyEncoded) as! [String: Any]
var legacyRecords = legacyObject["records"] as! [[String: Any]]
for i in legacyRecords.indices { legacyRecords[i].removeValue(forKey: "tags") }
legacyObject["records"] = legacyRecords
let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
try legacyData.write(to: store.url)
var editable = try store.load()
check(editable.records.allSatisfy { $0.tags.isEmpty }, "legacy records default to empty tags")
let backup = dir.appendingPathComponent("sessions.pre-v1.1.json")
let backupData = try Data(contentsOf: backup)
check(backupData == legacyData, "legacy backup retains exact bytes")

// B1-6 regression: if writing sessions.pre-v1.1.json fails (e.g. read-only directory),
// load() must still return the decoded state instead of throwing into loadFailed.
do {
    let roDir = FileManager.default.temporaryDirectory.appendingPathComponent("b1-6-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: roDir, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: roDir.path)
        try? FileManager.default.removeItem(at: roDir)
    }
    let roSessions = roDir.appendingPathComponent("sessions.json")
    try legacyData.write(to: roSessions)
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: roDir.path)
    let roStore = FocusStore(url: roSessions)
    var loaded = try roStore.load()
    check(loaded.records.count == editable.records.count && loaded.records.allSatisfy { $0.tags.isEmpty },
          "FocusStore.load returns decoded pre-v1.1 state even when backup copy fails")
    check(!FileManager.default.fileExists(atPath: roDir.appendingPathComponent("sessions.pre-v1.1.json").path),
          "read-only directory prevents backup creation without blocking load")
    check(roStore.pendingLegacyBackup, "failed legacy backup arms the save-time backup guard")
    // The sole original must never be overwritten while it has no valid backup.
    try loaded.editRecord(id: loaded.records[0].id, name: "QA 改名", tags: ["学习"])
    var roSaveThrew = false
    do { try roStore.save(loaded) } catch { roSaveThrew = true }
    check(roSaveThrew, "save refuses to proceed while the legacy backup cannot be written")
    let roAfterRefusal = try Data(contentsOf: roSessions)
    check(roAfterRefusal == legacyData,
          "refused save leaves the original pre-v1.1 sessions.json byte-identical")
    check(roStore.pendingLegacyBackup, "refused save keeps the backup guard armed")
    // Once the directory is writable, the next save writes the backup first, then the file.
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: roDir.path)
    try roStore.save(loaded)
    let roBackup = roDir.appendingPathComponent("sessions.pre-v1.1.json")
    let roBackupBytes = try Data(contentsOf: roBackup)
    check(roBackupBytes == legacyData,
          "recovered save creates sessions.pre-v1.1.json with the exact original bytes")
    let roReloaded = try roStore.load()
    check(roReloaded.records[0].name == "QA 改名" && roReloaded.records[0].tags == ["学习"] && !roStore.pendingLegacyBackup,
          "recovered save persists the new tagged sessions.json and disarms the guard")
    let roBackupAfterReload = try Data(contentsOf: roBackup)
    check(roBackupAfterReload == legacyData, "reloading the tagged file leaves the backup untouched")
}

// B1-6 regression: a directory squatting on sessions.pre-v1.1.json (or an empty leftover)
// is not a backup. load() still succeeds, but save() must refuse to overwrite the original.
do {
    let collisionDir = FileManager.default.temporaryDirectory.appendingPathComponent("b1-6-collision-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: collisionDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: collisionDir) }
    let collisionSessions = collisionDir.appendingPathComponent("sessions.json")
    try legacyData.write(to: collisionSessions)
    let collisionBackup = collisionDir.appendingPathComponent("sessions.pre-v1.1.json")
    try FileManager.default.createDirectory(at: collisionBackup, withIntermediateDirectories: true)
    try Data("occupied".utf8).write(to: collisionBackup.appendingPathComponent("keep.txt"))
    let collisionStore = FocusStore(url: collisionSessions)
    let collisionLoaded = try collisionStore.load()
    check(collisionLoaded.records.count == editable.records.count && collisionStore.pendingLegacyBackup,
          "backup-path directory collision still loads and arms the backup guard")
    var collisionThrew = false
    do { try collisionStore.save(collisionLoaded) } catch { collisionThrew = true }
    let collisionOriginal = try Data(contentsOf: collisionSessions)
    check(collisionThrew && collisionOriginal == legacyData,
          "directory collision makes save throw and leaves the original sessions.json untouched")

    // A 0-byte leftover backup is replaced by a real copy on load.
    try FileManager.default.removeItem(at: collisionBackup)
    try Data().write(to: collisionBackup)
    let emptyBackupStore = FocusStore(url: collisionSessions)
    _ = try emptyBackupStore.load()
    let rewrittenBackup = try Data(contentsOf: collisionBackup)
    check(!emptyBackupStore.pendingLegacyBackup && rewrittenBackup == legacyData,
          "an empty leftover backup is not trusted and is rewritten with the original bytes")
}

// B3: Single-pass decoder tracker flags missing tags and ignores modern empty-tag arrays
do {
    let modernDir = FileManager.default.temporaryDirectory.appendingPathComponent("b3-modern-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: modernDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: modernDir) }
    var modernState = FocusState()
    modernState.records = [FocusRecord(id: UUID(), name: "空标签现代记录", startedAt: base, endedAt: base.addingTimeInterval(30), plannedSeconds: 30, completed: true, segments: [FocusSegment(start: base, end: base.addingTimeInterval(30))], tags: [])]
    let modernStore = FocusStore(url: modernDir.appendingPathComponent("sessions.json"))
    modernState = try modernStore.save(modernState)
    _ = try modernStore.load()
    check(!FileManager.default.fileExists(atPath: modernDir.appendingPathComponent("sessions.pre-v1.1.json").path),
          "modern records with empty tags array do not trigger pre-v1.1 backup")
    check(!modernStore.pendingLegacyBackup, "modern files never arm the legacy backup guard")
    try modernStore.save(modernState)
    check(!FileManager.default.fileExists(atPath: modernDir.appendingPathComponent("sessions.pre-v1.1.json").path),
          "saving a modern file never creates a pre-v1.1 backup")
}
let original = editable.records[0]
let originalPhase = editable.phase
try editable.editRecord(id: original.id, name: "  课程任务  ", tags: [" 学习 ", "", "学习", "Swift", "swift", "课程"])
let edited = editable.records[0]
check(edited.name == "课程任务" && edited.tags == ["学习", "Swift", "课程"], "rename and normalize tags")
check(edited.id == original.id && edited.startedAt == original.startedAt && edited.endedAt == original.endedAt && edited.completed == original.completed && edited.plannedSeconds == original.plannedSeconds && edited.seconds == original.seconds && editable.phase == originalPhase, "editing preserves identity, timing, status and active phase")
check(editable.filteredRecords(tag: "SWIFT").map(\.id) == [original.id], "filter tags case-insensitively")
check(editable.filteredRecords(tag: nil).count == editable.records.count && editable.filteredRecords(tag: "不存在").isEmpty, "all and empty tag filters")
do { try editable.editRecord(id: original.id, name: "  ", tags: []); fatalError("blank name accepted") }
catch RecordEditError.emptyName { checks += 1 }
check(editable.records[0].name == edited.name && editable.records[0].tags == edited.tags, "failed validation leaves record unchanged")
do { try editable.editRecord(id: UUID(), name: "不存在", tags: []); fatalError("unknown record accepted") }
catch RecordEditError.missingRecord { checks += 1 }
try store.save(editable)
let reloaded = try store.load()
check(reloaded.records[0].tags == edited.tags && reloaded.records[0].name == edited.name, "edits survive restart")
let retainedBackup = try Data(contentsOf: backup)
check(retainedBackup == legacyData, "later loads never overwrite migration backup")
try editable.editRecord(id: original.id, name: edited.name, tags: [])
check(editable.records[0].tags.isEmpty && editable.filteredRecords(tag: "学习").isEmpty, "remove tags updates filters")

try FileManager.default.removeItem(at: dir)
print("PASS: \(checks) timing, persistence and record editing checks")

var cal = Calendar(identifier: .gregorian)
cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ minute: Int = 0) -> Date {
    cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: minute))!
}
func statsRecord(_ start: Date, _ end: Date, tags: [String] = [], completed: Bool = true) -> FocusRecord {
    FocusRecord(id: UUID(), name: "统计测试", startedAt: start, endedAt: end, plannedSeconds: 1500,
                completed: completed, segments: [FocusSegment(start: start, end: end)], tags: tags)
}
let crossingRecord = statsRecord(day(2026, 9, 27, 23, 45), day(2026, 9, 28, 0, 15), tags: ["建模", "学习"])
let morning = statsRecord(day(2026, 9, 28, 9), day(2026, 9, 28, 9, 25), tags: ["英语"])
let partial = statsRecord(day(2026, 9, 28, 10), day(2026, 9, 28, 10, 10), completed: false)
let data = [crossingRecord, morning, partial]
let today = FocusSummary(records: data, period: .day, date: day(2026, 9, 28), calendar: cal)
check(today.seconds == 3000, "day clips midnight sessions and includes partial work")
check(today.categories.count == 3 && !today.categories.contains { $0.name == "学习" }, "only primary tags contribute to totals")
check(today.categories.reduce(0) { $0 + $1.seconds } == today.seconds, "category totals do not double count")
let lastWeek = FocusSummary(records: data, period: .week, date: day(2026, 9, 27), calendar: cal)
check(lastWeek.interval.start == day(2026, 9, 21) && lastWeek.interval.end == day(2026, 9, 28), "weeks run Monday to Monday")
check(lastWeek.days.count == 7 && lastWeek.seconds == 900, "Sunday clipping ends at Monday boundary")
let month = FocusSummary(records: data, period: .month, date: day(2026, 9, 28), calendar: cal)
check(month.days.count == 30 && month.seconds == 3900, "month includes full cross-day time")
check(month.days.reduce(0) { $0 + $1.seconds } == month.seconds, "daily sums equal month sum")
let filteredSummary = FocusSummary(records: data, period: .month, date: day(2026, 9, 28), category: "建模", calendar: cal)
check(filteredSummary.seconds == 1800 && filteredSummary.records.count == 1, "category filter selects exactly matching primary tag")
let unicodePeriodData = [
    statsRecord(day(2026, 8, 15, 9), day(2026, 8, 15, 9, 30), tags: ["Straße"]),
    statsRecord(day(2026, 9, 28, 11), day(2026, 9, 28, 11, 20), tags: ["STRASSE"])
]
let unicodeFiltered = FocusSummary(records: unicodePeriodData, period: .day, date: day(2026, 9, 28), category: "straße", calendar: cal)
check(unicodeFiltered.records.count == 1 && unicodeFiltered.seconds == 1200,
      "interval-first summary filter excludes out-of-period Unicode category matches and keeps in-period matches")
check(FocusSummary(records: [], period: .month, date: day(2024, 2, 10), calendar: cal).days.count == 29, "leap February contains 29 days")
check(FocusSummary(records: [], period: .month, date: day(2026, 12, 10), calendar: cal).days.count == 31, "31 day month supported")
let empty = FocusSummary(records: [], period: .day, date: day(2026, 9, 28), calendar: cal)
check(empty.seconds == 0 && empty.categories.isEmpty && empty.days.count == 1, "empty period contains no fabricated values")
var dst = cal; dst.timeZone = TimeZone(identifier: "America/Los_Angeles")!
let spring = dst.date(from: DateComponents(year: 2026, month: 3, day: 8))!
check(FocusPeriod.day.interval(containing: spring, calendar: dst).duration == 23 * 3600, "DST day uses calendar boundaries")
let dstMonth = FocusSummary(records: [], period: .month, date: spring, calendar: dst)
check(dstMonth.days.count == 31 && dstMonth.days.allSatisfy { dst.component(.hour, from: $0.date) == 0 }, "DST daily bins stay at local midnight")
print("PASS: \(checks) total checks including statistics and calendar boundaries")

// Duration formatting. focusDuration drives the main window total, category rows,
// record rows and every chart tooltip, but was previously untested.
check(focusDuration(0) == "0秒" && focusDuration(-100) == "0秒", "zero and negative clamp to zero seconds")
check(focusDuration(1) == "1秒" && focusDuration(59) == "59秒", "sub-minute values stay in seconds")
check(focusDuration(59.9) == "59秒" && focusDuration(3599.9) == "59分钟", "formatting truncates instead of rounding")
check(focusDuration(60) == "1分钟" && focusDuration(3599) == "59分钟", "minute boundaries exclusive of hours")
check(focusDuration(3600) == "1小时" && focusDuration(7200) == "2小时", "whole hours omit the minute part")
check(focusDuration(5400) == "1小时30分" && focusDuration(3661) == "1小时1分", "hours keep a non-zero remainder")

// Fixed fictional day. Include fractions that cross a minute only when added before truncation.
let fixtureDay = day(2040, 2, 29)
let fixtureRecords = [
    statsRecord(day(2040, 2, 29, 8), day(2040, 2, 29, 8, 25)),
    statsRecord(day(2040, 2, 29, 9), day(2040, 2, 29, 9, 7).addingTimeInterval(13.5), completed: false),
    statsRecord(day(2040, 2, 29, 10), day(2040, 2, 29, 10).addingTimeInterval(1.75), completed: false),
    statsRecord(day(2040, 2, 29, 11), day(2040, 2, 29, 11).addingTimeInterval(44.875), completed: false)
]
check(focusDuration(fixtureRecords[0].seconds) == "25分钟", "completed round formats as minutes")
check(focusDuration(fixtureRecords[1].seconds) == "7分钟", "partial round drops leftover seconds")
check(focusDuration(fixtureRecords[2].seconds) == "1秒", "brief accidental tap truncates to seconds")
check(focusDuration(fixtureRecords[3].seconds) == "44秒", "longer sub-minute round stays in seconds")
let fixtureSummary = FocusSummary(records: fixtureRecords, period: .day, date: fixtureDay, calendar: cal)
check(abs(fixtureSummary.seconds - 1980.125) < 0.001, "day total includes all four unrounded segments")
check(focusDuration(fixtureSummary.seconds) == "33分钟", "combined fractions count before formatting")
check(fixtureSummary.records.count == 4 && fixtureSummary.days.count == 1, "early stops count on the same day")
check(fixtureSummary.categories.count == 1 && fixtureSummary.categories[0].name == "未分类",
      "untagged rounds form a single category")
print("PASS: \(checks) total checks including synthetic duration and day aggregation")

// P9: the recovery path behind the "重新读取" button. TBTimer imports SwiftUI so it is not
// in this compile set; this covers the FocusStore + FocusState half. A failed load must
// keep the original bytes, and an externally repaired file must load on the next attempt
// without a relaunch.
let repairDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let repairStore = FocusStore(url: repairDir.appendingPathComponent("sessions.json"))
var repairState = FocusState()
repairState.startWork(name: "修复前", seconds: 60, at: base)
repairState.tick(at: base.addingTimeInterval(60))
check(repairState.records.count == 1 && repairState.phase == .workFinished, "repair fixture completes one record")
try repairStore.save(repairState)
let repairFixtureBytes = try Data(contentsOf: repairStore.url)
try Data("{ truncated".utf8).write(to: repairStore.url)
do { _ = try repairStore.load(); fatalError("corrupt file must not load") } catch { checks += 1 }
check((try? String(contentsOf: repairStore.url, encoding: .utf8)) == "{ truncated",
      "failed load leaves the corrupt bytes untouched")
// Replacing synthetic fixture bytes stands in for an external user repair.
try repairFixtureBytes.write(to: repairStore.url, options: .atomic)
var repaired = try repairStore.load()
repaired.recover()
check(repaired.records.count == 1 && repaired.records[0].name == "修复前",
      "repaired file loads again without a relaunch")
check(repaired.records[0].seconds == 60 && repaired.phase == .workFinished,
      "reloaded record keeps its duration and its pending confirmation")
check(repaired.needsAttention, "reload never silently clears a waiting reminder")
try FileManager.default.removeItem(at: repairDir)
print("PASS: \(checks) total checks including storage recovery")

// Deletion. By UUID only — never by index or name, both of which shift as the list changes.
var delState = FocusState()
let delA = statsRecord(day(2026, 9, 28, 9), day(2026, 9, 28, 9, 25), tags: ["英语"])          // 1500s
let delB = statsRecord(day(2026, 9, 28, 11), day(2026, 9, 28, 11, 30), tags: ["数学"])         // 1800s
let delC = statsRecord(day(2026, 9, 28, 14), day(2026, 9, 28, 14, 10), tags: ["数学", "英语"])  // 600s
delState.records = [delA, delB, delC]
let delBefore = FocusSummary(records: delState.records, period: .day, date: day(2026, 9, 28), calendar: cal)
check(delBefore.seconds == 3900 && delBefore.categories.count == 2, "delete fixture starts at 3900s over 2 categories")
try delState.deleteRecord(id: delB.id)
check(delState.records.map(\.id) == [delA.id, delC.id], "delete by UUID removes only the target and preserves order")
do { try delState.deleteRecord(id: UUID()); fatalError("unknown id must not be accepted") }
catch RecordEditError.missingRecord { checks += 1 }
check(delState.records.count == 2, "a failed delete leaves the list unchanged")
let delAfter = FocusSummary(records: delState.records, period: .day, date: day(2026, 9, 28), calendar: cal)
check(delAfter.seconds == 2100, "deleting the 30 minute record removes exactly its time")
check(delAfter.categories.first { $0.name == "数学" }?.seconds == 600, "surviving category drops to its remaining record")
check(!delAfter.records.contains { $0.id == delB.id }, "deleted record is absent from the summary")
try delState.deleteRecord(id: delA.id)
let delLast = FocusSummary(records: delState.records, period: .day, date: day(2026, 9, 28), calendar: cal)
check(delLast.categories.count == 1 && delLast.categories[0].name == "数学", "a category disappears with its last record")
check(delLast.seconds == 600 && delLast.records.count == 1, "total reflects only the survivor")
let delDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let delStore = FocusStore(url: delDir.appendingPathComponent("sessions.json"))
try delStore.save(delState)
let delRestored = try delStore.load()
check(delRestored.records.count == 1 && delRestored.records[0].id == delC.id,
      "deletion survives save and reload, survivor keeps its identity")
check(!delRestored.records.contains { $0.id == delA.id || $0.id == delB.id }, "deleted records stay deleted")
try FileManager.default.removeItem(at: delDir)

// Deletion must not disturb a running timer. deleteRecord touches `records` and nothing
// else, so this asserts the guarantee rather than trusting the implementation comment.
var timingState = FocusState()
timingState.startWork(name: "第一轮", seconds: 60, at: base)
timingState.tick(at: base.addingTimeInterval(60))
timingState.startRest(seconds: 10, at: base.addingTimeInterval(70))
timingState.tick(at: base.addingTimeInterval(80))
timingState.startWork(name: "第二轮", seconds: 60, at: base.addingTimeInterval(90))
timingState.pause(at: base.addingTimeInterval(100))
check(timingState.rounds == 1 && timingState.records.count == 1, "timing fixture has one round and one record")
let tPhase = timingState.phase, tPaused = timingState.paused, tRounds = timingState.rounds
let tRemaining = timingState.remaining, tDeadline = timingState.deadline
let tName = timingState.name, tSegment = timingState.segmentStart, tStarted = timingState.startedAt
try timingState.deleteRecord(id: timingState.records[0].id)
check(timingState.records.isEmpty, "the finished record is gone")
check(timingState.phase == tPhase && timingState.paused == tPaused && timingState.rounds == tRounds,
      "delete leaves phase, pause state and round count alone")
check(timingState.remaining == tRemaining && timingState.deadline == tDeadline,
      "delete leaves the running countdown and its deadline alone")
check(timingState.name == tName && timingState.segmentStart == tSegment && timingState.startedAt == tStarted,
      "delete leaves the in-progress event and its open segment alone")

// TBTimer commits a delete only after the atomic write succeeds: it mutates a copy, saves,
// then assigns. Both halves of what makes that safe are checked here. The ordering itself
// lives in Timer.swift, which imports SwiftUI and is outside this compile set.
var commitOriginal = FocusState()
commitOriginal.records = [delC]
var commitCopy = commitOriginal
try commitCopy.deleteRecord(id: delC.id)
check(commitOriginal.records.count == 1 && commitCopy.records.isEmpty,
      "mutating a copy leaves the original intact, so a failed save cannot lose the record")
let unwritable = FocusStore(url: URL(fileURLWithPath: "/dev/null/cannot/create/sessions.json"))
do { try unwritable.save(commitCopy); fatalError("an unwritable destination must throw") } catch { checks += 1 }
check(commitOriginal.records.count == 1, "original still holds the record after the failed save")

// Category switching. The statistics category is the first tag, so switching moves the
// chosen tag to the front and keeps everything else.
check(FocusRecord.tags(withPrimaryCategory: "英语", in: ["数学", "英语"]) == ["英语", "数学"],
      "switching category moves the chosen tag to the front")
check(FocusRecord.tags(withPrimaryCategory: "建模", in: ["数学"]) == ["建模", "数学"],
      "a new category is prepended and the old first tag survives as an ordinary tag")
check(FocusRecord.tags(withPrimaryCategory: "建模", in: []) == ["建模"], "an untagged record gains its first category")
check(FocusRecord.tags(withPrimaryCategory: "swift", in: ["Swift", "数学"]) == ["swift", "数学"],
      "case-insensitive dedupe keeps a single spelling")
check(FocusRecord.tags(withPrimaryCategory: "  英语  ", in: ["数学"]) == ["英语", "数学"], "category input is trimmed")
check(FocusRecord.tags(withPrimaryCategory: "数学", in: ["数学"]) == ["数学"],
      "re-selecting the current category does not duplicate it")
check(FocusRecord.tags(withPrimaryCategory: "", in: ["数学", "英语"]) == ["数学", "英语"],
      "an empty category is a no-op, not a way to clear tags")
check(FocusRecord.tags(withPrimaryCategory: "英语", in: ["数学", "英语", " 英语 "]) == ["英语", "数学"],
      "existing duplicates collapse while switching")
let primaryRecord = FocusRecord(id: UUID(), name: "分类", startedAt: base, endedAt: base,
                                plannedSeconds: 60, completed: true, segments: [], tags: ["数学", "英语"])
check(primaryRecord.category == "数学", "the statistics category is the first tag")
check(FocusRecord(id: UUID(), name: "无", startedAt: base, endedAt: base, plannedSeconds: 60,
                  completed: true, segments: []).category == "未分类", "no tags displays as 未分类")
// Per-category icon overrides. The field did not exist in earlier files, so its absence
// must decode; and editing must not disturb it unless the caller passes a new map.
var styleState = FocusState()
styleState.records = [delC]
styleState.categoryStyles = ["学习": "star"]
let styleEncoded = try JSONEncoder().encode(styleState)
var styleObject = try JSONSerialization.jsonObject(with: styleEncoded) as! [String: Any]
styleObject.removeValue(forKey: "categoryStyles")
let styleLegacyData = try JSONSerialization.data(withJSONObject: styleObject)
var styleDecoded = try JSONDecoder().decode(FocusState.self, from: styleLegacyData)
check(styleDecoded.categoryStyles.isEmpty && styleDecoded.records.count == 1,
      "files without categoryStyles still decode; overrides default to empty")
let styleRound = try JSONDecoder().decode(FocusState.self, from: styleEncoded)
check(styleRound.categoryStyles == ["学习": "star"], "overrides survive a save/load round trip")
// The untouched-overrides check must start from a state that HAS an override, otherwise
// "left alone" and "wiped to empty" are indistinguishable — a mutation that resets the
// map on every edit passes a check written against an already-empty map.
var styleRenamed = styleRound
check(styleRenamed.categoryStyles == ["学习": "star"], "fixture starts with an override in place")
try styleRenamed.editRecord(id: delC.id, name: delC.name, tags: delC.tags)
check(styleRenamed.categoryStyles == ["学习": "star"], "a rename without styles leaves overrides untouched")
try styleRenamed.editRecord(id: delC.id, name: delC.name, tags: delC.tags, styleChanges: ["数学": "globe"])
check(styleRenamed.categoryStyles == ["学习": "star", "数学": "globe"],
      "style changes merge into the map instead of replacing it")
try styleRenamed.editRecord(id: delC.id, name: delC.name, tags: delC.tags, styleChanges: ["数学": nil])
check(styleRenamed.categoryStyles == ["学习": "star"], "a nil change removes only that key")
try styleRenamed.deleteRecord(id: delC.id)
check(styleRenamed.categoryStyles == ["学习": "star"], "deleting a record keeps the style map")
// P13: edits submit only their own delta, so a stale or concurrent draft cannot erase
// overrides saved after it opened.
var styleMerge = FocusState()
styleMerge.records = [delA, delB]
try styleMerge.editRecord(id: delA.id, name: delA.name, tags: delA.tags, styleChanges: ["a": "star"])
try styleMerge.editRecord(id: delB.id, name: delB.name, tags: delB.tags, styleChanges: ["b": "globe"])
check(styleMerge.categoryStyles == ["a": "star", "b": "globe"], "sequential deltas keep both overrides")
try styleMerge.editRecord(id: delA.id, name: "改名", tags: delA.tags, styleChanges: [:])
check(styleMerge.categoryStyles == ["a": "star", "b": "globe"],
      "a name-only edit from a stale draft submits an empty delta and wipes nothing")
// P12: caseInsensitiveCompare and lowercased() disagree on Unicode pairs such as
// Straße/STRASSE, so a key written from a draft spelling must still resolve after the
// tag is canonicalized on save.
var uniState = FocusState()
let uniRecord = statsRecord(day(2026, 9, 28, 9), day(2026, 9, 28, 9, 25), tags: ["Straße"])
uniState.records = [uniRecord]
try uniState.editRecord(id: uniRecord.id, name: uniRecord.name, tags: ["STRASSE"], styleChanges: ["strasse": "star"])
check(uniState.records[0].category == "Straße", "canonical spelling wins on save")
check(uniState.categoryStyles.keys.first == "straße", "override key is re-spelled to the canonical tag")
check(FocusState.styleSymbol(in: uniState.categoryStyles, forCategory: uniState.records[0].category) == "star",
      "override written from a draft spelling resolves against the canonical category")
check(FocusRecord.styleStorageKey(for: "Straße") == "straße" && FocusRecord.styleStorageKey(for: "STRASSE") == "strasse",
      "new overrides keep the legacy lowercased key for each spelling")
// A reset drafted under an alias spelling must clear the override the save path stored
// under the canonical one; keying the two differently left the old entry resolving and
// the reset silently did nothing.
var staleAlias = uniState
staleAlias.categoryStyles["strasse"] = "globe"
try staleAlias.editRecord(id: uniRecord.id, name: uniRecord.name, tags: uniRecord.tags,
                          styleChanges: [FocusRecord.styleStorageKey(for: "STRASSE"): nil])
check(staleAlias.categoryStyles.isEmpty,
      "a reset clears both the canonical override and a stale alias key")
check(FocusState.styleSymbol(in: staleAlias.categoryStyles, forCategory: "Straße") == nil,
      "no alias key survives a reset")
check(FocusState.styleSymbol(in: ["swift": "star"], forCategory: "Swift") == "star", "exact lowercased key resolves")
check(FocusState.styleSymbol(in: ["Swift": "star"], forCategory: "swift") == "star", "alias fallback matches across case")
check(FocusState.styleSymbol(in: [:], forCategory: "学习") == nil, "no override resolves to nil")
// Colour overrides ride the same map as icons: `symbol|index` carries both, `@auto|index`
// is colour-only, and a bare symbol stays the legacy representation so old files and old
// code paths keep working unchanged.
check(FocusState.styleSymbol(in: ["学习": "star|2"], forCategory: "学习") == "star",
      "a symbol|index payload still resolves the symbol")
check(FocusState.styleColorIndex(in: ["学习": "star|2"], forCategory: "学习") == 2,
      "a symbol|index payload resolves the colour index")
check(FocusState.styleSymbol(in: ["学习": "@auto|2"], forCategory: "学习") == nil,
      "@auto keeps the automatic symbol while the colour is overridden")
check(FocusState.styleColorIndex(in: ["学习": "@auto|2"], forCategory: "学习") == 2,
      "@auto|index carries a colour-only override")
check(FocusState.styleColorIndex(in: ["学习": "star"], forCategory: "学习") == nil,
      "legacy bare-symbol payloads have no colour index")
check(FocusState.styleColorIndex(in: ["学习": "star|nope"], forCategory: "学习") == nil,
      "a non-numeric index falls back to the automatic colour")
check(FocusState.styleSymbol(in: ["学习": "star|nope"], forCategory: "学习") == "star",
      "a malformed index does not poison the symbol")
check(FocusState.styleColorIndex(in: ["学习": "star|-1"], forCategory: "学习") == nil,
      "a negative index is not a colour override")
check(FocusState.styleSymbol(in: ["学习": "star|1|2"], forCategory: "学习") == "star",
      "only the first separator is consumed")
check(FocusState.styleColorIndex(in: ["学习": "star|1|2"], forCategory: "学习") == nil,
      "extra separators make the index unreadable rather than guessing")
check(FocusState.composedStyle(symbol: "star", colorIndex: 2) == "star|2",
      "both overrides compose into symbol|index")
check(FocusState.composedStyle(symbol: "star", colorIndex: nil) == "star",
      "a symbol-only override keeps the legacy bare representation")
check(FocusState.composedStyle(symbol: nil, colorIndex: 2) == "@auto|2",
      "a colour-only override uses the @auto sentinel")
check(FocusState.composedStyle(symbol: nil, colorIndex: nil) == nil,
      "clearing both overrides composes to nil so the key can be removed")
check(FocusState.hasStyleOverride(in: ["学习": "@auto|2"], forCategory: "学习"),
      "a colour-only override counts as customised even with no symbol")
check(!FocusState.hasStyleOverride(in: [:], forCategory: "学习"),
      "an empty style map reports no override")
var colourStyle = styleRound
try colourStyle.editRecord(id: delC.id, name: delC.name, tags: delC.tags, styleChanges: ["学习": "star|2"])
check(colourStyle.categoryStyles == ["学习": "star|2"],
      "colour payloads persist through the same delta-merge path as icons")
let colourRoundTrip = try JSONDecoder().decode(FocusState.self, from: try JSONEncoder().encode(colourStyle))
check(colourRoundTrip.categoryStyles == ["学习": "star|2"], "colour overrides survive a save/load round trip")
// P14: clearing a stale filter must use the right semantics per surface. The overview
// filters by primary category, so a tag that survives only as a secondary tag must count
// as stale there, while history must still treat it as a match.
var filterState = FocusState()
let filterRecord = statsRecord(day(2026, 9, 28, 9), day(2026, 9, 28, 9, 25), tags: ["阅读"])
filterState.records = [filterRecord]
check(filterState.categoryFilterStillMatches("阅读", primaryOnly: true), "primary filter matches its only record")
try filterState.editRecord(id: filterRecord.id, name: filterRecord.name,
                           tags: FocusRecord.tags(withPrimaryCategory: "数学", in: filterRecord.tags))
check(filterState.records[0].tags == ["数学", "阅读"], "recategorising keeps the old primary as a secondary tag")
check(!filterState.categoryFilterStillMatches("阅读", primaryOnly: true),
      "overview treats a secondary-only tag as stale")
check(filterState.categoryFilterStillMatches("阅读", primaryOnly: false),
      "history still matches a secondary tag")
check(filterState.categoryFilterStillMatches("数学", primaryOnly: true), "new primary matches in overview")
filterState.records = []
check(!filterState.categoryFilterStillMatches("数学", primaryOnly: true)
      && !filterState.categoryFilterStillMatches("数学", primaryOnly: false),
      "an empty record set leaves every filter stale")
print("PASS: \(checks) total checks including deletion and category switching")

// Independent decoder oracle: the pre-categoryStyles storage shape with synthesized
// Codable. Compare accepted payloads and re-encoded values, not just records.count.
struct LegacyFocusState: Codable {
    var phase: FocusPhase
    var paused: Bool
    var name: String
    var startedAt: Date?
    var segmentStart: Date?
    var deadline: Date?
    var remaining: TimeInterval
    var planned: TimeInterval
    var segments: [FocusSegment]
    var rounds: Int
    var records: [FocusRecord]
    var checkpoint: Date
}
func reviewData(_ object: [String: Any]) throws -> Data {
    try JSONSerialization.data(withJSONObject: object)
}
func legacyMatches(_ object: [String: Any]) throws -> Bool {
    let data = try reviewData(object)
    let legacy = try JSONDecoder().decode(LegacyFocusState.self, from: data)
    let current = try JSONDecoder().decode(FocusState.self, from: data)
    let left = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as! NSDictionary
    var right = try JSONSerialization.jsonObject(with: JSONEncoder().encode(current)) as! [String: Any]
    right.removeValue(forKey: "categoryStyles")
    right.removeValue(forKey: "todos")
    right.removeValue(forKey: "projects")
    right.removeValue(forKey: "activeTodoID")
    right.removeValue(forKey: "seriesTodoID")
    right.removeValue(forKey: "currentTodoID")
    right.removeValue(forKey: "draftTags")
    right.removeValue(forKey: "activeTags")
    right.removeValue(forKey: "schemaVersion")
    right.removeValue(forKey: "localStateRevision")
    right.removeValue(forKey: "appliedSnapshotVersions")
    right.removeValue(forKey: "appliedRequestLedger")
    right.removeValue(forKey: "reflections")
    right.removeValue(forKey: "timingMode")
    right.removeValue(forKey: "reachedTarget")
    return left.isEqual(to: right)
}
func bothReject(_ object: [String: Any]) throws -> Bool {
    let data = try reviewData(object)
    let old = try? JSONDecoder().decode(LegacyFocusState.self, from: data)
    let new = try? JSONDecoder().decode(FocusState.self, from: data)
    return old == nil && new == nil
}
var decoderFixture = FocusState()
decoderFixture.startWork(name: "decoder", seconds: 60, at: base)
decoderFixture.records = [delC]
decoderFixture.categoryStyles = ["swift": "star"]
let decoderObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(decoderFixture)) as! [String: Any]
for phase in [FocusPhase.idle, .work, .rest, .workFinished, .restFinished] {
    var object = decoderObject
    object["phase"] = phase.rawValue
    let matches = try legacyMatches(object)
    check(matches, "manual decoder preserves every legacy field for \(phase)")
}
for key in ["startedAt", "segmentStart", "deadline"] {
    for value in [nil, NSNull(), NSNumber(value: 123.5)] as [Any?] {
        var object = decoderObject
        object[key] = value
        let matches = try legacyMatches(object)
        check(matches, "optional date \(key): missing/null/value matches synthesis")
    }
    var object = decoderObject
    object[key] = "wrong-type"
    let rejected = try bothReject(object)
    check(rejected, "wrong-type optional date \(key) must still throw")
}
for key in ["phase", "paused", "name", "remaining", "planned", "segments", "rounds", "records", "checkpoint"] {
    for value in [nil, NSNull()] as [Any?] {
        var object = decoderObject
        object[key] = value
        let rejected = try bothReject(object)
        check(rejected, "required legacy field \(key) remains required")
    }
}
for value in [nil, NSNull(), [:]] as [Any?] {
    var object = decoderObject
    object["categoryStyles"] = value
    var records = object["records"] as! [[String: Any]]
    records[0].removeValue(forKey: "tags")
    object["records"] = records
    let decoded = try JSONDecoder().decode(FocusState.self, from: reviewData(object))
    check(decoded.categoryStyles.isEmpty && decoded.records[0].tags.isEmpty,
          "missing legacy nested tags and missing/null/empty styles compose safely")
}
for value: Any in ["invalid", ["swift": 42]] {
    var object = decoderObject
    object["categoryStyles"] = value
    let decoded = try? JSONDecoder().decode(FocusState.self, from: reviewData(object))
    check(decoded == nil, "wrong-type styles are not silently accepted as valid state")
}
var asciiStyles = FocusState()
let asciiRecord = FocusRecord(id: UUID(), name: "ASCII", startedAt: base, endedAt: base,
    plannedSeconds: 60, completed: true, segments: [], tags: ["Swift"])
asciiStyles.records = [asciiRecord]
try asciiStyles.editRecord(id: asciiRecord.id, name: "ASCII", tags: ["sWIFT"], styleChanges: ["swift": "star"])
check(asciiStyles.records[0].tags == ["Swift"] && asciiStyles.categoryStyles[asciiStyles.records[0].category.lowercased()] == "star",
      "ASCII casing canonicalization preserves the icon lookup key")
let asciiRoundTrip = try JSONDecoder().decode(FocusState.self, from: JSONEncoder().encode(asciiStyles))
check(asciiRoundTrip.categoryStyles[asciiRoundTrip.records[0].category.lowercased()] == "star",
      "ASCII category override survives canonicalization and persistence")
print("PASS: \(checks) total checks including independent legacy decoding review")

// P26 (2026-09-29 external review): same-record lost-update guard. An editor snapshot
// that predates another window's save must be REFUSED, not silently revert that save.
var conflict = FocusState()
let sharedRec = FocusRecord(id: UUID(), name: "线性代数", startedAt: base, endedAt: base.addingTimeInterval(60),
    plannedSeconds: 60, completed: true, segments: [], tags: ["数学"])
conflict.records = [sharedRec]
let popoverSnapshot = conflict.records[0]
try conflict.editRecord(id: sharedRec.id, name: popoverSnapshot.name, tags: ["学习", "数学"], expected: popoverSnapshot)
check(conflict.records[0].tags == ["学习", "数学"], "an up-to-date snapshot still saves normally")
do { try conflict.editRecord(id: sharedRec.id, name: "只改名字", tags: popoverSnapshot.tags, expected: popoverSnapshot)
     fatalError("stale draft overwrote another window's tag change") }
catch RecordEditError.concurrentEdit { checks += 1 }
let windowSnapshot = conflict.records[0]
try conflict.editRecord(id: sharedRec.id, name: "作业改名", tags: windowSnapshot.tags, expected: windowSnapshot)
var staleNameCopy = popoverSnapshot
staleNameCopy.tags = windowSnapshot.tags
do { try conflict.editRecord(id: sharedRec.id, name: "再改一次", tags: windowSnapshot.tags, expected: staleNameCopy)
     fatalError("stale draft with an old name was accepted") }
catch RecordEditError.concurrentEdit { checks += 1 }
let freshSnapshot = conflict.records[0]
try conflict.editRecord(id: sharedRec.id, name: freshSnapshot.name, tags: freshSnapshot.tags,
                        styleChanges: ["学习": "globe"], expected: freshSnapshot)
check(conflict.categoryStyles["学习"] == "globe", "concurrent style-only saves pass the record guard")
do { try conflict.editRecord(id: sharedRec.id, name: "旧草稿", tags: popoverSnapshot.tags,
                              styleChanges: ["学习": "star"], expected: popoverSnapshot)
     fatalError("conflicting draft slipped through") }
catch RecordEditError.concurrentEdit { checks += 1 }
check(conflict.categoryStyles["学习"] == "globe" && conflict.records[0].name == "作业改名",
      "a refused edit changes neither the record nor the icon overrides")
try conflict.deleteRecord(id: sharedRec.id)
do { try conflict.editRecord(id: sharedRec.id, name: "x", tags: [], expected: freshSnapshot)
     fatalError("unknown record accepted") }
catch RecordEditError.missingRecord { checks += 1 }
check(RecordEditError.concurrentEdit.errorDescription?.isEmpty == false, "conflict error carries a presentable message")

// P25 rationale, domain level: pause() ticks first, so a 「取消专注」 click at the exact
// deadline COMPLETES the focus instead of pausing it. The dialog must not open in that
// case — cancel() guards on phase == .work and would silently keep the fresh record.
var exactDeadline = FocusState()
exactDeadline.startWork(name: "卡点", seconds: 10, at: base)
exactDeadline.pause(at: base.addingTimeInterval(10))
check(exactDeadline.phase == .workFinished && exactDeadline.records.count == 1,
      "pause at the exact deadline completes instead of pausing")
print("PASS: \(checks) total checks including same-record lost-update guard")

// allCategories (UI redesign handoff via Google Drive, contract completed locally
// 2026-09-30): the 「已有主分类」 menu lists ONLY tags that actually head some record.
var catState = FocusState()
catState.records = [
    FocusRecord(id: UUID(), name: "一", startedAt: base, endedAt: base, plannedSeconds: 60, completed: true, segments: [], tags: ["数学", "作业"]),
    FocusRecord(id: UUID(), name: "二", startedAt: base, endedAt: base, plannedSeconds: 60, completed: true, segments: [], tags: ["swift"]),
    FocusRecord(id: UUID(), name: "三", startedAt: base, endedAt: base, plannedSeconds: 60, completed: true, segments: [], tags: []),
]
check(!catState.allCategories.contains("作业") && !catState.allCategories.contains("未分类"),
      "allCategories excludes secondary tags and never offers 未分类 as a choice")
check(catState.allTags.contains("作业") && catState.allTags.contains("swift"),
      "allTags still carries secondary tags — the two menus keep distinct meanings")
try catState.editRecord(id: catState.records[2].id, name: "三", tags: ["SWIFT", "阅读"])
check(catState.allCategories.count == 2 && catState.allCategories.contains("swift"),
      "a retagged primary canonicalizes to the known spelling and dedupes case-insensitively")
try catState.editRecord(id: catState.records[2].id, name: "三", tags: ["科研"])
check(catState.allCategories.count == 3 && catState.allCategories.contains("科研"),
      "a genuinely new primary category joins the menu")
check(catState.allCategories == catState.allCategories.sorted { $0.localizedStandardCompare($1) == .orderedAscending },
      "allCategories is sorted the same way as allTags")
print("PASS: \(checks) total checks including primary-category menu contract")


// Todo list + focus linkage (2026-09-30): tasks persist independently from focus records.
// Completing a focus must NEVER auto-complete its task; the task checkmark is an explicit user action.
var todoState = FocusState()
let todoA = todoState.addTodo(title: "  阅读章节  ", at: base)!
let todoB = todoState.addTodo(title: "整理笔记", at: base.addingTimeInterval(1))!
let todoC = todoState.addTodo(title: "项目整理", at: base.addingTimeInterval(2))!
check(todoState.todos.map(\.title) == ["阅读章节", "整理笔记", "项目整理"],
      "todo titles are trimmed and preserve manual insertion order")
check(todoState.pendingTodos.count == 3, "new todos start unfinished")
todoState.moveTodo(id: todoC, before: todoA)
check(todoState.todos.map(\.id) == [todoC, todoA, todoB], "todo reorder is identity-based and stable")
todoState.renameTodo(id: todoA, title: "阅读第二章")
check(todoState.todos.first { $0.id == todoA }?.title == "阅读第二章", "todo rename persists the edited title")
todoState.startWork(name: "阅读第二章", seconds: 60, todoID: todoA, at: base)
todoState.tick(at: base.addingTimeInterval(60))
check(todoState.records.first?.todoID == todoA, "finished focus keeps the originating todo id")
check(todoState.seriesTodoID == todoA && todoState.activeTodoID == nil,
      "work completion keeps the series task but clears the per-round active link")
check(todoState.focusSeconds(forTodo: todoA) == 60, "todo aggregates linked focus duration")
check(todoState.todos.first { $0.id == todoA }?.isCompleted == false,
      "finishing a focus does not auto-complete the todo")

// Multi-round regression: work -> rest -> next work must keep attributing every round to
// the same task until the user ends the set, completes/deletes it, or explicitly switches.
todoState.startRest(seconds: 10, at: base.addingTimeInterval(61))
todoState.tick(at: base.addingTimeInterval(71))
check(todoState.phase == .restFinished && todoState.seriesTodoID == todoA,
      "rest completion preserves the current task series")
todoState.startWork(name: "阅读第二章", seconds: 60, at: base.addingTimeInterval(72))
check(todoState.activeTodoID == todoA && todoState.seriesTodoID == todoA,
      "next round inherits the series task without a new explicit todo id")
todoState.tick(at: base.addingTimeInterval(132))
check(todoState.records.prefix(2).allSatisfy { $0.todoID == todoA } &&
      todoState.focusSeconds(forTodo: todoA) == 120,
      "multiple rounds aggregate under one todo")
todoState.stop(at: base.addingTimeInterval(133))
check(todoState.phase == .idle && todoState.seriesTodoID == nil,
      "ending the set clears the carried todo context")

todoState.toggleTodo(id: todoA, at: base.addingTimeInterval(134))
check(todoState.todos.first { $0.id == todoA }?.isCompleted == true &&
      todoState.todos.first { $0.id == todoA }?.completedAt != nil,
      "todo completion is explicit and records a completion time")
todoState.toggleTodo(id: todoA, at: base.addingTimeInterval(135))
check(todoState.todos.first { $0.id == todoA }?.isCompleted == false &&
      todoState.todos.first { $0.id == todoA }?.completedAt == nil,
      "uncompleting a todo clears its completion time")
let todoEncoded = try JSONEncoder().encode(todoState)
let todoRoundTrip = try JSONDecoder().decode(FocusState.self, from: todoEncoded)
check(todoRoundTrip.todos == todoState.todos && todoRoundTrip.records.first?.todoID == todoA &&
      todoRoundTrip.seriesTodoID == nil,
      "todos, record linkage and cleared series context survive save/load")
var todoLegacyObject = try JSONSerialization.jsonObject(with: todoEncoded) as! [String: Any]
todoLegacyObject.removeValue(forKey: "todos")
todoLegacyObject.removeValue(forKey: "activeTodoID")
todoLegacyObject.removeValue(forKey: "seriesTodoID")
var todoLegacyRecords = todoLegacyObject["records"] as! [[String: Any]]
for index in todoLegacyRecords.indices { todoLegacyRecords[index].removeValue(forKey: "todoID") }
todoLegacyObject["records"] = todoLegacyRecords
let todoLegacyData = try JSONSerialization.data(withJSONObject: todoLegacyObject)
let todoLegacy = try JSONDecoder().decode(FocusState.self, from: todoLegacyData)
check(todoLegacy.todos.isEmpty && todoLegacy.activeTodoID == nil && todoLegacy.seriesTodoID == nil &&
      todoLegacy.records.allSatisfy { $0.todoID == nil },
      "pre-todo sessions.json files still decode with empty task state")
todoState.deleteTodo(id: todoB)
check(!todoState.todos.contains { $0.id == todoB }, "deleting a todo removes only that task")

// A pre-series saved state can still recover continuation from the newest linked record.
var preSeries = FocusState()
let legacySeriesTodo = preSeries.addTodo(title: "兼容任务", at: base)!
preSeries.startWork(name: "兼容任务", seconds: 30, todoID: legacySeriesTodo, at: base)
preSeries.tick(at: base.addingTimeInterval(30))
preSeries.startRest(seconds: 10, at: base.addingTimeInterval(31))
preSeries.tick(at: base.addingTimeInterval(41))
var preSeriesObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(preSeries)) as! [String: Any]
preSeriesObject.removeValue(forKey: "seriesTodoID")
let recoveredSeries = try JSONDecoder().decode(FocusState.self, from: JSONSerialization.data(withJSONObject: preSeriesObject))
check(recoveredSeries.phase == .restFinished && recoveredSeries.seriesTodoID == legacySeriesTodo,
      "pre-series rest state infers continuation from the newest linked focus")

// Completing a task between rounds stops continuation without rewriting the focus record
// that just finished.
var completionBreak = FocusState()
let completionTodo = completionBreak.addTodo(title: "完成后停止", at: base)!
completionBreak.startWork(name: "完成后停止", seconds: 10, todoID: completionTodo, at: base)
completionBreak.tick(at: base.addingTimeInterval(10))
completionBreak.toggleTodo(id: completionTodo, at: base.addingTimeInterval(11))
check(completionBreak.seriesTodoID == nil && completionBreak.records.first?.todoID == completionTodo,
      "completing a todo stops future inheritance but keeps finished history linked")

// Deleting the task linked to an in-progress focus must clear both live and series links.
// Otherwise the record written at completion would persist a dangling todoID.
var activeTodoState = FocusState()
let activeTodo = activeTodoState.addTodo(title: "临时任务", at: base)!
activeTodoState.startWork(name: "临时任务", seconds: 60, todoID: activeTodo, at: base)
check(activeTodoState.phase == .work && activeTodoState.activeTodoID == activeTodo &&
      activeTodoState.seriesTodoID == activeTodo,
      "starting from a todo records the live and series task association")
activeTodoState.deleteTodo(id: activeTodo)
check(activeTodoState.phase == .work && activeTodoState.activeTodoID == nil && activeTodoState.seriesTodoID == nil,
      "deleting the active todo clears task links without interrupting focus")
activeTodoState.tick(at: base.addingTimeInterval(60))
check(activeTodoState.records.first?.todoID == nil,
      "a focus completed after its todo was deleted does not persist a dangling todo id")
print("PASS: \(checks) total checks including todo persistence and multi-round linkage")

// Skipping rest must keep the set: rounds, carried task and long-rest schedule survive,
// and nothing is recorded for the skipped break.
var skip = FocusState()
let skipTodo = skip.addTodo(title: "机械原理作业", at: base)!
skip.startWork(name: "机械原理作业", seconds: 60, todoID: skipTodo, at: base)
skip.tick(at: base.addingTimeInterval(60))
check(skip.phase == .workFinished && skip.rounds == 1, "skip fixture finishes one round")
skip.skipRest(at: base.addingTimeInterval(61))
check(skip.phase == .restFinished && skip.rounds == 1 && skip.seriesTodoID == skipTodo && skip.records.count == 1,
      "skipping rest from the reminder keeps the set and records nothing")
skip.startWork(name: "机械原理作业", seconds: 60, at: base.addingTimeInterval(62))
skip.tick(at: base.addingTimeInterval(122))
check(skip.rounds == 2 && skip.records.prefix(2).allSatisfy { $0.todoID == skipTodo },
      "the round after a skipped rest continues the same task and round count")
skip.startRest(seconds: 300, at: base.addingTimeInterval(123))
skip.pause(at: base.addingTimeInterval(150))
skip.skipRest(at: base.addingTimeInterval(151))
check(skip.phase == .restFinished && !skip.paused && skip.deadline == nil && skip.rounds == 2 &&
      skip.seriesTodoID == skipTodo,
      "skipping a running or paused rest lands in the ready-for-next-round state")
check(skip.records.reduce(0) { $0 + $1.seconds } == 120, "skipped rest never adds focus time")
var skipIdle = FocusState()
skipIdle.skipRest(at: base)
check(skipIdle.phase == .idle, "skipRest is a no-op outside rest phases")
skipIdle.startWork(name: "专注中", seconds: 60, at: base)
skipIdle.skipRest(at: base.addingTimeInterval(10))
check(skipIdle.phase == .work, "skipRest never interrupts a running focus")

// Start-time tags: free focus writes its draft tags; a task start writes the task's tags.
var tagged = FocusState()
tagged.records = [FocusRecord(id: UUID(), name: "旧", startedAt: base, endedAt: base.addingTimeInterval(60),
                              plannedSeconds: 60, completed: true,
                              segments: [FocusSegment(start: base, end: base.addingTimeInterval(60))],
                              tags: ["学习"])]
tagged.setDraftTags([" 学习 ", "复习", "学习"])
check(tagged.draftTags == ["学习", "复习"], "draft tags are trimmed and deduplicated")
tagged.startWork(name: "自由专注", seconds: 60, tags: tagged.draftTags, at: base.addingTimeInterval(100))
tagged.tick(at: base.addingTimeInterval(160))
check(tagged.records.first?.tags == ["学习", "复习"] && tagged.records.first?.category == "学习",
      "free focus records the tags chosen before starting; first tag is the category")
check(tagged.activeTags.isEmpty && tagged.draftTags == ["学习", "复习"],
      "draft tags stay selected for the next free focus")
tagged.stop(at: base.addingTimeInterval(161))
let taggedTodo = tagged.addTodo(title: "画图", at: base)!
tagged.setTodoTags(id: taggedTodo, tags: ["制图", "学习"])
tagged.startWork(name: "画图", seconds: 60, todoID: taggedTodo, at: base.addingTimeInterval(200))
tagged.tick(at: base.addingTimeInterval(260))
check(tagged.records.first?.tags == ["制图", "学习"] && tagged.records.first?.todoID == taggedTodo,
      "a task start inherits the task's tags")
tagged.stop(at: base.addingTimeInterval(261))
tagged.startWork(name: "大小写", seconds: 60, tags: ["学习".uppercased(), "ENGLISH"], at: base.addingTimeInterval(300))
tagged.stop(at: base.addingTimeInterval(330))
check(tagged.records.first?.tags.contains("ENGLISH") == true, "new start tags keep their spelling")
var canonical = FocusState()
canonical.records = [FocusRecord(id: UUID(), name: "旧", startedAt: base, endedAt: base.addingTimeInterval(60),
                                 plannedSeconds: 60, completed: true,
                                 segments: [FocusSegment(start: base, end: base.addingTimeInterval(60))],
                                 tags: ["English"])]
canonical.startWork(name: "背单词", seconds: 60, tags: ["english"], at: base.addingTimeInterval(100))
canonical.stop(at: base.addingTimeInterval(130))
check(canonical.records.first?.tags == ["English"], "start tags reuse the existing spelling of a category")
check(canonical.knownTags == ["English"], "knownTags dedupes record tags case-insensitively")
var cancelled = FocusState()
cancelled.startWork(name: "放弃", seconds: 60, tags: ["临时"], at: base)
cancelled.cancel(at: base.addingTimeInterval(5))
check(cancelled.activeTags.isEmpty && cancelled.records.isEmpty, "cancel discards the active tags")

// Sticky current task: survives ending the set, cleared by completion/deletion/free focus.
var sticky = FocusState()
let stickyA = sticky.addTodo(title: "任务 A", at: base)!
let stickyB = sticky.addTodo(title: "任务 B", at: base)!
sticky.selectCurrentTodo(stickyA)
check(sticky.currentTodo?.id == stickyA, "selecting a task makes it current")
sticky.startWork(name: "任务 A", seconds: 60, todoID: sticky.currentTodoID, at: base)
sticky.tick(at: base.addingTimeInterval(60))
sticky.stop(at: base.addingTimeInterval(61))
check(sticky.currentTodoID == stickyA && sticky.seriesTodoID == nil,
      "ending the set keeps the current task while clearing the set context")
let stickyRoundTrip = try JSONDecoder().decode(FocusState.self, from: JSONEncoder().encode(sticky))
check(stickyRoundTrip.currentTodoID == stickyA, "current task survives save/load")
sticky.startWork(name: "任务 A", seconds: 60, todoID: stickyA, at: base.addingTimeInterval(100))
sticky.tick(at: base.addingTimeInterval(160))
sticky.startRest(seconds: 10, at: base.addingTimeInterval(161))
sticky.skipRest(at: base.addingTimeInterval(162))
sticky.selectCurrentTodo(nil)
check(sticky.currentTodoID == nil && sticky.seriesTodoID == nil,
      "switching to free focus between rounds drops the carried task")
sticky.startWork(name: "自由", seconds: 60, at: base.addingTimeInterval(163))
check(sticky.activeTodoID == nil, "the next round after choosing free focus is unlinked")
sticky.selectCurrentTodo(stickyB)
check(sticky.currentTodoID == stickyB && sticky.activeTodoID == nil,
      "changing the current task mid-focus never relinks the running work")
sticky.stop(at: base.addingTimeInterval(170))
sticky.toggleTodo(id: stickyB, at: base.addingTimeInterval(171))
check(sticky.currentTodoID == nil, "completing the current task clears it")
sticky.selectCurrentTodo(stickyB)
check(sticky.currentTodoID == nil, "a completed task cannot become current")
sticky.selectCurrentTodo(stickyA)
sticky.deleteTodo(id: stickyA)
check(sticky.currentTodoID == nil && sticky.currentTodo == nil, "deleting the current task clears it")

// Legacy files: no tags on todos, no currentTodoID / draftTags / activeTags keys.
var legacyNew = FocusState()
_ = legacyNew.addTodo(title: "旧待办", at: base)
var legacyNewObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacyNew)) as! [String: Any]
for key in ["currentTodoID", "draftTags", "activeTags"] { legacyNewObject.removeValue(forKey: key) }
var legacyTodos = legacyNewObject["todos"] as! [[String: Any]]
for index in legacyTodos.indices { legacyTodos[index].removeValue(forKey: "tags") }
legacyNewObject["todos"] = legacyTodos
let legacyNewDecoded = try JSONDecoder().decode(FocusState.self, from: JSONSerialization.data(withJSONObject: legacyNewObject))
check(legacyNewDecoded.todos.first?.tags == [] && legacyNewDecoded.currentTodoID == nil &&
      legacyNewDecoded.draftTags.isEmpty && legacyNewDecoded.activeTags.isEmpty,
      "pre-current-task sessions.json files decode with empty task tags and selections")
let (parsedTitle, parsedTags) = FocusTodo.parseInput("完成机械原理作业 #学习 #期中复习")
check(parsedTitle == "完成机械原理作业" && parsedTags == ["学习", "期中复习"],
      "parseInput extracts title and normalized tags")
let (plainTitle, plainTags) = FocusTodo.parseInput("  纯任务名称  ")
check(plainTitle == "纯任务名称" && plainTags.isEmpty, "parseInput works without tags")
let (tagOnlyTitle, tagOnlyTags) = FocusTodo.parseInput("#仅标签")
check(tagOnlyTitle == "#仅标签" && tagOnlyTags == ["仅标签"], "parseInput preserves standalone tag title fallback")

// FocusProject: CRUD, subtask affiliation, tag inheritance, project-level focus seconds aggregation and legacy compatibility.
var projState = FocusState()
let projA = projState.addProject(name: "Robomaster校内赛", tags: ["竞赛"], color: "red", at: base)!
let projB = projState.addProject(name: "材料力学", tags: ["专业课"], color: "blue", at: base)!
check(projState.projects.count == 2, "projects can be added")
check(projState.project(for: projA)?.name == "Robomaster校内赛", "project(for:) looks up project by UUID")
check(projState.project(for: projA)?.tags == ["竞赛"], "project stores its primary tag")
check(projState.knownTags.contains("竞赛") && projState.knownTags.contains("专业课"), "knownTags includes project tags")

projState.updateProject(id: projA, name: "Robomaster 2026", tags: ["竞赛", "科创"])
check(projState.project(for: projA)?.name == "Robomaster 2026" && projState.project(for: projA)?.tags == ["竞赛", "科创"],
      "project can be updated with new name and tags")
projState.toggleProjectArchived(id: projB)
check(projState.project(for: projB)?.isArchived == true, "project can be archived")

// Subtask tag inheritance & merging:
// 1. Subtask with child tag merges with parent project tags: ["竞赛", "科创", "机械"]
let subtaskA1 = projState.addTodo(title: "底盘机械设计", tags: ["机械"], projectID: projA, at: base)!
check(projState.todos.first { $0.id == subtaskA1 }?.tags == ["竞赛", "科创", "机械"],
      "subtask with own tags merges parent project tags as prefix")

// 2. Subtask without tags automatically inherits parent project tags
let subtaskA2 = projState.addTodo(title: "采购螺丝", projectID: projA, at: base)!
check(projState.todos.first { $0.id == subtaskA2 }?.tags == ["竞赛", "科创"],
      "subtask without tags automatically inherits parent project tags")

let subtaskLoose = projState.addTodo(title: "英语单词", at: base)!
check(projState.todos.first { $0.id == subtaskLoose }?.tags.isEmpty == true, "loose todo starts without tags")

// 3. Assigning untagged loose todo to project inherits project's tags
projState.setTodoProject(todoID: subtaskLoose, projectID: projB)
check(projState.todos.first { $0.id == subtaskLoose }?.projectID == projB &&
      projState.todos.first { $0.id == subtaskLoose }?.tags == ["专业课"],
      "assigning untagged loose todo to project inherits target project's tags")

// Focus on subtaskA1: record gets both todoID, projectID, and inherited tags (with parent category first)
projState.startWork(name: "底盘机械设计", seconds: 120, todoID: subtaskA1, at: base)
projState.tick(at: base.addingTimeInterval(120))
projState.stop(at: base.addingTimeInterval(121))
let recA1 = projState.records.first!
check(recA1.todoID == subtaskA1 && recA1.projectID == projA, "record inherits both todoID and projectID")
check(recA1.tags == ["竞赛", "科创", "机械"], "record inherits merged project and subtask tags")
check(projState.focusSeconds(forTodo: subtaskA1) == 120, "subtask focusSeconds records 120s")
check(projState.focusSeconds(forProject: projA) == 120, "project focusSeconds includes subtask time")

// Focus on subtaskA2: project aggregation sums up both subtasks
projState.startWork(name: "采购螺丝", seconds: 60, todoID: subtaskA2, at: base.addingTimeInterval(200))
projState.tick(at: base.addingTimeInterval(260))
projState.stop(at: base.addingTimeInterval(261))
check(projState.focusSeconds(forProject: projA) == 180, "project focusSeconds aggregates all subtasks")
check(projState.focusSeconds(forProject: projB) == 0, "unrelated project focusSeconds stays 0")

// Deleting a project leaves its subtasks intact with projectID = nil (safe detachment)
projState.deleteProject(id: projA)
check(projState.projects.count == 1 && projState.project(for: projA) == nil, "project is deleted")
check(projState.todos.filter { $0.id == subtaskA1 || $0.id == subtaskA2 }.allSatisfy { $0.projectID == nil },
      "subtasks of deleted project detach cleanly into loose todos rather than being deleted")

// Serialization roundtrip with projects and project tags
var projRoundTripState = FocusState()
let roundProjID = projRoundTripState.addProject(name: "毕业论文", tags: ["学术"], at: base)!
_ = projRoundTripState.addTodo(title: "开题报告", projectID: roundProjID, at: base)
let roundTripDecoded = try JSONDecoder().decode(FocusState.self, from: JSONEncoder().encode(projRoundTripState))
check(roundTripDecoded.projects.first?.name == "毕业论文" &&
      roundTripDecoded.projects.first?.tags == ["学术"] &&
      roundTripDecoded.todos.first?.projectID == roundProjID &&
      roundTripDecoded.todos.first?.tags == ["学术"],
      "projects and subtask affiliations and tags survive serialization roundtrip")

// Compatibility: Project JSON without 'tags' (build 5 format) decodes safely with empty tags array
var legacyProjectWithoutTags = try JSONSerialization.jsonObject(with: JSONEncoder().encode(projRoundTripState)) as! [String: Any]
var legacyProjectsList = legacyProjectWithoutTags["projects"] as! [[String: Any]]
for i in legacyProjectsList.indices { legacyProjectsList[i].removeValue(forKey: "tags") }
legacyProjectWithoutTags["projects"] = legacyProjectsList
let legacyProjDecoded = try JSONDecoder().decode(FocusState.self, from: JSONSerialization.data(withJSONObject: legacyProjectWithoutTags))
check(legacyProjDecoded.projects.first?.name == "毕业论文" &&
      legacyProjDecoded.projects.first?.tags.isEmpty == true,
      "build-5 sessions.json without project tags decodes with empty tags array")

// Legacy sessions.json without projects decodes with empty array
var legacyWithoutProjects = try JSONSerialization.jsonObject(with: JSONEncoder().encode(projRoundTripState)) as! [String: Any]
legacyWithoutProjects.removeValue(forKey: "projects")
var legacyTodosList = legacyWithoutProjects["todos"] as! [[String: Any]]
for i in legacyTodosList.indices { legacyTodosList[i].removeValue(forKey: "projectID") }
legacyWithoutProjects["todos"] = legacyTodosList
let legacyDecodedState = try JSONDecoder().decode(FocusState.self, from: JSONSerialization.data(withJSONObject: legacyWithoutProjects))
check(legacyDecodedState.projects.isEmpty && legacyDecodedState.todos.first?.projectID == nil,
      "pre-projects sessions.json decodes with empty projects and nil subtask projectID")

print("PASS: \(checks) total checks including project hierarchy, tag inheritance, subtask aggregation and legacy compatibility")

// A task can move, but a record with historical project ownership must not move
// with it or be counted in both projects. A record without project ownership keeps
// none: inferring it from the task's *current* project would retroactively count
// pre-move sessions for the destination.
var moved = FocusState()
let originalProject = moved.addProject(name: "QA PROJECT A", at: base)!
let destinationProject = moved.addProject(name: "QA PROJECT B", at: base)!
let movedTask = moved.addTodo(title: "QA TASK", projectID: originalProject, at: base)!
moved.startWork(name: "QA FOCUS", seconds: 60, todoID: movedTask, at: base)
moved.tick(at: base.addingTimeInterval(60))
moved.setTodoProject(todoID: movedTask, projectID: destinationProject)
check(moved.focusSeconds(forProject: originalProject) == 60 && moved.focusSeconds(forProject: destinationProject) == 0,
      "moving a task preserves historical ownership without double counting")
moved.setTodoProject(todoID: movedTask, projectID: nil)
check(moved.focusSeconds(forProject: originalProject) == 60 && moved.focusSeconds(forProject: destinationProject) == 0,
      "detaching a task does not erase recorded project time")
moved.setTodoProject(todoID: movedTask, projectID: destinationProject)
let legacyProjectRecord = FocusRecord(id: UUID(), name: "QA LEGACY", startedAt: base, endedAt: base.addingTimeInterval(45),
    plannedSeconds: 45, completed: true, segments: [FocusSegment(start: base, end: base.addingTimeInterval(45))],
    todoID: movedTask)
moved.records.append(legacyProjectRecord)
let movedRoundTrip = try JSONDecoder().decode(FocusState.self, from: JSONEncoder().encode(moved))
check(movedRoundTrip.focusSeconds(forProject: originalProject) == 60 && movedRoundTrip.focusSeconds(forProject: destinationProject) == 0,
      "a record without project ownership is never attributed retroactively")
moved.stop(at: base.addingTimeInterval(61))
moved.startWork(name: "QA AFTER MOVE", seconds: 60, todoID: movedTask, at: base.addingTimeInterval(100))
moved.tick(at: base.addingTimeInterval(160))
check(moved.focusSeconds(forProject: destinationProject) == 60,
      "work recorded after the move carries the destination project")
moved.deleteTodo(id: movedTask)
check(moved.focusSeconds(forProject: originalProject) == 60,
      "deleting a task preserves its recorded project ownership")

// Old/file-exchanged records can contain equivalent primary tags even though
// new work already reuses canonical spelling. Every period and day must agree.
let aliasStart = day(2026, 10, 11, 9)
for (canonical, alias) in [("Straße", "STRASSE"), ("ΟΣ", "ος"), ("École", "e\u{301}COLE")] {
    let aliasRecords = [statsRecord(aliasStart, aliasStart.addingTimeInterval(60), tags: [canonical]),
                        statsRecord(aliasStart.addingTimeInterval(120), aliasStart.addingTimeInterval(240), tags: [alias])]
    var aliasState = FocusState()
    aliasState.records = try JSONDecoder().decode([FocusRecord].self, from: JSONEncoder().encode(aliasRecords))
    check(aliasState.allCategories.count == 1, "equivalent Unicode categories are deduplicated: \(canonical)")
    for period in FocusPeriod.allCases {
        let all = FocusSummary(records: aliasState.records, period: period, date: aliasStart)
        let selected = FocusSummary(records: aliasState.records, period: period, date: aliasStart, category: alias)
        check(all.categories.count == 1 && all.categories[0].seconds == 180 && selected.seconds == 180,
              "Unicode aggregation and filtering agree: \(canonical) \(period)")
        check(all.days.reduce(0) { $0 + $1.seconds } == 180 && all.days.flatMap(\.categories).count == 1,
              "daily breakdown does not fork Unicode categories: \(canonical) \(period)")
    }
}
check(!FocusRecord.sameTag("İ", "i") && !FocusRecord.sameTag("Ａ", "A"),
      "category identity preserves distinct diacritics and character widths")
check(FocusRecord.togglingTag("STRASSE", in: ["Straße", "阅读"]) == ["阅读"],
      "tag toggle removes an equivalent Unicode alias while keeping other tags")
check(FocusRecord.togglingTag("  学习  ", in: ["阅读"]) == ["阅读", "学习"],
      "tag toggle trims a new selection and keeps the primary tag order")

do {
    // Legacy FocusProject JSON with only isArchived decodes into isCompleted and re-encodes both flags
    let legacyProjectJSON = """
    {"id":"00000000-0000-0000-0000-000000000111","name":"旧归档项目","tags":["专业课"],"isArchived":true,"createdAt":0}
    """.data(using: .utf8)!
    let decodedLegacyProj = try JSONDecoder().decode(FocusProject.self, from: legacyProjectJSON)
    check(decodedLegacyProj.isCompleted && decodedLegacyProj.isArchived && decodedLegacyProj.completedAt == nil,
          "legacy isArchived project decodes as completed")
    let reencodedObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(decodedLegacyProj)) as! [String: Any]
    check((reencodedObject["isCompleted"] as? Bool) == true && (reencodedObject["isArchived"] as? Bool) == true,
          "re-encoded FocusProject writes both isCompleted and isArchived")

    // Completing a project hides its subtasks from pendingTodos & currentTodo losslessly,
    // preserves running activeTodoID, and restores exact checklist state when reopened.
    var pState = FocusState()
    let projID = pState.addProject(name: "电工学", tags: ["课程"], at: base)!
    let subDone = pState.addTodo(title: "已完成子任务", projectID: projID, at: base)!
    let subPending = pState.addTodo(title: "待学子任务", projectID: projID, at: base)!
    pState.toggleTodo(id: subDone, at: base)
    pState.selectCurrentTodo(subPending)
    pState.startWork(name: "[电工学] · 待学子任务", seconds: 60, todoID: subPending, at: base)

    let completedAt = base.addingTimeInterval(30)
    pState.toggleProjectCompleted(id: projID, at: completedAt)
    check(pState.project(for: projID)?.isCompleted == true &&
          pState.project(for: projID)?.isArchived == true &&
          pState.project(for: projID)?.completedAt == completedAt,
          "toggleProjectCompleted marks project completed with timestamp")
    check(pState.todos.first { $0.id == subPending }?.isCompleted == false &&
          pState.todos.first { $0.id == subDone }?.isCompleted == true,
          "completing project leaves subtask completion flags untouched")
    check(pState.pendingTodos.isEmpty && pState.currentTodo == nil &&
          pState.currentTodoID == nil && pState.seriesTodoID == nil &&
          pState.activeTodoID == subPending,
          "completing project hides subtasks and clears next-round selection while keeping running activeTodoID")
    pState.selectCurrentTodo(subPending)
    check(pState.currentTodoID == nil, "cannot select subtask belonging to completed project")

    pState.tick(at: base.addingTimeInterval(60))
    pState.stop(at: base.addingTimeInterval(61))
    check(pState.records.first?.projectID == projID && pState.records.first?.todoID == subPending,
          "running session still records project and task ownership after project completion")

    pState.toggleProjectCompleted(id: projID, at: base.addingTimeInterval(100))
    check(pState.project(for: projID)?.isCompleted == false &&
          pState.project(for: projID)?.completedAt == nil &&
          pState.pendingTodos.map(\.id) == [subPending],
          "reopening project clears completedAt and restores unfinished subtasks cleanly")
    pState.selectCurrentTodo(subPending)
    check(pState.currentTodo?.id == subPending, "reopened project's subtask can be selected again")

    // Cross-group relocateTodo & clearCompletedLooseTodos
    let looseTodo = pState.addTodo(title: "散装练习", at: base)!
    let looseDone = pState.addTodo(title: "已勾散装", at: base)!
    pState.toggleTodo(id: looseDone, at: base)

    pState.relocateTodo(id: looseTodo, toProject: projID, before: subPending)
    check(pState.todos.first { $0.id == looseTodo }?.projectID == projID &&
          pState.todos.first { $0.id == looseTodo }?.tags == ["课程"],
          "relocating untagged loose todo into project inherits project tags")
    let orderedIDs = pState.todos.filter { $0.projectID == projID }.map(\.id)
    check(orderedIDs == [subDone, looseTodo, subPending],
          "relocateTodo respects before target ordering inside project")

    pState.relocateTodo(id: subPending, toProject: nil, before: looseDone)
    check(pState.todos.first { $0.id == subPending }?.projectID == nil &&
          pState.todos.first { $0.id == subPending }?.tags == ["课程"],
          "relocating subtask out to loose todos detaches projectID while keeping tags")
    let looseOrdered = pState.todos.filter { $0.projectID == nil }.map(\.id)
    check(looseOrdered == [subPending, looseDone],
          "relocateTodo places detached task before target loose todo")

    pState.clearCompletedLooseTodos()
    check(!pState.todos.contains { $0.id == looseDone } &&
          pState.todos.contains { $0.id == subPending } &&
          pState.todos.contains { $0.id == subDone },
          "clearCompletedLooseTodos removes only completed loose todos")
}

// B1-1 regression: switching currentTodoID during .work and completing/deleting B (or B's project)
// must never leave old A as a ghost seriesTodoID for the next round.
do {
    var ghost = FocusState()
    let projB = ghost.addProject(name: "项目B", tags: ["工程"], at: base)!
    let todoA = ghost.addTodo(title: "任务 A", tags: ["学习"], at: base)!
    let todoB = ghost.addTodo(title: "任务 B", projectID: projB, at: base)!
    let todoC = ghost.addTodo(title: "任务 C", at: base)!

    // 1) Switch A -> B during .work, then complete B
    ghost.selectCurrentTodo(todoA)
    ghost.startWork(name: "任务 A", seconds: 60, todoID: todoA, at: base)
    ghost.selectCurrentTodo(todoB)
    check(ghost.activeTodoID == todoA && ghost.currentTodoID == todoB,
          "selecting B during work A keeps activeTodoID on A and moves currentTodoID to B")
    ghost.toggleTodo(id: todoB, at: base.addingTimeInterval(10))
    check(ghost.currentTodoID == nil && ghost.seriesTodoID == nil && ghost.activeTodoID == todoA,
          "completing switched task B during work clears seriesTodoID without touching activeTodoID")
    ghost.tick(at: base.addingTimeInterval(60))
    check(ghost.records.first?.todoID == todoA && ghost.seriesTodoID == nil,
          "completed work A still attributes to A while next-round series stays clear")
    ghost.startRest(seconds: 10, at: base.addingTimeInterval(61))
    ghost.tick(at: base.addingTimeInterval(71))
    ghost.startWork(name: "", seconds: 60, todoID: nil, tags: [], at: base.addingTimeInterval(72))
    ghost.tick(at: base.addingTimeInterval(132))
    check(ghost.records.first?.name == "未命名专注" && ghost.records.first?.todoID == nil,
          "next round with empty name after B completion does not ghost-bind to A")
    ghost.stop(at: base.addingTimeInterval(133))

    // 2) Switch A -> C during .work, then delete C
    ghost.selectCurrentTodo(todoA)
    ghost.startWork(name: "任务 A", seconds: 60, todoID: todoA, at: base.addingTimeInterval(200))
    ghost.selectCurrentTodo(todoC)
    ghost.deleteTodo(id: todoC)
    check(ghost.currentTodoID == nil && ghost.seriesTodoID == nil && ghost.activeTodoID == todoA,
          "deleting switched task C during work clears seriesTodoID while keeping activeTodoID")
    ghost.tick(at: base.addingTimeInterval(260))
    ghost.startRest(seconds: 10, at: base.addingTimeInterval(261))
    ghost.tick(at: base.addingTimeInterval(271))
    ghost.startWork(name: "自由手写", seconds: 60, todoID: nil, tags: [], at: base.addingTimeInterval(272))
    ghost.tick(at: base.addingTimeInterval(332))
    check(ghost.records.first?.name == "自由手写" && ghost.records.first?.todoID == nil,
          "next round after deleting switched task C stays free focus")
    ghost.stop(at: base.addingTimeInterval(333))

    // 3) Switch A -> B (reopened) during .work, then complete projB
    ghost.toggleTodo(id: todoB, at: base.addingTimeInterval(400)) // uncomplete B
    ghost.selectCurrentTodo(todoA)
    ghost.startWork(name: "任务 A", seconds: 60, todoID: todoA, at: base.addingTimeInterval(410))
    ghost.selectCurrentTodo(todoB)
    ghost.toggleProjectCompleted(id: projB, at: base.addingTimeInterval(420))
    check(ghost.currentTodoID == nil && ghost.seriesTodoID == nil && ghost.activeTodoID == todoA,
          "completing switched task B's project during work clears seriesTodoID while keeping activeTodoID")
    ghost.tick(at: base.addingTimeInterval(470))
    ghost.startRest(seconds: 10, at: base.addingTimeInterval(471))
    ghost.tick(at: base.addingTimeInterval(481))
    ghost.startWork(name: "", seconds: 60, todoID: nil, tags: [], at: base.addingTimeInterval(482))
    check(ghost.activeTodoID == nil && ghost.seriesTodoID == nil,
          "next round after project completion does not inherit A")
    ghost.stop(at: base.addingTimeInterval(500))

    // 4) Switching to free focus (nil) during .work clears carried series without breaking running work
    ghost.selectCurrentTodo(todoA)
    ghost.startWork(name: "任务 A", seconds: 60, todoID: todoA, at: base.addingTimeInterval(600))
    ghost.selectCurrentTodo(nil)
    check(ghost.currentTodoID == nil && ghost.seriesTodoID == nil && ghost.activeTodoID == todoA,
          "selecting free focus mid-work clears seriesTodoID while preserving activeTodoID")
    ghost.tick(at: base.addingTimeInterval(660))
    ghost.startRest(seconds: 10, at: base.addingTimeInterval(661))
    ghost.tick(at: base.addingTimeInterval(671))
    ghost.startWork(name: "", seconds: 60, todoID: nil, tags: [], at: base.addingTimeInterval(672))
    check(ghost.activeTodoID == nil && ghost.records.first?.todoID == todoA,
          "after mid-work switch to free focus, running round keeps A and next round is free")
    ghost.stop(at: base.addingTimeInterval(680))

    // 5) startWork fallback ignores stale/completed/completed-project seriesTodoID and explicit manual/empty free focus
    var stale = FocusState()
    let staleProj = stale.addProject(name: "归档项目", at: base)!
    let staleTodo = stale.addTodo(title: "完成任务", projectID: staleProj, at: base)!
    stale.phase = .restFinished
    stale.seriesTodoID = staleTodo
    stale.toggleProjectCompleted(id: staleProj, at: base) // clears seriesTodoID normally
    stale.seriesTodoID = staleTodo // simulate legacy decoded state with completed project
    stale.startWork(name: "[归档项目] · 完成任务", seconds: 60, todoID: nil, at: base.addingTimeInterval(10))
    check(stale.activeTodoID == nil && stale.seriesTodoID == nil,
          "startWork ignores seriesTodoID belonging to a completed project")
    stale.stop(at: base.addingTimeInterval(20))

    stale.toggleProjectCompleted(id: staleProj, at: base.addingTimeInterval(30))
    let deletedID = UUID()
    stale.phase = .restFinished
    stale.seriesTodoID = deletedID
    stale.startWork(name: "已删任务", seconds: 60, todoID: nil, at: base.addingTimeInterval(40))
    check(stale.activeTodoID == nil && stale.seriesTodoID == nil,
          "startWork ignores nonexistent seriesTodoID")
    stale.stop(at: base.addingTimeInterval(50))

    // Valid seriesTodoID still continues across rest when name matches, but NOT for empty/manual free focus
    stale.phase = .restFinished
    stale.seriesTodoID = staleTodo
    stale.startWork(name: "", seconds: 60, todoID: nil, tags: [], at: base.addingTimeInterval(60))
    check(stale.activeTodoID == nil && stale.seriesTodoID == nil && stale.name == "未命名专注",
          "explicit empty free focus never inherits seriesTodoID")
    stale.stop(at: base.addingTimeInterval(70))

    stale.phase = .restFinished
    stale.seriesTodoID = staleTodo
    stale.startWork(name: "临时手写", seconds: 60, todoID: nil, tags: [], at: base.addingTimeInterval(80))
    check(stale.activeTodoID == nil && stale.seriesTodoID == nil,
          "explicit manual free focus never inherits seriesTodoID")
    stale.stop(at: base.addingTimeInterval(90))

    stale.phase = .restFinished
    stale.seriesTodoID = staleTodo
    stale.startWork(name: "[归档项目] · 完成任务", seconds: 60, todoID: nil, at: base.addingTimeInterval(100))
    check(stale.activeTodoID == staleTodo && stale.seriesTodoID == staleTodo,
          "valid active seriesTodoID still continues across rest when continuing the task")
}

// B2-3 regression: FocusRestKind persistence, backward compatibility, and lifecycle clearing
do {
    var restState = FocusState()
    restState.startWork(name: "长休测试", seconds: 60, at: base)
    restState.tick(at: base.addingTimeInterval(60))
    restState.startRest(seconds: 900, kind: .long, at: base.addingTimeInterval(61))
    check(restState.phase == .rest && restState.restKind == .long,
          "startRest stores explicit .long restKind")

    // Survives pause, resume, encode/decode, and recover while in .rest
    restState.pause(at: base.addingTimeInterval(120))
    check(restState.phase == .rest && restState.paused && restState.restKind == .long,
          "pausing an active rest preserves restKind")
    restState.resume(at: base.addingTimeInterval(150))
    restState.checkpoint = base.addingTimeInterval(200)
    let restEncoded = try JSONEncoder().encode(restState)
    var restDecoded = try JSONDecoder().decode(FocusState.self, from: restEncoded)
    check(restDecoded.restKind == .long, "restKind persists across Codable round-trip")
    restDecoded.recover()
    check(restDecoded.phase == .rest && restDecoded.paused && restDecoded.restKind == .long,
          "recover() preserves restKind when resuming paused at checkpoint inside rest")

    // Backward compatibility: legacy .rest JSON without restKind decodes cleanly with nil
    var legacyRestObj = try JSONSerialization.jsonObject(with: restEncoded) as! [String: Any]
    legacyRestObj.removeValue(forKey: "restKind")
    let legacyRestDecoded = try JSONDecoder().decode(FocusState.self, from: JSONSerialization.data(withJSONObject: legacyRestObj))
    check(legacyRestDecoded.phase == .rest && legacyRestDecoded.restKind == nil,
          "legacy .rest state without restKind decodes safely as nil")

    // Clearing on natural completion (tick)
    var completeRest = restState
    completeRest.tick(at: base.addingTimeInterval(1200))
    check(completeRest.phase == .restFinished && completeRest.restKind == nil,
          "completing rest via tick clears restKind")

    // Clearing on recover() when checkpoint already passed deadline
    var expiredRecover = restState
    expiredRecover.checkpoint = base.addingTimeInterval(1200)
    expiredRecover.recover()
    check(expiredRecover.phase == .restFinished && expiredRecover.restKind == nil,
          "recover() past rest deadline completes rest and clears restKind")

    // Clearing on skipRest
    var skippedRest = restState
    skippedRest.skipRest(at: base.addingTimeInterval(200))
    check(skippedRest.phase == .restFinished && skippedRest.restKind == nil,
          "skipRest clears restKind")

    // Clearing on stop
    var stoppedRest = restState
    stoppedRest.stop(at: base.addingTimeInterval(200))
    check(stoppedRest.phase == .idle && stoppedRest.restKind == nil,
          "stop clears restKind")

    // Clearing on startWork and cancel
    skippedRest.startWork(name: "下一轮", seconds: 60, at: base.addingTimeInterval(210))
    check(skippedRest.phase == .work && skippedRest.restKind == nil,
          "startWork keeps restKind cleared")
    skippedRest.restKind = .short // defensive guard check
    skippedRest.cancel(at: base.addingTimeInterval(220))
    check(skippedRest.phase == .idle && skippedRest.restKind == nil,
          "cancel clears restKind")
}

print("PASS: \(checks) total checks including project moves and Unicode category identity")

// MARK: - Tomy Desktop Pet Pure Engine & Ergonomics Checks

do {
    // 1. Click semantics: never accidentally pause/start timer; confirm only when awaiting attention
    check(TomyClickAction.singleClick(for: .idle) == .wave &&
          TomyClickAction.singleClick(for: .work) == .wave &&
          TomyClickAction.singleClick(for: .rest) == .wave,
          "single click waves during idle/work/rest without mutating timer")
    check(TomyClickAction.singleClick(for: .workFinished) == .confirmAttention &&
          TomyClickAction.singleClick(for: .restFinished) == .confirmAttention,
          "single click confirms transition when phase awaits attention")

    // 2. Auto-Ghost lock & Option-override rules
    let lockedGhost = TomyGhostPolicy.resolve(locked: true, optionPressed: false, hitOpaquePixel: true, pointerInsideBounds: true)
    check(lockedGhost.ignoresMouseEvents && abs(lockedGhost.opacity - TomyGhostPolicy.ghostOpacity) < 0.001,
          "locked pet passes clicks through and ghosts to 28% opacity when pointer enters bounds")
    let lockedAway = TomyGhostPolicy.resolve(locked: true, optionPressed: false, hitOpaquePixel: false, pointerInsideBounds: false)
    check(lockedAway.ignoresMouseEvents && lockedAway.opacity == 1.0,
          "locked pet restores full opacity when pointer leaves bounds")
    let optionOverride = TomyGhostPolicy.resolve(locked: true, optionPressed: true, hitOpaquePixel: true, pointerInsideBounds: true)
    check(!optionOverride.ignoresMouseEvents && optionOverride.opacity == 1.0,
          "holding Option temporarily unlocks hit-testing and restores 100% opacity")
    let unlockedClear = TomyGhostPolicy.resolve(locked: false, optionPressed: false, hitOpaquePixel: false, pointerInsideBounds: true)
    check(unlockedClear.ignoresMouseEvents && unlockedClear.opacity == 1.0,
          "transparent pixels inside unlocked window pass clicks through")

    // 3. Size presets & magnetic Dock/edge snapping
    check(TomyPetSize.resolved(80).pointSize == CGSize(width: 80, height: 87) &&
          TomyPetSize.resolved(96).pointSize == CGSize(width: 96, height: 104) &&
          TomyPetSize.resolved(64).pointSize == CGSize(width: 64, height: 69) &&
          TomyPetSize.resolved(999) == .medium,
          "Tomy size presets preserve 96:104 cell aspect ratio and default safely to 80pt")

    let screen = CGRect(x: 0, y: 52, width: 1440, height: 848)
    let nearDock = TomyPetPlacement.clampAndSnap(origin: CGPoint(x: 500, y: 61), size: CGSize(width: 80, height: 87), visibleFrame: screen)
    check(nearDock == CGPoint(x: 500, y: 52), "dropping within 14pt of Dock magnetically snaps to visibleFrame.minY")
    let offRight = TomyPetPlacement.clampAndSnap(origin: CGPoint(x: 1900, y: 200), size: CGSize(width: 80, height: 87), visibleFrame: screen)
    check(offRight.x == 1440 - 80 - TomyPetPlacement.edgeMargin && offRight.y == 200,
          "off-screen origin clamps cleanly inside visibleFrame")

    // 4. Codex 8x9 atlas dimensions & micro-life engine: idle breath+blink, 4-way cursor glance, hover perk, work/rest/cancel/celebrate
    check(TomyAtlasRow.columns == 8 && TomyAtlasRow.rows == 9 &&
          TomyAtlasRow.allCases.count == 9 &&
          TomyAtlasRow.allCases.allSatisfy { $0.frameCount == 8 },
          "Tomy v11 atlas exposes 9 rows of 8 frames each")

    var engine = TomyPetEngine(seed: 42, now: 100.0)
    let p0 = engine.advance(to: 100.0)
    check(p0.row == .idle && p0.col == 0, "engine starts in neutral idle breath frame 0")
    if let wake = engine.nextWakeDelay(at: 100.0, isVisible: true) {
        check(wake >= 0.11 && wake <= 0.15, "visible animated idle schedules 8-frame breath ticks (~0.135s)")
    } else {
        check(false, "visible animated idle returns finite wake delay")
    }
    check(engine.nextWakeDelay(at: 100.0, isVisible: false) == nil,
          "hidden pet suspends wake scheduling completely")

    var seenIdleCols = Set<Int>()
    var seenBlinkCols = Set<Int>()
    var tIdle = 100.0
    while tIdle < 103.0 {
        let p = engine.advance(to: tIdle)
        if p.row == .idle { seenIdleCols.insert(p.col) }
        if p.row == .react { seenBlinkCols.insert(p.col) }
        tIdle += 0.03
    }
    check(seenIdleCols == Set(0..<8) && seenBlinkCols.isSuperset(of: [0, 1]),
          "idle cycles all 8 grounded breathing frames followed by 3-stage soft React blink [0, 1]")

    // 4b. 4-direction cursor glance resolution & idle engine override
    let petCenter = CGPoint(x: 500, y: 500)
    check(TomyGlanceDirection.resolve(petCenter: petCenter, mousePoint: CGPoint(x: 420, y: 510))?.colIndex == 2 &&
          TomyGlanceDirection.resolve(petCenter: petCenter, mousePoint: CGPoint(x: 580, y: 505))?.colIndex == 3 &&
          TomyGlanceDirection.resolve(petCenter: petCenter, mousePoint: CGPoint(x: 440, y: 560))?.colIndex == 4 &&
          TomyGlanceDirection.resolve(petCenter: petCenter, mousePoint: CGPoint(x: 560, y: 560))?.colIndex == 5 &&
          TomyGlanceDirection.resolve(petCenter: petCenter, mousePoint: CGPoint(x: 505, y: 505)) == nil &&
          TomyGlanceDirection.resolve(petCenter: petCenter, mousePoint: CGPoint(x: 750, y: 500)) == nil,
          "TomyGlanceDirection resolves 4 directional glances inside 18-175pt annulus with Y-up coordinates")

    engine.sync(phase: .work, paused: false, at: 102.9)
    engine.sync(phase: .idle, paused: false, at: 103.0)
    engine.setCursorGlance(.upRight, at: 103.01)
    let glancePose0 = engine.advance(to: 103.02)
    let glancePosePeak = engine.advance(to: 103.30)
    check(glancePose0.row == .react && glancePose0.col == 5 &&
          glancePosePeak.row == .react && glancePosePeak.col == 5 &&
          glancePosePeak.scaleY > 1.005 && glancePosePeak.scaleX < 0.995,
          "idle cursor glance overrides neutral open-eye idle with React col 5 and breathes subtly across idle cycle")
    engine.setCursorGlance(nil, at: 103.4)

    // 4c. Hover perk & 12s cooldown
    engine.triggerHoverPerk(at: 103.5)
    var seenPerkReact = Set<Int>()
    var seenPerkWave = Set<Int>()
    var tPerk = 103.5
    while tPerk < 104.35 {
        let p = engine.advance(to: tPerk)
        if p.row == .react { seenPerkReact.insert(p.col) }
        if p.row == .wave { seenPerkWave.insert(p.col) }
        tPerk += 0.04
    }
    _ = engine.advance(to: 104.5)
    check(seenPerkReact == Set([6, 7]) && seenPerkWave == Set(0..<8),
          "hover perk plays React [6, 7] crouch+hop followed by full 8-frame Wave")
    engine.triggerHoverPerk(at: 105.0) // inside 12s cooldown
    check(engine.advance(to: 105.02).row == .idle,
          "hover perk respects 12.0s cooldown")
    engine.triggerHoverPerk(at: 115.6) // >= 12.0s later
    check(engine.advance(to: 115.62) == TomyPose(row: .react, col: 6),
          "hover perk triggers again after 12.0s cooldown expires")
    _ = engine.advance(to: 116.7)

    // Click wave plays all 8 smooth shoulder-pivot wave poses and returns to idle
    engine.triggerWave(at: 117.0)
    var seenWaveCols = Set<Int>()
    var t = 117.0
    while t < 118.4 {
        let wp = engine.advance(to: t)
        if wp.row == .wave { seenWaveCols.insert(wp.col) }
        t += 0.04
    }
    check(seenWaveCols == Set(0..<8), "click wave visits all 8 smooth arm poses [0..7]")
    let afterWave = engine.advance(to: 118.5)
    check(afterWave.row == .idle, "wave returns cleanly to underlying idle state")

    // Work 6-phase typing + blinks, Rest steam + 5-step sip, Paused, and Cancel -> Sad -> Idle
    engine.sync(phase: .work, paused: false, timeLeftSeconds: 1200, at: 120.0)
    check(engine.cursorGlance == nil, "entering work clears idle cursor glance")
    var seenWorkCols = Set<Int>()
    var tWork = 120.0
    while tWork < 126.0 {
        let wp = engine.advance(to: tWork)
        if wp.row == .work { seenWorkCols.insert(wp.col) }
        tWork += 0.03
    }
    check(seenWorkCols == Set(0..<8), "work cycles all 6 typing poses plus half/full blinks [6, 7]")

    engine.sync(phase: .rest, paused: false, timeLeftSeconds: 300, at: 127.0)
    var seenRestCols = Set<Int>()
    var tRest = 127.0
    while tRest < 131.5 {
        let rp = engine.advance(to: tRest)
        if rp.row == .rest { seenRestCols.insert(rp.col) }
        tRest += 0.05
    }
    check(seenRestCols == Set(0..<8), "rest cycles rising-steam breaths and 5-step cup sip [0..7]")

    engine.sync(phase: .work, paused: true, timeLeftSeconds: 1180, at: 132.0)
    check(engine.advance(to: 132.1).row == .paused, "pausing work enters snoozing paused row")

    engine.triggerCancelSad(at: 135.0)
    engine.sync(phase: .idle, paused: false, at: 135.0)
    check(engine.advance(to: 135.2).row == .sad && engine.advance(to: 136.7).row == .sad,
          "cancelling focus holds Sad reaction across phase reset to idle")
    check(engine.advance(to: 137.0).row == .idle,
          "Sad reaction settles back into calm idle after ~1.84s")

    // Completion -> Celebrate (2x 8-frame = 1.58s) -> AttentionWait (2x 8-frame idle breath = 2.16s -> wave)
    engine.sync(phase: .work, paused: false, timeLeftSeconds: 10, at: 140.0)
    engine.sync(phase: .workFinished, paused: false, at: 145.0)
    check(engine.advance(to: 145.1).row == .celebrate, "completing focus immediately triggers Celebrate jump")
    let waitIdle = engine.advance(to: 146.8)
    let waitWave = engine.advance(to: 148.9)
    check(waitIdle.row == .idle && waitWave.row == .wave,
          "unconfirmed completion transitions from Celebrate to AttentionWait breathing then gentle Wave")

    // Drag & landing squash physics + tiltDegrees equality
    engine.sync(phase: .idle, paused: false, at: 150.0)
    engine.setDragging(true, at: 151.0)
    check(engine.advance(to: 151.05).row == .drag, "dragging enters airborne kicking row")
    check(TomyPose(row: .drag, col: 0, tiltDegrees: 8.5) != TomyPose(row: .drag, col: 0),
          "TomyPose includes drag pendulum tiltDegrees in equality comparison")
    engine.setDragging(false, dropDistancePt: 22.0, at: 152.0)
    check(engine.isLandingActive, "dropping from height activates landing spring")
    let falling = engine.advance(to: 152.04)
    let squashing = engine.advance(to: 152.14)
    let settled = engine.advance(to: 152.30)
    check(falling.offsetY > 5.0 && squashing.offsetY == 0 && squashing.scaleX > 1.01 && squashing.scaleY < 0.99,
          "dropping from height applies parabolic fall followed by foot-anchored squash")
    check(settled.offsetY == 0 && settled.scaleX == 1.0 && settled.scaleY == 1.0 && !engine.isLandingActive,
          "landing spring settles cleanly to exact neutral geometry")

    // Reduce Motion compliance
    engine.sync(phase: .work, paused: false, animationsEnabled: true, reducedMotion: true, at: 160.0)
    check(engine.advance(to: 160.0) == TomyPose(row: .work, col: 0) &&
          engine.nextWakeDelay(at: 160.0, isVisible: true) == nil,
          "Reduce Motion freezes representative frame and stops all wake timers")

    // Hover HUD model
    let hudWork = TomyHoverHUDModel(phase: .work, paused: false, taskTitle: "重构桌面宠物渲染管线与单测",
                                    timeLeft: "19:42", progress: 0.21, todayCompletedCount: 3, workIntervalsInSet: 4)
    check(hudWork.tone == .work && hudWork.detail == "19:42" && hudWork.title.hasSuffix("…") && hudWork.progress == 0.21,
          "hover HUD truncates long task title and preserves monospaced countdown + progress")
    let hudDone = TomyHoverHUDModel(phase: .workFinished, paused: false, taskTitle: "",
                                    timeLeft: "00:00", todayCompletedCount: 4, workIntervalsInSet: 4)
    check(hudDone.tone == .attention && hudDone.badge == "🍅×4",
          "hover HUD surfaces set-completion tomato badge on workFinished")
}
print("PASS: \(checks) total checks including Tomy desktop pet engine and ergonomics")

// MARK: - Phase 0.5B Pet Regression Tests

do {
    // B2-4: Cancelling work with animations disabled or Reduce Motion enabled must hold .sad
    // for 1.8s via a single-shot wake delay, then settle back to .idle and stop waking.
    var noAnimEngine = TomyPetEngine(seed: 7, now: 200.0)
    noAnimEngine.sync(phase: .work, paused: false, animationsEnabled: false, reducedMotion: false, at: 200.0)
    check(noAnimEngine.nextWakeDelay(at: 200.0, isVisible: true) == nil,
          "disabled animations emit no wake timer during normal work")
    noAnimEngine.triggerCancelSad(at: 200.0)
    noAnimEngine.sync(phase: .idle, paused: false, animationsEnabled: false, reducedMotion: false, at: 200.0)
    let sadPoseStart = noAnimEngine.advance(to: 200.0)
    let sadDelayStart = noAnimEngine.nextWakeDelay(at: 200.0, isVisible: true)
    check(sadPoseStart == TomyPose(row: .sad, col: TomyAtlasRow.sad.staticFrame) &&
          sadDelayStart != nil && sadDelayStart! > 1.7 && sadDelayStart! <= 1.81 &&
          noAnimEngine.nextWakeDelay(at: 200.0, isVisible: false) == nil,
          "cancel sad holds static sad frame and schedules single 1.8s wake when visible with animations disabled")
    let sadPoseMid = noAnimEngine.advance(to: 201.0)
    let sadDelayMid = noAnimEngine.nextWakeDelay(at: 201.0, isVisible: true)
    check(sadPoseMid == TomyPose(row: .sad, col: TomyAtlasRow.sad.staticFrame) &&
          sadDelayMid != nil && sadDelayMid! > 0.7 && sadDelayMid! <= 0.85,
          "cancel sad remains on static sad frame before 1.8s deadline")
    let idleAfterSad = noAnimEngine.advance(to: 201.8)
    check(idleAfterSad == TomyPose(row: .idle, col: TomyAtlasRow.idle.staticFrame) &&
          noAnimEngine.nextWakeDelay(at: 201.8, isVisible: true) == nil,
          "cancel sad settles back to idle at 1.8s and stops wake timers with animations disabled")

    var rmEngine = TomyPetEngine(seed: 8, now: 210.0)
    rmEngine.sync(phase: .work, paused: false, animationsEnabled: true, reducedMotion: true, at: 210.0)
    rmEngine.triggerCancelSad(at: 210.0)
    rmEngine.sync(phase: .idle, paused: false, animationsEnabled: true, reducedMotion: true, at: 210.0)
    let rmSadPose = rmEngine.advance(to: 210.5)
    let rmSadDelay = rmEngine.nextWakeDelay(at: 210.5, isVisible: true)
    check(rmSadPose == TomyPose(row: .sad, col: TomyAtlasRow.sad.staticFrame) &&
          rmSadDelay != nil && rmSadDelay! > 1.2 && rmSadDelay! <= 1.35,
          "Reduce Motion cancel sad holds static sad frame and schedules wake before 1.8s")
    let rmIdleAfter = rmEngine.advance(to: 211.85)
    check(rmIdleAfter == TomyPose(row: .idle, col: TomyAtlasRow.idle.staticFrame) &&
          rmEngine.nextWakeDelay(at: 211.85, isVisible: true) == nil,
          "Reduce Motion cancel sad transitions back to idle after 1.8s and returns nil wake delay")

    // Mid-sad switch into Reduce Motion must also expire instead of sticking on .sad.
    var midSwitchEngine = TomyPetEngine(seed: 9, now: 220.0)
    midSwitchEngine.sync(phase: .work, paused: false, animationsEnabled: true, reducedMotion: false, at: 220.0)
    midSwitchEngine.triggerCancelSad(at: 220.0)
    midSwitchEngine.sync(phase: .idle, paused: false, animationsEnabled: true, reducedMotion: true, at: 220.05)
    let midSwitchAfter = midSwitchEngine.advance(to: 222.0)
    check(midSwitchAfter == TomyPose(row: .idle, col: TomyAtlasRow.idle.staticFrame) &&
          midSwitchEngine.nextWakeDelay(at: 222.0, isVisible: true) == nil,
          "switching into Reduce Motion mid-sad still expires back to idle")

    // B2-5: Multi-monitor placement resolution clamps transiently on disconnect and restores on reconnect.
    let builtIn = CGRect(x: 0, y: 52, width: 1440, height: 848)
    let external = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
    let petSize = CGSize(width: 80, height: 87)
    let savedExternal = CGPoint(x: 2800, y: 120)

    check(TomyPetPlacement.isOriginVisible(savedExternal, size: petSize, in: [builtIn, external]) &&
          !TomyPetPlacement.isOriginVisible(savedExternal, size: petSize, in: [builtIn]),
          "isOriginVisible detects when saved external monitor position becomes off-screen")

    let connectedOrigin = TomyPetPlacement.resolveOrigin(
        savedOrigin: savedExternal, size: petSize,
        visibleScreens: [builtIn, external], primaryVisibleFrame: builtIn
    )
    check(connectedOrigin == savedExternal,
          "resolveOrigin places Tomy on external monitor when external monitor is connected")

    let disconnectedOrigin = TomyPetPlacement.resolveOrigin(
        savedOrigin: savedExternal, size: petSize,
        visibleScreens: [builtIn], primaryVisibleFrame: builtIn
    )
    check(disconnectedOrigin == CGPoint(x: 1440 - 80 - TomyPetPlacement.edgeMargin, y: 120),
          "resolveOrigin transiently clamps off-screen external position onto remaining built-in screen")

    let reconnectedOrigin = TomyPetPlacement.resolveOrigin(
        savedOrigin: savedExternal, size: petSize,
        visibleScreens: [builtIn, external], primaryVisibleFrame: builtIn
    )
    check(reconnectedOrigin == savedExternal,
          "resolveOrigin restores original external monitor position upon reconnect")

    let unsavedOrigin = TomyPetPlacement.resolveOrigin(
        savedOrigin: nil, size: petSize,
        visibleScreens: [builtIn, external], primaryVisibleFrame: builtIn
    )
    check(unsavedOrigin == TomyPetPlacement.defaultOrigin(size: petSize, visibleFrame: builtIn),
          "resolveOrigin falls back to primary screen default corner when no position is saved")
}
print("PASS: \(checks) total checks including Phase 0.5B pet regression tests")

// MARK: - Phase 0.5C AppAppearance Pure Value Tests

do {
    check(AppAppearance.allCases == [.system, .light, .dark],
          "AppAppearance exposes system, light, dark in order")
    check(AppAppearance.defaultsKey == "appAppearance",
          "AppAppearance uses appAppearance UserDefaults key")
    check(AppAppearance.system.rawValue == "system" &&
          AppAppearance.light.rawValue == "light" &&
          AppAppearance.dark.rawValue == "dark",
          "AppAppearance raw values remain stable")
    check(AppAppearance.system.title == "跟随系统" &&
          AppAppearance.light.title == "浅色" &&
          AppAppearance.dark.title == "深色",
          "AppAppearance titles match Chinese UI labels")
    check(AppAppearance.fromRaw(nil) == .system &&
          AppAppearance.fromRaw("") == .system &&
          AppAppearance.fromRaw("sepia") == .system &&
          AppAppearance.fromRaw("system") == .system &&
          AppAppearance.fromRaw("light") == .light &&
          AppAppearance.fromRaw("dark") == .dark,
          "AppAppearance.fromRaw falls back safely to .system for nil or unknown strings")
}
print("PASS: \(checks) total checks including Phase 0.5C AppAppearance tests")

// MARK: - Phase 4.1 V1.7 Domain, Migration & BridgeContract Tests

do {
    func jsonData(_ object: [String: Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: object, options: [])
    }

    func isoUTC(_ date: Date) -> String {
        BridgeContract.formatISO8601UTC(date)
    }

    let gt0 = Date(timeIntervalSince1970: 1_900_000_000)
    func at(_ seconds: Double) -> Date { gt0.addingTimeInterval(seconds) }
    var round = FocusState()
    round.startWork(name: "测试", seconds: 60, tags: ["示例"], at: gt0)
    round.tick(at: at(61))
    let saved = round.records[0]
    check(round.phase == .workFinished && saved.seconds == 60, "target is booked without waiting time")
    round.extendRound(at: at(85), continuous: true)
    check(round.timeLeft(at: at(86)) == 214 && round.planned == 300 && round.records == [saved],
          "one minute plus 25s -> same five minute target, no duplicate record")
    var resumed = try JSONDecoder().decode(FocusState.self, from: JSONEncoder().encode(round))
    resumed.recover()
    check(resumed.paused && resumed.roundRecord == saved && resumed.elapsedWorkSeconds(at: at(999)) == 85,
          "recovered continuation is paused at its saved checkpoint")
    check((try? resumed.deleteRecord(id: saved.id)) == nil &&
          (try? resumed.editRecord(id: saved.id, name: "new", tags: [])) == nil && resumed.records == [saved],
          "a continuation protects the completed record from edits and deletion")
    var broken = try JSONSerialization.jsonObject(with: JSONEncoder().encode(round)) as! [String: Any]
    broken["roundRecordID"] = UUID().uuidString
    let brokenData = try JSONSerialization.data(withJSONObject: broken)
    check((try? JSONDecoder().decode(FocusState.self, from: brokenData)) == nil,
          "a dangling continuation cannot silently create a second record")
    var cancelled = round
    cancelled.cancel(at: at(87))
    check(cancelled.records == [saved] && cancelled.rounds == 1, "cancel only drops the extension")
    round.adjustWork(byMinutes: -5, at: at(90))
    check(round.phase == .workFinished && round.records == [saved] && round.planned == 60,
          "subtracting the extension restores the original completion")
    var disconnected = round
    disconnected.extendRound(at: at(9000), continuous: false)
    disconnected.tick(at: at(9240))
    check(disconnected.records.count == 1 && disconnected.records[0].seconds == 300,
          "no offline credit on continuation after a restart")
    round.extendRound(at: at(93), continuous: true)
    round.pause(at: at(100))
    round.resume(at: at(200))
    round.tick(at: at(400))
    check(round.rounds == 1 && round.records.count == 1 && round.records[0].id == saved.id &&
          round.records[0].seconds == 300 && round.records[0].endedAt == at(400),
          "same identity, paused time excluded, one round")
    var legacy = FocusState()
    legacy.startWork(name: "旧版", seconds: 60, at: gt0)
    legacy.checkpoint = at(83)
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as! [String: Any]
    json["timingMode"] = "gentle"
    json["reachedTarget"] = true
    json["deadline"] = nil
    var recovered = try JSONDecoder().decode(FocusState.self, from: JSONSerialization.data(withJSONObject: json))
    recovered.recover()
    check(recovered.phase == .workFinished && recovered.records.first?.seconds == 83, "legacy overtime stops at checkpoint")
    let restored = try JSONDecoder().decode(FocusState.self, from: JSONEncoder().encode(recovered))
    check(restored.records == recovered.records && restored.timingMode == .fixed, "legacy conversion is idempotent")

    // Fixed default still lands in .workFinished at deadline
    var fixedCheck = FocusState()
    fixedCheck.startWork(name: "默认固定", seconds: 600, at: gt0)
    check(fixedCheck.timingMode == .fixed, "startWork defaults to .fixed")
    fixedCheck.tick(at: gt0.addingTimeInterval(600))
    check(fixedCheck.phase == .workFinished && fixedCheck.records.count == 1 && fixedCheck.records[0].seconds == 600,
          "fixed mode transitions cleanly to .workFinished at deadline")

    // 2. Duration-only & Exact Backfill + Cross-Timezone / Midnight / Edit Separation (REQ-D1 + B3)
    var shCal = Calendar(identifier: .gregorian)
    shCal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    let dec09Morning = shCal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10, minute: 0))!
    let dec08Day = shCal.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 10, minute: 0))!

    var backfill = FocusState()
    let revBeforeBackfill = backfill.localStateRevision
    let dOnly = try backfill.addDurationOnlyBackfill(
        name: "昨晚无钟点补录",
        occurredDayKey: "2026-12-08",
        timeZoneIdentifier: "Asia/Shanghai",
        minutes: 45,
        tags: ["数学"],
        source: .manualLocal,
        at: dec09Morning
    )
    check(backfill.localStateRevision > revBeforeBackfill, "backfill bumps localStateRevision")
    check(dOnly.startedAt == nil && dOnly.endedAt == nil && dOnly.plannedSeconds == nil && dOnly.segments.isEmpty &&
          dOnly.recordedSeconds == 2700 && dOnly.precision == .durationOnly && dOnly.isEstimated && !dOnly.completed &&
          dOnly.createdAt == dec09Morning && dOnly.occurredDayKey == "2026-12-08",
          "durationOnly enforces nil startedAt/endedAt/plannedSeconds, empty segments, completed=false, independent createdAt")

    // Codable round-trip preserves nil timestamps and durationOnly invariants
    let dOnlyDecoded = try JSONDecoder().decode(FocusState.self, from: JSONEncoder().encode(backfill))
    let rtRec = dOnlyDecoded.records[0]
    check(rtRec.startedAt == nil && rtRec.endedAt == nil && rtRec.plannedSeconds == nil &&
          rtRec.segments.isEmpty && rtRec.recordedSeconds == 2700 && rtRec.seconds == 2700,
          "durationOnly round-trips through JSONDecoder without fabricating timestamps")

    // Day/week accounting and timezone switches without double counting
    check(dOnly.seconds(on: dec08Day, calendar: shCal) == 2700 && dOnly.seconds(on: dec09Morning, calendar: shCal) == 0,
          "12-08 durationOnly counts on 12-08 only and stays 0 on 12-09")
    let dec08WeekSummary = FocusSummary(records: backfill.records, period: .week, date: dec08Day, calendar: shCal)
    check(dec08WeekSummary.seconds == 2700 && dec08WeekSummary.days.filter { $0.seconds > 0 }.count == 1,
          "weekly summary counts durationOnly once")
    for tzID in ["UTC", "America/Los_Angeles", "Asia/Tokyo"] {
        var tzCal = Calendar(identifier: .gregorian)
        tzCal.timeZone = TimeZone(identifier: tzID)!
        let tzWeek = FocusSummary(records: backfill.records, period: .week, date: dec08Day, calendar: tzCal)
        check(tzWeek.seconds == 2700 && tzWeek.days.filter { $0.seconds > 0 }.count == 1,
              "durationOnly remains pinned to occurredDayKey 2026-12-08 with zero double-counting in \(tzID)")
    }

    // editRecord updates updatedAt without corrupting createdAt or occurredDayKey
    let dec09Evening = dec09Morning.addingTimeInterval(3600)
    try backfill.editRecord(id: dOnly.id, name: "昨晚概率论复盘", tags: ["概率论"], at: dec09Evening)
    check(backfill.records[0].createdAt == dec09Morning && backfill.records[0].updatedAt == dec09Evening &&
          backfill.records[0].occurredDayKey == "2026-12-08",
          "editing record updates updatedAt while keeping createdAt and occurredDayKey intact")

    // Invalid backfill bounds fail cleanly
    do {
        _ = try backfill.addDurationOnlyBackfill(name: "坏日期", occurredDayKey: "2026-02-30", timeZoneIdentifier: "Asia/Shanghai", minutes: 20, at: dec09Morning)
        fatalError("invalid dayKey must throw")
    } catch BackfillError.invalidDayKey { checks += 1 }
    do {
        _ = try backfill.addDurationOnlyBackfill(name: "超长", occurredDayKey: "2026-12-09", timeZoneIdentifier: "Asia/Shanghai", minutes: 601, at: dec09Morning)
        fatalError("out-of-range duration must throw")
    } catch BackfillError.invalidDuration { checks += 1 }

    // Exact backfill overlap & midnight split
    let start11 = shCal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 11, minute: 0))!
    let end1125 = shCal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 11, minute: 25))!
    _ = try backfill.addTimedBackfill(name: "精确段一", startedAt: start11, endedAt: end1125, at: dec09Morning)
    let start1125 = end1125
    let end1130 = shCal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 11, minute: 30))!
    let start1124 = shCal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 11, minute: 24))!
    check(backfill.overlappingTimedRecords(start: start1125, end: end1130).isEmpty,
          "adjacent 11:25-11:30 must not report overlap with 11:00-11:25")
    let overlaps = backfill.overlappingTimedRecords(start: start1124, end: end1130)
    check(overlaps.count == 1 && overlaps[0].overlapSeconds == 60,
          "11:24-11:30 accurately detects 60s overlap with 11:00-11:25")
    // Cross-midnight timed backfill splits accurately across local day boundary
    let nightStart = shCal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 23, minute: 45))!
    let nextMorning = shCal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 0, minute: 15))!
    let dec10Day = shCal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 9, minute: 0))!
    let crossRec = try backfill.addTimedBackfill(name: "跨午夜补录", startedAt: nightStart, endedAt: nextMorning, at: nextMorning)
    check(crossRec.plannedSeconds == nil &&
          crossRec.seconds(on: dec09Morning, calendar: shCal) == 900 &&
          crossRec.seconds(on: dec10Day, calendar: shCal) == 900,
          "timed backfill leaves plannedSeconds nil and splits cross-midnight 15m/15m across days")

    // 3. V1.6 -> V1.7 sessions.pre-v1.7.json BackupGuard (B3)
    let migDir = FileManager.default.temporaryDirectory.appendingPathComponent("v17-mig-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: migDir, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: migDir.path)
        try? FileManager.default.removeItem(at: migDir)
    }
    var v16Obj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(FocusState())) as! [String: Any]
    v16Obj.removeValue(forKey: "schemaVersion")
    v16Obj.removeValue(forKey: "localStateRevision")
    v16Obj.removeValue(forKey: "appliedSnapshotVersions")
    v16Obj.removeValue(forKey: "appliedRequestLedger")
    v16Obj.removeValue(forKey: "reflections")
    v16Obj.removeValue(forKey: "timingMode")
    v16Obj.removeValue(forKey: "reachedTarget")
    let v16Bytes = try JSONSerialization.data(withJSONObject: v16Obj)
    let v16URL = migDir.appendingPathComponent("sessions.json")
    try v16Bytes.write(to: v16URL)
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: migDir.path)
    let roV16Store = FocusStore(url: v16URL)
    let loadedV16 = try roV16Store.load()
    check(loadedV16.schemaVersion == FocusState.currentSchemaVersion && roV16Store.pendingPreV17Backup,
          "pre-v1.7 file in read-only directory loads and arms pendingPreV17Backup")
    var blockedSaveThrew = false
    do { try roV16Store.save(loadedV16) } catch FocusStoreError.preV17BackupUnavailable { blockedSaveThrew = true }
    let untouchedV16Bytes = try Data(contentsOf: v16URL)
    check(blockedSaveThrew && untouchedV16Bytes == v16Bytes,
          "save refuses to overwrite V1.6 sessions.json until sessions.pre-v1.7.json succeeds")
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: migDir.path)
    try roV16Store.save(loadedV16)
    let backupV17Bytes = try Data(contentsOf: roV16Store.preV17BackupURL)
    let reloadedV17 = try roV16Store.load()
    check(!roV16Store.pendingPreV17Backup && backupV17Bytes == v16Bytes && reloadedV17.schemaVersion == 2,
          "once writable, save writes byte-identical sessions.pre-v1.7.json and persists schemaVersion 2")

    // Directory squatting on sessions.pre-v1.7.json refuses overwrite cleanly; modern v2 files never write pre-v1.7 backup
    let squatDir = FileManager.default.temporaryDirectory.appendingPathComponent("v17-squat-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: squatDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: squatDir) }
    let squatURL = squatDir.appendingPathComponent("sessions.json")
    try v16Bytes.write(to: squatURL)
    let squatStore = FocusStore(url: squatURL)
    try FileManager.default.createDirectory(at: squatStore.preV17BackupURL, withIntermediateDirectories: true)
    let loadedSquat = try squatStore.load()
    var squatThrew = false
    do { try squatStore.save(loadedSquat) } catch FocusStoreError.preV17BackupUnavailable { squatThrew = true }
    let untouchedSquatBytes = try Data(contentsOf: squatURL)
    check(squatThrew && untouchedSquatBytes == v16Bytes,
          "directory squatting on sessions.pre-v1.7.json refuses overwrite")
    try FileManager.default.removeItem(at: squatStore.preV17BackupURL)
    try squatStore.save(loadedSquat)
    let writtenSquatBackup = try Data(contentsOf: squatStore.preV17BackupURL)
    check(writtenSquatBackup == v16Bytes,
          "removing dir obstruction lets pre-v1.7 backup complete")

    let v2OnlyDir = FileManager.default.temporaryDirectory.appendingPathComponent("v17-modern-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: v2OnlyDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: v2OnlyDir) }
    let v2Store = FocusStore(url: v2OnlyDir.appendingPathComponent("sessions.json"))
    try v2Store.save(FocusState())
    _ = try v2Store.load()
    check(!FileManager.default.fileExists(atPath: v2Store.preV17BackupURL.path) && !v2Store.pendingPreV17Backup,
          "modern schemaVersion 2 files never create sessions.pre-v1.7.json")

    // A downgrade must not re-encode fields from a newer schema.
    let futureDir = FileManager.default.temporaryDirectory.appendingPathComponent("future-schema-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: futureDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: futureDir) }
    let futureStore = FocusStore(url: futureDir.appendingPathComponent("sessions.json"))
    try futureStore.save(FocusState())
    let cachedOlderState = try futureStore.load()
    let nextSchema = FocusState.currentSchemaVersion + 1
    var newerEnvelope = try JSONSerialization.jsonObject(with: JSONEncoder().encode(FocusState())) as! [String: Any]
    newerEnvelope["schemaVersion"] = nextSchema
    newerEnvelope["futureSyntheticField"] = "preserve these bytes"
    let futureBytes = try JSONSerialization.data(withJSONObject: newerEnvelope)
    try futureBytes.write(to: futureStore.url)
    var rejectedFutureRead = false
    do { _ = try futureStore.load() }
    catch FocusStoreError.unsupportedSchemaVersion(let version) { rejectedFutureRead = version == nextSchema }
    check(rejectedFutureRead, "newer schema is refused before domain decoding or migration")
    var rejectedFutureOverwrite = false
    do { try futureStore.save(cachedOlderState) }
    catch FocusStoreError.unsupportedSchemaVersion(let version) { rejectedFutureOverwrite = version == nextSchema }
    let unchangedFuture = try Data(contentsOf: futureStore.url)
    check(rejectedFutureOverwrite && unchangedFuture == futureBytes,
          "an older in-memory state cannot overwrite a newly replaced future file")
    var futureState = cachedOlderState
    futureState.schemaVersion = nextSchema
    var rejectedFutureState = false
    do { try futureStore.save(futureState) }
    catch FocusStoreError.unsupportedSchemaVersion(let version) { rejectedFutureState = version == nextSchema }
    check(rejectedFutureState, "cannot emit a state claiming a schema this app does not support")

    let opaqueFutureBackup = try JSONSerialization.data(withJSONObject: [
        "schemaVersion": nextSchema, "futureShape": ["different": true]
    ])
    try opaqueFutureBackup.write(to: futureStore.preV17BackupURL)
    try v16Bytes.write(to: futureStore.url)
    let supportedOldState = try futureStore.load()
    try futureStore.save(supportedOldState)
    let preservedBackup = try Data(contentsOf: futureStore.preV17BackupURL)
    let backupNames = try FileManager.default.contentsOfDirectory(atPath: futureDir.path)
    check(preservedBackup == opaqueFutureBackup &&
          backupNames.contains { $0.hasPrefix("sessions.pre-v1.7.") && $0 != "sessions.pre-v1.7.json" },
          "migrating supported history preserves opaque newer backups and archives separately")

    var duplicateTodoState = FocusState()
    _ = duplicateTodoState.addTodo(title: "synthetic duplicated id", at: dec09Morning)
    duplicateTodoState.todos.append(duplicateTodoState.todos[0])
    let ambiguousBytes = try JSONEncoder().encode(duplicateTodoState)
    try ambiguousBytes.write(to: futureStore.url)
    var rejectedDuplicates = false
    do { _ = try futureStore.load() }
    catch FocusStoreError.duplicateTodoIdentifiers { rejectedDuplicates = true }
    let unchangedAmbiguous = try Data(contentsOf: futureStore.url)
    check(rejectedDuplicates && unchangedAmbiguous == ambiguousBytes,
          "ambiguous stored todo IDs fail closed before export and preserve bytes")
    var rejectedDuplicateSave = false
    do { try futureStore.save(duplicateTodoState) }
    catch FocusStoreError.duplicateTodoIdentifiers { rejectedDuplicateSave = true }
    check(rejectedDuplicateSave, "duplicate task IDs cannot be written by the store")

    // 4. Reflections privacy defaults (REQ-E1 + B4)
    var refState = FocusState()
    check(refState.addReflection(dayKey: "2026-12-09", takeaway: "   ", at: dec09Morning) == nil,
          "blank reflection takeaway is rejected")
    let refID = refState.addReflection(dayKey: "2026-12-09", takeaway: "搞懂了二分查找边界", blocker: "还差递归树", at: dec09Morning)!
    check(refState.reflections.count == 1 && !refState.reflections[0].shareWithMuse && refState.reflections[0].source == .local,
          "new reflection defaults to shareWithMuse = false (local-only)")
    check(refState.setReflectionShared(id: refID, shared: true, at: dec09Evening) &&
          refState.reflections[0].shareWithMuse && refState.reflections[0].updatedAt == dec09Evening,
          "explicit opt-in flips shareWithMuse and updates updatedAt")

    // 5. BridgeContract (B1 + B2 + B4 + §6.1 + §7.2)
    let bridgeNow = dec09Morning
    let allowedScopes: Set<String> = ["daily_study_plan"]

    // 5a. Forbidden blacklist ops
    for badOp in BridgeContract.forbiddenOperations {
        let req = jsonData([
            "schema_version": 1,
            "source": "muse",
            "idempotency_key": "forbid-\(badOp)",
            "op": badOp,
            "created_at": isoUTC(bridgeNow)
        ])
        if case let .rejected(code, _) = BridgeContract.evaluateIncomingRequest(
            rawJSONData: req, against: FocusState(), authorizedScopes: allowedScopes, at: bridgeNow
        ) {
            check(code == .FORBIDDEN_OPERATION, "forbidden op \(badOp) rejected with FORBIDDEN_OPERATION")
        } else {
            fatalError("forbidden op \(badOp) was not rejected")
        }
    }

    // 5b. Missing created_at -> INVALID_SCHEMA; >30d or >5m future -> EXPIRED_REQUEST
    let missingDateReq = jsonData([
        "schema_version": 1,
        "source": "muse",
        "idempotency_key": "no-date-1",
        "op": "propose_manual_session",
        "title": "缺日期测试",
        "occurred_day": "2026-12-09",
        "time_zone": "Asia/Shanghai",
        "recorded_minutes": 20,
        "is_estimated": true
    ])
    if case let .rejected(code, _) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: missingDateReq, against: FocusState(), authorizedScopes: allowedScopes, at: bridgeNow
    ) {
        check(code == .INVALID_SCHEMA, "write request missing created_at must be rejected as INVALID_SCHEMA")
    } else { fatalError("missing created_at must be rejected") }

    let expiredReq = jsonData([
        "schema_version": 1,
        "source": "muse",
        "created_at": isoUTC(bridgeNow.addingTimeInterval(-31 * 24 * 3600)),
        "idempotency_key": "old-31d",
        "op": "propose_reflection",
        "day_key": "2026-12-09",
        "takeaway": "过期测试"
    ])
    if case let .rejected(code, _) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: expiredReq, against: FocusState(), authorizedScopes: allowedScopes, at: bridgeNow
    ) {
        check(code == .EXPIRED_REQUEST, "request older than 30d window rejected as EXPIRED_REQUEST")
    } else { fatalError("expired request must be rejected") }

    let futureReq = jsonData([
        "schema_version": 1,
        "source": "muse",
        "created_at": isoUTC(bridgeNow.addingTimeInterval(600)),
        "idempotency_key": "future-10m",
        "op": "propose_reflection",
        "day_key": "2026-12-09",
        "takeaway": "未来时间测试"
    ])
    if case let .rejected(code, _) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: futureReq, against: FocusState(), authorizedScopes: allowedScopes, at: bridgeNow
    ) {
        check(code == .EXPIRED_REQUEST, "request >5m in future rejected as EXPIRED_REQUEST")
    } else { fatalError("future-skew request must be rejected") }

    // 5c. sync_tasks incomplete / empty / unauthorized / applied / crash replay / stale version / local drift
    var bState = FocusState()
    let localTodoID = bState.addTodo(title: "本地自建任务（永不导出）", tags: ["个人"], at: bridgeNow)!

    let incompleteReq = jsonData([
        "schema_version": 1, "source": "muse", "created_at": isoUTC(bridgeNow),
        "idempotency_key": "inc-1", "op": "sync_tasks", "scope": "daily_study_plan",
        "snapshot_version": 1, "is_complete_snapshot": false,
        "tasks": [["external_id": "t1", "title": "高数复习"]]
    ])
    if case let .rejected(code, _) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: incompleteReq, against: bState, authorizedScopes: allowedScopes, at: bridgeNow
    ) {
        check(code == .INCOMPLETE_SNAPSHOT, "is_complete_snapshot=false rejected without archiving")
    } else { fatalError("incomplete snapshot must fail") }

    let emptyTasksReq = jsonData([
        "schema_version": 1, "source": "muse", "created_at": isoUTC(bridgeNow),
        "idempotency_key": "empty-1", "op": "sync_tasks", "scope": "daily_study_plan",
        "snapshot_version": 1, "is_complete_snapshot": true, "tasks": []
    ])
    if case let .rejected(code, _) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: emptyTasksReq, against: bState, authorizedScopes: allowedScopes, at: bridgeNow
    ) {
        check(code == .INCOMPLETE_SNAPSHOT, "empty snapshot fails closed as INCOMPLETE_SNAPSHOT")
    } else { fatalError("empty tasks snapshot must fail") }

    let syncV1Data = jsonData([
        "schema_version": 1,
        "source": "muse",
        "created_at": isoUTC(bridgeNow),
        "idempotency_key": "sync-v1-key",
        "op": "sync_tasks",
        "scope": "daily_study_plan",
        "snapshot_version": 1,
        "is_complete_snapshot": true,
        "tasks": [
            ["external_id": "ext-math-1", "title": "完成不定积分练习", "tags": ["数学"]],
            ["external_id": "ext-os-2", "title": "页表实验", "tags": ["OS"]]
        ]
    ])
    guard case let .pendingConfirmation(syncV1Prop) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: syncV1Data, against: bState, authorizedScopes: allowedScopes, at: bridgeNow
    ) else { fatalError("valid sync_tasks v1 should produce pendingConfirmation") }
    check(syncV1Prop.expectedLocalRevision == bState.localStateRevision &&
          !syncV1Prop.localComputedContentHash.isEmpty &&
          syncV1Prop.syncDiff?.added.count == 2 &&
          syncV1Prop.syncDiff?.localUntouchedCount == 1,
          "sync_tasks v1 proposal binds 6-tuple metadata and leaves local tasks untouched")
    check(bState.todos.count == 1, "unconfirmed proposal mutates zero todos")

    // Apply sync_tasks v1
    guard case let .success(syncV1Receipt) = BridgeContract.applyConfirmedProposal(
        syncV1Prop, to: &bState, at: bridgeNow
    ) else { fatalError("apply sync_tasks v1 failed") }
    check(syncV1Receipt.status == "applied" && bState.todos.count == 3 &&
          bState.appliedSnapshotVersions["muse|daily_study_plan"] == 1 &&
          bState.appliedRequestLedger["muse|sync-v1-key"]?.localPayloadSHA256 == syncV1Prop.localComputedContentHash &&
          bState.appliedRequestLedger["muse|sync-v1-key"]?.requestCreatedAt == syncV1Prop.envelope.createdAt,
          "applied sync_tasks updates snapshot version and stores local SHA256 + requestCreatedAt in ledger")

    // Complete local task and ext-math-1; also start running live timer on ext-os-2 (REQ-B2)
    bState.toggleTodo(id: localTodoID, at: bridgeNow)
    let mathTodoID = bState.todos.first { $0.externalID == "ext-math-1" }!.id
    let osTodoID = bState.todos.first { $0.externalID == "ext-os-2" }!.id
    bState.toggleTodo(id: mathTodoID, at: bridgeNow)
    bState.startWork(name: "页表实验", seconds: 1500, todoID: osTodoID, at: bridgeNow)

    // Replay same sync-v1-key (key order shuffled!) -> Step 1 MUST return duplicateIgnored before STALE_SNAPSHOT_VERSION
    let syncV1Reordered = Data(#"{"tasks":[{"tags":["数学"],"title":"完成不定积分练习","external_id":"ext-math-1"},{"tags":["OS"],"title":"页表实验","external_id":"ext-os-2"}],"is_complete_snapshot":true,"snapshot_version":1,"scope":"daily_study_plan","op":"sync_tasks","idempotency_key":"sync-v1-key","created_at":"\#(isoUTC(bridgeNow))","source":"muse","schema_version":1}"#.utf8)
    if case let .duplicateIgnored(dupRec) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: syncV1Reordered, against: bState, authorizedScopes: allowedScopes, at: bridgeNow.addingTimeInterval(60)
    ) {
        check(dupRec.status == "duplicate_ignored", "crash-replay with same key and content returns duplicate_ignored prior to stale check")
    } else { fatalError("replay must return duplicateIgnored") }

    // Different payload under same key -> IDEMPOTENCY_CONFLICT
    let alteredKeyReq = jsonData([
        "schema_version": 1, "source": "muse", "created_at": isoUTC(bridgeNow),
        "idempotency_key": "sync-v1-key", "op": "sync_tasks", "scope": "daily_study_plan",
        "snapshot_version": 2, "is_complete_snapshot": true,
        "tasks": [["external_id": "ext-math-1", "title": "篡改版", "tags": ["数学"]]]
    ])
    if case let .rejected(code, _) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: alteredKeyReq, against: bState, authorizedScopes: allowedScopes, at: bridgeNow
    ) {
        check(code == .IDEMPOTENCY_CONFLICT, "same key with altered payload raises IDEMPOTENCY_CONFLICT")
    } else { fatalError("altered payload must raise IDEMPOTENCY_CONFLICT") }

    // New key with old snapshot_version -> STALE_SNAPSHOT_VERSION
    let staleVerReq = jsonData([
        "schema_version": 1, "source": "muse", "created_at": isoUTC(bridgeNow),
        "idempotency_key": "sync-v1-newkey", "op": "sync_tasks", "scope": "daily_study_plan",
        "snapshot_version": 1, "is_complete_snapshot": true,
        "tasks": [["external_id": "ext-math-1", "title": "旧版重投"]]
    ])
    if case let .rejected(code, _) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: staleVerReq, against: bState, authorizedScopes: allowedScopes, at: bridgeNow
    ) {
        check(code == .STALE_SNAPSHOT_VERSION, "new key with stale snapshot_version rejected")
    } else { fatalError("stale version must be rejected") }

    // Local-edit drift check (B2 #4): preview v2, edit ext-math-1 locally, then confirm -> PREVIEW_STALE
    let syncV2Data = jsonData([
        "schema_version": 1, "source": "muse", "created_at": isoUTC(bridgeNow),
        "idempotency_key": "sync-v2-key", "op": "sync_tasks", "scope": "daily_study_plan",
        "snapshot_version": 2, "is_complete_snapshot": true,
        "tasks": [["external_id": "ext-math-1", "title": "完成不定积分第2版", "tags": ["数学"]]]
    ])
    guard case let .pendingConfirmation(syncV2Prop) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: syncV2Data, against: bState, authorizedScopes: allowedScopes, at: bridgeNow
    ) else { fatalError("v2 proposal must be created") }
    bState.renameTodo(id: mathTodoID, title: "用户本地改名后的积分任务")
    if case let .failure(err) = BridgeContract.applyConfirmedProposal(syncV2Prop, to: &bState, at: bridgeNow) {
        check(err == .PREVIEW_STALE, "local edit of affected task while preview is open catches drift with PREVIEW_STALE")
    } else { fatalError("local drift must be caught") }

    // Re-evaluate v2 cleanly, confirm: withdraws ext-os-2 non-destructively (preserving activeTodoID!), preserves math isCompleted & local task!
    guard case let .pendingConfirmation(syncV2Fresh) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: syncV2Data, against: bState, authorizedScopes: allowedScopes, at: bridgeNow
    ), case .success = BridgeContract.applyConfirmedProposal(syncV2Fresh, to: &bState, at: bridgeNow) else {
        fatalError("fresh v2 confirmation must apply")
    }
    let mathAfterV2 = bState.todos.first { $0.id == mathTodoID }!
    let osAfterV2 = bState.todos.first { $0.id == osTodoID }!
    check(mathAfterV2.isCompleted && mathAfterV2.completedAt != nil &&
          osAfterV2.isArchivedBySync && bState.activeTodoID == osTodoID && bState.seriesTodoID == nil &&
          bState.todos.contains { $0.id == localTodoID },
          "sync_tasks v2 preserves completed status & local task, archives removed task without breaking running activeTodoID")

    // Complete the live work on osTodoID to verify historical ownership survives archive-by-sync
    bState.tick(at: bridgeNow.addingTimeInterval(1500))
    check(bState.records.first?.todoID == osTodoID && bState.records.first?.seconds == 1500,
          "running session attributes cleanly to archived task")

    // User rejection -> previously_rejected on replay; reflection -> shareWithMuse=false forced
    let rejBackfillReq = jsonData([
        "schema_version": 1, "source": "muse", "created_at": isoUTC(bridgeNow),
        "idempotency_key": "rej-backfill-1", "op": "propose_manual_session",
        "title": "被用户拒绝的补录", "occurred_day": "2026-12-08",
        "time_zone": "Asia/Shanghai", "recorded_minutes": 30, "is_estimated": true
    ])
    guard case let .pendingConfirmation(rejProp) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: rejBackfillReq, against: bState, authorizedScopes: allowedScopes, at: bridgeNow
    ) else { fatalError("reject test proposal failed") }
    let ledgerBeforeExpiredRejection = bState.appliedRequestLedger
    let revisionBeforeExpiredRejection = bState.localStateRevision
    for now in [
        bridgeNow.addingTimeInterval(BridgeContract.acceptanceWindowSeconds + 1),
        bridgeNow.addingTimeInterval(-BridgeContract.futureSkewToleranceSeconds - 1)
    ] {
        if case .failure(.EXPIRED_REQUEST) = BridgeContract.rejectProposal(rejProp, in: &bState, at: now) {
            check(bState.appliedRequestLedger == ledgerBeforeExpiredRejection &&
                  bState.localStateRevision == revisionBeforeExpiredRejection,
                  "a request outside its acceptance window cannot record a rejection")
        } else { fatalError("rejection must use the same time window as confirmation") }
    }
    guard case let .success(rejRec) = BridgeContract.rejectProposal(rejProp, in: &bState, at: bridgeNow) else {
        fatalError("user rejection should succeed on non-finalized proposal")
    }
    check(rejRec.status == "rejected_by_user" && bState.records.count == 1, "user rejection records ledger status without adding session")
    if case let .failure(dupRejErr) = BridgeContract.rejectProposal(rejProp, in: &bState, at: bridgeNow.addingTimeInterval(5)) {
        check(dupRejErr == .IDEMPOTENCY_CONFLICT, "R2 rejecting an already-rejected proposal returns IDEMPOTENCY_CONFLICT")
    } else { fatalError("rejectProposal must reject finalized ledger entries") }
    if case let .failure(appliedRejErr) = BridgeContract.rejectProposal(syncV1Prop, in: &bState, at: bridgeNow.addingTimeInterval(5)),
       bState.appliedRequestLedger["muse|sync-v1-key"]?.status == .applied {
        check(appliedRejErr == .IDEMPOTENCY_CONFLICT, "R2 rejecting an already-applied proposal refuses to overwrite finalized ledger")
    } else { fatalError("rejectProposal must never overwrite an .applied ledger entry") }
    if case let .previouslyRejected(prevRec) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: rejBackfillReq, against: bState, authorizedScopes: allowedScopes, at: bridgeNow.addingTimeInterval(30)
    ) {
        check(prevRec.status == "previously_rejected", "replaying rejected request returns previously_rejected and never re-queues")
    } else { fatalError("rejected replay must return previouslyRejected") }

    let museRefReq = jsonData([
        "schema_version": 1, "source": "muse", "created_at": isoUTC(bridgeNow),
        "idempotency_key": "muse-ref-1", "op": "propose_reflection",
        "day_key": "2026-12-09", "scope": "daily_study_plan",
        "todo_external_id": "ext-math-1", "takeaway": "Muse 整理的一句", "mood_tag": "顺畅"
    ])
    guard case let .pendingConfirmation(mRefProp) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: museRefReq, against: bState, authorizedScopes: allowedScopes, at: bridgeNow
    ), case .success = BridgeContract.applyConfirmedProposal(mRefProp, to: &bState, at: bridgeNow) else {
        fatalError("muse reflection apply failed")
    }
    check(bState.reflections.count == 1 && !bState.reflections[0].shareWithMuse,
          "confirmed Muse reflection defaults strictly to shareWithMuse=false")

    // Ledger 45d retention pruning retains <=45d (incl. rejected) and prunes >45d
    let oldEntryTime = bridgeNow.addingTimeInterval(-46 * 24 * 3600)
    bState.appliedRequestLedger["muse|expired-46d"] = AppliedRequestRecord(
        localPayloadSHA256: "abc", status: .applied, appliedAt: oldEntryTime, requestCreatedAt: oldEntryTime, targetID: nil
    )
    bState.pruneExpiredLedgerEntries(at: bridgeNow)
    check(bState.appliedRequestLedger["muse|expired-46d"] == nil &&
          bState.appliedRequestLedger["muse|rej-backfill-1"] != nil,
          "pruneExpiredLedgerEntries drops >45d entries while keeping <=45d rejected & applied records")

    // 5d. Strict Row-Level & Field-Level Allowlist Export Checks (B4)
    let summaryDTO = BridgeContract.buildSummaryExport(
        state: bState, day: dec09Morning, authorizedScopes: allowedScopes, exportedAt: bridgeNow, calendar: shCal
    )
    let summaryObj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(summaryDTO)) as! [String: Any]
    let expectedSummaryKeys: Set<String> = [
        "schema_version", "exported_at", "freshness_hint", "day_key",
        "live_seconds", "confirmed_backfill_seconds", "has_estimated_entries",
        "by_category_seconds", "completed_tasks_count",
        "authorized_scope_tasks_count", "shared_reflections_count"
    ]
    check(Set(summaryObj.keys) == expectedSummaryKeys,
          "BridgeSummaryExport JSON emits EXACT 11 §5.4 allowlist keys (no authorized_scope / excluded_local_tasks_count)")
    check(summaryDTO.completed_tasks_count == 1 && summaryDTO.authorized_scope_tasks_count == 2 && summaryDTO.shared_reflections_count == 0,
          "completed_tasks_count counts ONLY authorized completions (1) and ignores completed local task; shared reflections = 0")

    let tasksDTO = BridgeContract.buildTasksExport(
        state: bState, authorizedScopes: allowedScopes, exportedAt: bridgeNow, calendar: shCal
    )
    let tasksObj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(tasksDTO)) as! [String: Any]
    let exportedTaskRows = tasksObj["tasks"] as! [[String: Any]]
    check(exportedTaskRows.count == 2 &&
          !exportedTaskRows.contains { ($0["title"] as? String) == "本地自建任务（永不导出）" } &&
          Set(exportedTaskRows[0].keys) == ["id", "external_id", "scope", "title", "tags", "isCompleted", "completedDayKey", "isArchivedBySync"],
          "tasks.json excludes pure local tasks and emits exact 8 §5.4 keys")

    let sharedRefBefore = BridgeContract.buildSharedReflectionsExport(
        state: bState, authorizedScopes: allowedScopes, exportedAt: bridgeNow
    )
    check(sharedRefBefore.reflections.isEmpty, "reflections_shared.json is empty when shareWithMuse=false")
    bState.setReflectionShared(id: bState.reflections[0].id, shared: true, at: bridgeNow)
    let sharedRefAfter = BridgeContract.buildSharedReflectionsExport(
        state: bState, authorizedScopes: allowedScopes, exportedAt: bridgeNow
    )
    let sharedRefObj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(sharedRefAfter)) as! [String: Any]
    let refRows = sharedRefObj["reflections"] as! [[String: Any]]
    check(refRows.count == 1 &&
          Set(refRows[0].keys) == ["id", "day_key", "todo_external_id", "takeaway", "blocker", "mood_tag"],
          "reflections_shared.json exports shared reflection with exact 6 §5.4 keys")

    let recentDTO = BridgeContract.buildRecentSessionsExport(
        state: bState, referenceDate: dec09Morning, authorizedScopes: allowedScopes, exportedAt: bridgeNow, calendar: shCal
    )
    let recentObj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(recentDTO)) as! [String: Any]
    let recentRows = recentObj["sessions"] as! [[String: Any]]
    check(recentRows.count == 1 &&
          Set(recentRows[0].keys) == ["id", "occurred_day_key", "primary_category", "actual_seconds", "source", "precision", "is_estimated", "todo_external_id"],
          "recent_sessions.json emits exact 8 §5.4 keys")

    // 5e. Valid FocusStore persistence fixture round-trip (B2 #7)
    let persistDir = FileManager.default.temporaryDirectory.appendingPathComponent("v17-persist-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: persistDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: persistDir) }
    let pStore = FocusStore(url: persistDir.appendingPathComponent("sessions.json"))
    try pStore.save(bState)
    let reloaded = try pStore.load()
    check(reloaded.schemaVersion == 2 &&
          reloaded.localStateRevision == bState.localStateRevision &&
          reloaded.appliedSnapshotVersions == bState.appliedSnapshotVersions &&
          reloaded.appliedRequestLedger["muse|sync-v1-key"]?.localPayloadSHA256 == syncV1Prop.localComputedContentHash &&
          reloaded.appliedRequestLedger["muse|sync-v1-key"]?.requestCreatedAt == syncV1Prop.envelope.createdAt &&
          reloaded.reflections.count == 1,
          "FocusStore round-trips schemaVersion, localStateRevision, localPayloadSHA256, requestCreatedAt, and reflections")

    // 5f. Round 2 Closure Tests: R6 (crash-free int parsing), R3 (post-preview full-scope drift),
    // R7 (backup provenance/symlink/recoverability), and Inconsistencies 1-3

    // R6: Non-representable JSON numbers in schema_version / snapshot_version / recorded_minutes never trap
    let extremeNumbers: [String] = ["9223372036854775808", "-9223372036854775809", "1e308", "1.5", "true"]
    for rawNum in extremeNumbers {
        let badSchemaData = Data("""
        {"schema_version":\(rawNum),"source":"muse","created_at":"\(isoUTC(bridgeNow))","idempotency_key":"r6-s-\(rawNum)","op":"propose_reflection","day_key":"2026-12-09","takeaway":"test"}
        """.utf8)
        if case let .rejected(code, _) = BridgeContract.evaluateIncomingRequest(
            rawJSONData: badSchemaData, against: bState, authorizedScopes: allowedScopes, at: bridgeNow
        ) {
            check(code == .INVALID_SCHEMA, "R6 schema_version \(rawNum) rejected cleanly without crash")
        } else { fatalError("R6 schema_version \(rawNum) must reject as INVALID_SCHEMA") }

        let badSnapData = Data("""
        {"schema_version":1,"source":"muse","created_at":"\(isoUTC(bridgeNow))","idempotency_key":"r6-sv-\(rawNum)","op":"sync_tasks","scope":"daily_study_plan","snapshot_version":\(rawNum),"is_complete_snapshot":true,"tasks":[{"external_id":"x1","title":"X"}]}
        """.utf8)
        if case let .rejected(code, _) = BridgeContract.evaluateIncomingRequest(
            rawJSONData: badSnapData, against: bState, authorizedScopes: allowedScopes, at: bridgeNow
        ) {
            check(code == .INVALID_SCHEMA, "R6 snapshot_version \(rawNum) rejected cleanly without crash")
        } else { fatalError("R6 snapshot_version \(rawNum) must reject as INVALID_SCHEMA") }

        let badMinData = Data("""
        {"schema_version":1,"source":"muse","created_at":"\(isoUTC(bridgeNow))","idempotency_key":"r6-m-\(rawNum)","op":"propose_manual_session","title":"X","occurred_day":"2026-12-09","time_zone":"Asia/Shanghai","recorded_minutes":\(rawNum),"is_estimated":true}
        """.utf8)
        if case let .rejected(code, _) = BridgeContract.evaluateIncomingRequest(
            rawJSONData: badMinData, against: bState, authorizedScopes: allowedScopes, at: bridgeNow
        ) {
            check(code == .INVALID_SCHEMA, "R6 recorded_minutes \(rawNum) rejected cleanly without crash")
        } else { fatalError("R6 recorded_minutes \(rawNum) must reject as INVALID_SCHEMA") }
    }

    // Inconsistency #1: Source allowlist/normalization + strict scope binding for todo_external_id
    for badSource in ["local", "other_ai"] {
        let badSrcReq = jsonData([
            "schema_version": 1, "source": badSource, "created_at": isoUTC(bridgeNow),
            "idempotency_key": "bad-src-\(badSource)", "op": "propose_reflection",
            "day_key": "2026-12-09", "takeaway": "reject unapproved source"
        ])
        if case let .rejected(code, _) = BridgeContract.evaluateIncomingRequest(
            rawJSONData: badSrcReq, against: bState, authorizedScopes: allowedScopes, at: bridgeNow
        ) {
            check(code == .INVALID_SCHEMA, "source '\(badSource)' rejected as INVALID_SCHEMA")
        } else { fatalError("unapproved source \(badSource) must be rejected") }
    }

    let upperMuseReplay = jsonData([
        "schema_version": 1, "source": "Muse", "created_at": isoUTC(bridgeNow),
        "idempotency_key": "muse-ref-1", "op": "propose_reflection",
        "day_key": "2026-12-09", "scope": "daily_study_plan",
        "todo_external_id": "ext-math-1", "takeaway": "Muse 整理的一句", "mood_tag": "顺畅"
    ])
    if case let .duplicateIgnored(dupUpper) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: upperMuseReplay, against: bState, authorizedScopes: allowedScopes, at: bridgeNow.addingTimeInterval(5)
    ) {
        check(dupUpper.source == "muse" && dupUpper.status == "duplicate_ignored",
              "mixed-case 'Muse' normalizes into same 'muse' idempotency ledger")
    } else { fatalError("normalized Muse replay must return duplicateIgnored") }

    let noScopeSession = jsonData([
        "schema_version": 1, "source": "muse", "created_at": isoUTC(bridgeNow),
        "idempotency_key": "noscope-s", "op": "propose_manual_session",
        "title": "缺 scope", "occurred_day": "2026-12-09", "time_zone": "Asia/Shanghai",
        "recorded_minutes": 20, "is_estimated": false, "todo_external_id": "ext-math-1"
    ])
    if case let .rejected(code, _) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: noScopeSession, against: bState, authorizedScopes: allowedScopes, at: bridgeNow
    ) {
        check(code == .INVALID_SCHEMA, "propose_manual_session with todo_external_id but nil scope rejected")
    } else { fatalError("nil scope with todo_external_id must reject") }

    let unauthScopeRef = jsonData([
        "schema_version": 1, "source": "muse", "created_at": isoUTC(bridgeNow),
        "idempotency_key": "unauth-r", "op": "propose_reflection",
        "day_key": "2026-12-09", "scope": "secret_scope",
        "todo_external_id": "ext-math-1", "takeaway": "跨范围尝试"
    ])
    if case let .rejected(code, _) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: unauthScopeRef, against: bState, authorizedScopes: allowedScopes, at: bridgeNow
    ) {
        check(code == .UNAUTHORIZED_SCOPE, "propose_reflection with unauthorized scope rejected")
    } else { fatalError("unauthorized scope must reject") }

    // R3: Post-preview new task in same (source, scope) with non-incoming external_id triggers PREVIEW_STALE (never silently archived)
    let syncV3Data = jsonData([
        "schema_version": 1, "source": "muse", "created_at": isoUTC(bridgeNow),
        "idempotency_key": "sync-v3-r3", "op": "sync_tasks", "scope": "daily_study_plan",
        "snapshot_version": 3, "is_complete_snapshot": true,
        "tasks": [["external_id": "ext-math-1", "title": "完成不定积分第2版", "tags": ["数学"]]]
    ])
    guard case let .pendingConfirmation(syncV3Prop) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: syncV3Data, against: bState, authorizedScopes: allowedScopes, at: bridgeNow
    ) else { fatalError("sync_tasks v3 proposal failed") }
    bState.todos.append(FocusTodo(
        title: "预览后同域新增任务",
        createdAt: bridgeNow,
        tags: ["数学"],
        source: .muse,
        externalScope: "daily_study_plan",
        externalID: "ext-post-preview"
    ))
    bState.localStateRevision += 1
    if case let .failure(r3Err) = BridgeContract.applyConfirmedProposal(syncV3Prop, to: &bState, at: bridgeNow) {
        let postPreviewTask = bState.todos.first { $0.externalID == "ext-post-preview" }!
        check(r3Err == .PREVIEW_STALE && !postPreviewTask.isArchivedBySync,
              "R3 post-preview task in same scope triggers PREVIEW_STALE instead of silent archiving")
    } else { fatalError("R3 must fail with PREVIEW_STALE") }

    // Inconsistency #2: Re-appearing archived Muse task sets wasArchivedBySync; keepLocal preserves archive status
    let unarchiveReq = jsonData([
        "schema_version": 1, "source": "muse", "created_at": isoUTC(bridgeNow),
        "idempotency_key": "sync-v4-keep-archived", "op": "sync_tasks", "scope": "daily_study_plan",
        "snapshot_version": 4, "is_complete_snapshot": true,
        "tasks": [
            ["external_id": "ext-math-1", "title": "完成不定积分第2版", "tags": ["数学"]],
            ["external_id": "ext-os-2", "title": "重提页表实验", "tags": ["OS", "系统"]],
            ["external_id": "ext-post-preview", "title": "预览后同域新增任务", "tags": ["数学"]]
        ]
    ])
    guard case let .pendingConfirmation(unarchProp) = BridgeContract.evaluateIncomingRequest(
        rawJSONData: unarchiveReq, against: bState, authorizedScopes: allowedScopes, at: bridgeNow
    ) else { fatalError("unarchive proposal failed") }
    let osDiff = unarchProp.syncDiff?.updated.first { $0.newItem.externalID == "ext-os-2" }
    check(osDiff?.wasArchivedBySync == true && osDiff?.newItem.tags == ["OS", "系统"],
          "Inconsistency #2 update diff captures wasArchivedBySync and new tags")
    guard case .success = BridgeContract.applyConfirmedProposal(
        unarchProp, userChoices: ["ext-os-2": .keepLocal], to: &bState, at: bridgeNow
    ) else { fatalError("keepLocal apply failed") }
    let osAfterKeepLocal = bState.todos.first { $0.externalID == "ext-os-2" }!
    check(osAfterKeepLocal.title == "页表实验" && osAfterKeepLocal.isArchivedBySync,
          "Inconsistency #2 keepLocal preserves original title, tags, and archived state")

    // Inconsistency #3: Decoded .local FocusTodo cannot bypass export filter even if legacy JSON has authorizedForBridgeExport=true
    let craftedLocalJSON = Data("""
    {"id":"\(UUID().uuidString)","title":"伪造导出的本地任务","isCompleted":false,"createdAt":0,"tags":[],"source":"local","externalScope":"daily_study_plan","externalID":"fake-ext","isArchivedBySync":false,"authorizedForBridgeExport":true}
    """.utf8)
    let craftedLocalTodo = try JSONDecoder().decode(FocusTodo.self, from: craftedLocalJSON)
    check(!BridgeContract.isTodoAuthorizedForExport(craftedLocalTodo, authorizedScopes: allowedScopes),
          "Inconsistency #3 pure .local FocusTodo is hard-excluded even if crafted JSON carries authorizedForBridgeExport=true")

    // R7: Existing corrupt, unrelated, or symlinked backup at pre-v1.7 location is never trusted
    do {
        // 1) Corrupt 10-byte pre-v1.7 in read-only dir refuses save and preserves original sessions.json
        let r7Dir1 = FileManager.default.temporaryDirectory.appendingPathComponent("r7-corrupt-ro-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: r7Dir1, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: r7Dir1.path)
            try? FileManager.default.removeItem(at: r7Dir1)
        }
        let r7Sessions1 = r7Dir1.appendingPathComponent("sessions.json")
        try v16Bytes.write(to: r7Sessions1)
        let r7Store1 = FocusStore(url: r7Sessions1)
        try Data("garbage-10".utf8).write(to: r7Store1.preV17BackupURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: r7Dir1.path)
        let loadedR7_1 = try r7Store1.load()
        var r7Threw1 = false
        do { try r7Store1.save(loadedR7_1) } catch FocusStoreError.preV17BackupUnavailable { r7Threw1 = true }
        let untouchedR7_1 = try Data(contentsOf: r7Sessions1)
        check(r7Store1.pendingPreV17Backup && r7Threw1 && untouchedR7_1 == v16Bytes,
              "R7 corrupt pre-v1.7 backup in read-only dir blocks save and keeps original intact")

        // 2) Valid-JSON-but-unrelated v2 file at pre-v1.7 path is NOT trusted as provenance backup
        let r7Dir2 = FileManager.default.temporaryDirectory.appendingPathComponent("r7-unrel-ro-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: r7Dir2, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: r7Dir2.path)
            try? FileManager.default.removeItem(at: r7Dir2)
        }
        let r7Sessions2 = r7Dir2.appendingPathComponent("sessions.json")
        try v16Bytes.write(to: r7Sessions2)
        let r7Store2 = FocusStore(url: r7Sessions2)
        var unrelatedState = FocusState()
        unrelatedState.name = "另一个有效v2备份"
        try JSONEncoder().encode(unrelatedState).write(to: r7Store2.preV17BackupURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: r7Dir2.path)
        let loadedR7_2 = try r7Store2.load()
        var r7Threw2 = false
        do { try r7Store2.save(loadedR7_2) } catch FocusStoreError.preV17BackupUnavailable { r7Threw2 = true }
        check(r7Store2.pendingPreV17Backup && r7Threw2,
              "R7 unrelated valid JSON at pre-v1.7 backup path is rejected")

        // 3) Symlink at pre-v1.7 path is rejected without overwriting symlink or target
        let r7Dir3 = FileManager.default.temporaryDirectory.appendingPathComponent("r7-symlink-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: r7Dir3, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: r7Dir3) }
        let r7Sessions3 = r7Dir3.appendingPathComponent("sessions.json")
        try v16Bytes.write(to: r7Sessions3)
        let decoyTarget = r7Dir3.appendingPathComponent("decoy.json")
        try v16Bytes.write(to: decoyTarget)
        let r7Store3 = FocusStore(url: r7Sessions3)
        try FileManager.default.createSymbolicLink(at: r7Store3.preV17BackupURL, withDestinationURL: decoyTarget)
        let loadedR7_3 = try r7Store3.load()
        var r7Threw3 = false
        do { try r7Store3.save(loadedR7_3) } catch FocusStoreError.preV17BackupUnavailable { r7Threw3 = true }
        let r7Attrs3 = try FileManager.default.attributesOfItem(atPath: r7Store3.preV17BackupURL.path)
        let r7SessBytes3 = try Data(contentsOf: r7Sessions3)
        check(r7Store3.pendingPreV17Backup && r7Threw3 &&
              (r7Attrs3[.type] as? FileAttributeType) == .typeSymbolicLink &&
              r7SessBytes3 == v16Bytes,
              "R7 symlinked pre-v1.7 backup is rejected and symlink/original remain untouched")

        // 4) Corrupt 10-byte regular pre-v1.7 file in writable dir is atomically replaced with true source bytes
        let r7Dir4 = FileManager.default.temporaryDirectory.appendingPathComponent("r7-writable-replace-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: r7Dir4, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: r7Dir4) }
        let r7Sessions4 = r7Dir4.appendingPathComponent("sessions.json")
        try v16Bytes.write(to: r7Sessions4)
        let r7Store4 = FocusStore(url: r7Sessions4)
        try Data("garbage-10".utf8).write(to: r7Store4.preV17BackupURL)
        _ = try r7Store4.load()
        let r7Replaced4 = try Data(contentsOf: r7Store4.preV17BackupURL)
        check(!r7Store4.pendingPreV17Backup && r7Replaced4 == v16Bytes,
              "R7 corrupt pre-v1.7 regular file in writable dir is replaced with verified source bytes")

        // 5) Post-load backup removal before first save: save() MUST re-verify and refuse overwrite until backup exists again
        let r7Dir5 = FileManager.default.temporaryDirectory.appendingPathComponent("r7-postload-tamper-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: r7Dir5, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: r7Dir5.path)
            try? FileManager.default.removeItem(at: r7Dir5)
        }
        let r7Sessions5 = r7Dir5.appendingPathComponent("sessions.json")
        try v16Bytes.write(to: r7Sessions5)
        let r7Store5 = FocusStore(url: r7Sessions5)
        let loadedR7_5 = try r7Store5.load()
        check(!r7Store5.pendingPreV17Backup && FileManager.default.fileExists(atPath: r7Store5.preV17BackupURL.path),
              "R7 initial writable load succeeds")
        try FileManager.default.removeItem(at: r7Store5.preV17BackupURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: r7Dir5.path)
        var r7Threw5 = false
        do { try r7Store5.save(loadedR7_5) } catch FocusStoreError.preV17BackupUnavailable { r7Threw5 = true }
        let untouchedR7_5 = try Data(contentsOf: r7Sessions5)
        check(r7Threw5 && r7Store5.pendingPreV17Backup && untouchedR7_5 == v16Bytes,
              "R7 deleting backup after load and locking dir blocks save and keeps sole V1.6 original intact")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: r7Dir5.path)
        try r7Store5.save(loadedR7_5)
        let recreatedBackup5 = try Data(contentsOf: r7Store5.preV17BackupURL)
        check(recreatedBackup5 == v16Bytes && !r7Store5.pendingPreV17Backup,
              "R7 once writable again, save restores verified backup before migrating sessions.json")

        // 6) Existing distinct recoverable historical backup is preserved untouched while current unmigrated bytes are saved to versioned backup
        let r7Dir6 = FileManager.default.temporaryDirectory.appendingPathComponent("r7-distinct-keep-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: r7Dir6, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: r7Dir6) }
        let r7Sessions6 = r7Dir6.appendingPathComponent("sessions.json")
        try v16Bytes.write(to: r7Sessions6)
        let r7Store6 = FocusStore(url: r7Sessions6)
        var distinctHistoryState = FocusState()
        distinctHistoryState.records = [FocusRecord(
            id: UUID(),
            name: "早期历史备份记录",
            startedAt: dec09Morning,
            endedAt: dec09Morning.addingTimeInterval(600),
            plannedSeconds: 600,
            completed: true,
            segments: [FocusSegment(start: dec09Morning, end: dec09Morning.addingTimeInterval(600))],
            tags: ["历史"]
        )]
        let distinctHistoryBytes = try JSONEncoder().encode(distinctHistoryState)
        try distinctHistoryBytes.write(to: r7Store6.preV17BackupURL)
        let loadedR7_6 = try r7Store6.load()
        try r7Store6.save(loadedR7_6)
        let keptOriginalBackup = try Data(contentsOf: r7Store6.preV17BackupURL)
        let r7Files6 = try FileManager.default.contentsOfDirectory(at: r7Dir6, includingPropertiesForKeys: nil)
        let versionedBackups = r7Files6.filter {
            $0.lastPathComponent.hasPrefix("sessions.pre-v1.7.") && $0.lastPathComponent != "sessions.pre-v1.7.json"
        }
        let versionedBytes6 = try versionedBackups.first.map { try Data(contentsOf: $0) }
        check(!r7Store6.pendingPreV17Backup &&
              keptOriginalBackup == distinctHistoryBytes &&
              versionedBackups.count == 1 &&
              versionedBytes6 == v16Bytes,
              "R7 distinct recoverable pre-v1.7 snapshot is preserved untouched and current original is saved under versioned backup name")
    }
}

// Phase 5: provider-bound manual intake. Existing Muse transport remains its own channel.
do {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let scope = "daily_study_plan"
    var state = FocusState()
    let when = BridgeContract.formatISO8601UTC(now)
    func request(_ source: String, _ key: String, _ operation: String, _ fields: [String: Any]) throws -> Data {
        let header: [String: Any] = [
            "schema_version": 1, "source": source, "idempotency_key": key,
            "created_at": when, "op": operation
        ]
        return try JSONSerialization.data(withJSONObject: header.merging(fields) { original, _ in original })
    }

    func stage(_ data: Data, _ channel: BridgeInputChannel) -> BridgeEvaluationResult {
        BridgeContract.evaluateIncomingRequest(
            rawJSONData: data, against: state, authorizedScopes: [scope, "unapproved"], at: now, channel: channel
        )
    }

    let fields = ["scope": scope, "external_id": "shared-example", "title": "Synthetic task"]
    let chat = try request("chatgpt", "same-key", "upsert_task", fields)
    let gem = try request("gemini", "same-key", "upsert_task", fields)
    let muse = try request("muse", "same-key", "upsert_task", fields)
    if case .rejected(.SOURCE_MISMATCH, _) = stage(chat, .museInbox),
       case .rejected(.SOURCE_MISMATCH, _) = stage(muse, .manual(.chatgpt)),
       case .rejected(.SOURCE_MISMATCH, _) = stage(gem, .manual(.chatgpt)) {
        check(true, "transport and explicit user selection bind the provider independently of JSON source")
    } else { fatalError("mismatched source was accepted") }
    let offScope = try request("gemini", "offscope", "upsert_task", [
        "scope": "unapproved", "external_id": "other", "title": "Synthetic task"
    ])
    if case .rejected(.UNAUTHORIZED_SCOPE, _) = stage(offScope, .manual(.gemini)) {
        check(true, "manual source cannot use an arbitrary scope even when passed to the evaluator")
    } else { fatalError("manual request used another scope") }
    for (data, channel) in [(chat, BridgeInputChannel.manual(.chatgpt)), (gem, .manual(.gemini)), (muse, .museInbox)] {
        guard case let .pendingConfirmation(pending) = stage(data, channel),
              case .success = BridgeContract.applyConfirmedProposal(pending, to: &state, at: now) else {
            fatalError("separate provider tasks should succeed")
        }
    }
    check(state.todos.count == 3 && Set(state.appliedRequestLedger.keys) == ["chatgpt|same-key", "gemini|same-key", "muse|same-key"],
          "same scope and external ID remain independent in tasks and idempotency by provider")
    if case let .duplicateIgnored(duplicate) = stage(chat, .manual(.chatgpt)) {
        check(duplicate.status == "duplicate_ignored", "manual replay of original envelope has no extra mutation")
    } else { fatalError("manual replay did not deduplicate") }

    let replaceGeminiPlan = try request("gemini", "complete-gemini", "sync_tasks", [
        "scope": scope, "snapshot_version": 1, "is_complete_snapshot": true,
        "tasks": [["external_id": "new-example", "title": "Replacement synthetic task"]]
    ])
    guard case let .pendingConfirmation(sync) = stage(replaceGeminiPlan, .manual(.gemini)),
          case .success = BridgeContract.applyConfirmedProposal(sync, to: &state, at: now) else {
        fatalError("provider-isolated snapshots should succeed")
    }
    check(state.todos.first { $0.source == .gemini && $0.externalID == "shared-example" }?.isArchivedBySync == true &&
          state.todos.filter { $0.source != .gemini }.allSatisfy { !$0.isArchivedBySync },
          "complete snapshot never archives another provider's rows")

    let day = FocusRecord.dayKey(for: now)
    let session = try request("chatgpt", "session-key", "propose_manual_session", [
        "occurred_day": day, "time_zone": TimeZone.current.identifier,
        "title": "Synthetic session", "recorded_minutes": 10, "is_estimated": false
    ])
    let reflection = try request("gemini", "reflection-key", "propose_reflection", [
        "day_key": day, "takeaway": "Synthetic note"
    ])
    for (data, channel) in [(session, BridgeInputChannel.manual(.chatgpt)), (reflection, .manual(.gemini))] {
        guard case let .pendingConfirmation(pending) = stage(data, channel),
              case .success = BridgeContract.applyConfirmedProposal(pending, to: &state, at: now) else {
            fatalError("manual notes and duration-only records should succeed")
        }
    }
    check(state.records.first?.source == .chatGPTAssistedConfirmed &&
          state.records.first?.startedAt == nil && state.records.first?.seconds == 600,
          "manual assisted session keeps its origin and uses only explicit duration")
    check(state.reflections.first?.source == .gemini && state.reflections.first?.shareWithMuse == false,
          "manual assistant note starts local only")
    let taskID = state.todos.first { $0.source == .chatgpt }!.id
    _ = try state.addDurationOnlyBackfill(
        name: "Synthetic linked backfill", occurredDayKey: day, timeZoneIdentifier: TimeZone.current.identifier,
        minutes: 6, tags: ["Sample private label"], todoID: taskID, at: now
    )
    _ = try state.addTimedBackfill(
        name: "Synthetic linked timed backfill", startedAt: now.addingTimeInterval(-600), endedAt: now,
        tags: ["Sample private label"], todoID: taskID, at: now
    )
    state.startWork(name: "Synthetic linked live work", seconds: 180, todoID: taskID, at: now)
    let projectID = state.addProject(name: "Synthetic move target", at: now)!
    state.relocateTodo(id: taskID, toProject: projectID)
    state.toggleTodo(id: taskID, at: now)
    state.toggleTodo(id: taskID, at: now) // Undo completion.
    state.relocateTodo(id: taskID, toProject: nil)
    state.deleteTodo(id: taskID) // Even unlinked live work retains its privacy, including after restart.
    state = try JSONDecoder().decode(FocusState.self, from: JSONEncoder().encode(state))
    state.stop(at: now.addingTimeInterval(60))
    check(state.records.count == 4 && state.records.allSatisfy(\.excludeFromMuseExport),
          "linked backfills and timer work retain export privacy after task move, completion undo, unlink and restart")
    state.reflections[0].shareWithMuse = true // decoder/old or unusual local edits must still be safe on export.
    let summary = BridgeContract.buildSummaryExport(state: state, day: now, authorizedScopes: [scope], exportedAt: now)
    let tasks = BridgeContract.buildTasksExport(state: state, authorizedScopes: [scope], exportedAt: now)
    let days = BridgeContract.buildRecentSessionsExport(state: state, referenceDate: now, authorizedScopes: [scope], exportedAt: now)
    let notes = BridgeContract.buildSharedReflectionsExport(state: state, authorizedScopes: [scope], exportedAt: now)
    check(summary.confirmed_backfill_seconds == 0 && summary.live_seconds == 0 && summary.shared_reflections_count == 0 &&
          tasks.tasks.count == 1 && days.sessions.isEmpty && notes.reflections.isEmpty,
          "manual assistant records do not enter legacy Muse exports")
    let forGemini = BridgeContract.buildManualTasksExport(state: state, provider: .gemini)
    let dto = try JSONSerialization.jsonObject(with: JSONEncoder().encode(forGemini)) as! [String: Any]
    let row = (dto["tasks"] as! [[String: Any]]).first!
    check(forGemini.tasks.count == 2 && Set(dto.keys) == ["schema_version", "source", "scope", "tasks"] &&
          Set(row.keys) == ["external_id", "title", "is_completed", "is_archived"],
          "manual task sharing has an explicit provider-scoped field allowlist")
}

print("PASS: \(checks) total checks including Phase 4.1 V1.7 domain, migration and BridgeContract tests")

// Pixel workspace uses only synthetic tasks and records.
do {
    var state = FocusState()
    let today = day(2026, 9, 28)
    let tomorrow = day(2026, 9, 29)
    let plan = TaskPlan(note: "example", priority: .high, goalMinutes: 90,
                        start: today, due: tomorrow, rule: .daily)
    let id = try state.saveTask(nil, title: "  Task  ", tags: ["Alpha", "alpha"], plan: plan, at: today)
    let original = state.todos[0]
    check(original.title == "Task" && original.tags == ["Alpha"], "planner trims titles and deduplicates tags")
    let decoded = try JSONDecoder().decode(FocusTodo.self, from: JSONEncoder().encode(original))
    check(decoded == original, "task plan survives encoding")
    var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as! [String: Any]
    legacy.removeValue(forKey: "plan")
    let old = try JSONDecoder().decode(FocusTodo.self, from: JSONSerialization.data(withJSONObject: legacy))
    check(old.plan == TaskPlan(), "old tasks remain open-ended and unscheduled")
    check(!plan.upcoming(at: today, calendar: cal) && plan.upcoming(at: day(2026,9,27), calendar: cal),
          "today includes a task on its start date")
    for bad in [TaskPlan(goalMinutes: 0), TaskPlan(start: tomorrow, due: today)] {
        do {
            try state.saveTask(original, title: "No", tags: [], plan: bad, at: today)
            check(false, "reject invalid plan")
        } catch TaskPlanError.invalid { check(state.todos == [original], "invalid plan is atomic") }
    }
    state.selectCurrentTodo(id)
    state.toggleTodo(id: id, at: today)
    check(state.currentTodo == nil && state.todos.count == 2, "completion creates next occurrence and clears selection")
    let next = state.todos[1]
    check(next.id != id && next.plan.successorID == nil && next.tags == original.tags &&
          next.plan.goalMinutes == 90 && !next.isCompleted, "next occurrence has fresh identity and inherited goal")
    check(next.plan.start == Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: today)),
          "repeat is scheduled on the next local day")
    state.toggleTodo(id: id, at: today)
    state.toggleTodo(id: id, at: today)
    check(state.todos.count == 2, "reopened occurrence cannot fork twice")
    do {
        try state.saveTask(original, title: "Old", tags: [], plan: plan, at: today)
        check(false, "stale edit must fail")
    } catch TaskPlanError.changed { check(state.todos[0].isCompleted, "stale edit preserves completion") }

    var pinned = FocusTodo(title: "Z", createdAt: today)
    pinned.plan.pinned = true
    let loose = FocusTodo(title: "A", createdAt: today)
    let tasks = [loose, pinned, original]
    check(TaskOrder.priority.sorted(tasks, seconds: [:]) == [pinned, original, loose], "pinned precedes priority")
    check(TaskOrder.manual.sorted(tasks, seconds: [:]) == [pinned, loose, original], "manual order stable inside pins")
    check(TaskOrder.long.sorted(tasks, seconds: [id: 30]).last == loose, "sort by recorded time")
    check(TaskOrder.due.sorted(tasks, seconds: [:])[1] == original, "missing deadline sorts last")

    state.records = [crossingRecord]
    try state.addDurationOnlyBackfill(name: "Sample", occurredDayKey: "2026-09-28",
                                      timeZoneIdentifier: cal.timeZone.identifier, minutes: 20, todoID: id, at: today)
    let activity = FocusActivity(records: state.records, calendar: cal)
    check(activity.count == 2 && activity.days.count == 2 && activity.days[today] == 2100,
          "heatmap splits across midnight and counts duration-only records once")
    check(activity.byTask[id] == 1200 && activity.byTask[next.id] == nil, "a repeat does not inherit focus seconds")
    check(activity.streak(through: today, calendar: cal) == 2 &&
          activity.streak(through: tomorrow, calendar: cal) == 0, "streak ends on selected local day")
}
print("PASS: \(checks) total checks including task plans and activity")

do {
    var s = FocusState()
    let t = day(2026, 9, 27, 23, 45)
    let task = s.addTodo(title: "Count", tags: ["A", "B"], at: t)!
    s.selectCurrentTodo(task)
    s.startWork(name: "Count", seconds: 60, todoID: task, timingMode: .countUp, at: t)
    s.tick(at: t.addingTimeInterval(600))
    check(s.phase == .work && s.deadline == nil && s.elapsedWorkSeconds(at: t.addingTimeInterval(600)) == 600,
          "count-up passes a default countdown duration without finishing")
    s.pause(at: t.addingTimeInterval(600))
    s.resume(at: t.addingTimeInterval(900))
    check(s.deadline == nil && s.timingMode == .countUp, "resume cannot introduce a countdown deadline")
    s.checkpoint = t.addingTimeInterval(990)
    var copy = try JSONDecoder().decode(FocusState.self, from: JSONEncoder().encode(s))
    copy.recover()
    check(copy.paused && copy.elapsedWorkSeconds(at: t.addingTimeInterval(3500)) == 690, "recovery excludes offline time")
    copy.finishCountUp(at: t.addingTimeInterval(4000))
    copy.finishCountUp(at: t.addingTimeInterval(4100))
    check(copy.phase == .workFinished && copy.rounds == 1 && copy.records.count == 1, "finish count-up exactly once")
    check(copy.records[0].seconds == 690 && copy.records[0].plannedSeconds == nil && copy.records[0].completed,
          "count-up records only active seconds with no invented target")
    check(copy.records[0].category == "A" && copy.records[0].todoID == task && copy.currentTodoID == task,
          "finishing one round does not complete its task")
    s.cancel(at: t.addingTimeInterval(990))
    check(s.records.isEmpty && s.phase == .idle, "cancel count-up records nothing")
}
print("PASS: \(checks) total checks including count-up")

// W2.2: exact ticks supply an independent oracle for both reporting dimensions.
do {
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(secondsFromGMT: 0)!
    let start = Date(timeIntervalSinceReferenceDate: 0)
    let foreign = FocusTodo(title: "QA", createdAt: start, source: .gemini)
    func timed(_ seconds: Double, _ tags: [String] = ["QA"], _ source: FocusRecordSource = .liveTimer,
               offset: Double = 0, hidden: Bool = false, linked: Bool = false) -> FocusRecord {
        let begin = start.addingTimeInterval(offset), end = begin.addingTimeInterval(seconds)
        return FocusRecord(id: UUID(), name: "QA", startedAt: begin, endedAt: end, plannedSeconds: nil,
                           completed: false, segments: [.init(start: begin, end: end)], tags: tags,
                           todoID: linked ? foreign.id : nil, source: source,
                           excludeFromMuseExport: hidden, isEstimated: hidden)
    }
    func export(_ records: [FocusRecord], day: Date? = nil) -> BridgeSummaryExport {
        var state = FocusState()
        state.records = records
        state.todos = [foreign]
        return BridgeContract.buildSummaryExport(state: state, day: day ?? start, authorizedScopes: [],
                                                 exportedAt: start, calendar: utc)
    }
    let small = [timed(0.49), timed(0.49, offset: 1), timed(0.49, offset: 2)]
    let g04 = export(small)
    check(g04.live_seconds == 1 && g04.by_category_seconds == ["QA": 1], "G04: three 0.49s earn one second")
    check(export([timed(0.50)]).live_seconds == 1 && export([timed(0.49)]).live_seconds == 0,
          "round the final nonnegative half up")
    check(export([timed(0.49), timed(0.50), timed(0.51)]).live_seconds == 2, "exact 1.5 rounds to two")
    let below = export([timed(0.49), timed(0.50, offset: 2), timed(0.51, offset: 4)])
    check(below.live_seconds == 1 && below.by_category_seconds == ["QA": 1],
          "actual segment differences just below 1.5 do not get an epsilon bonus")
    let empty = export([])
    check(empty.live_seconds == 0 && empty.confirmed_backfill_seconds == 0 &&
          empty.by_category_seconds.isEmpty && !empty.has_estimated_entries, "empty summary")
    let tied = [timed(0.375, ["B"], .manualLocal), timed(0.375, ["B"]), timed(0.375, ["A"], .manualLocal),
                timed(0.375, ["A", "ignored"])]
    let tie = export(tied)
    check(tie.by_category_seconds == ["A": 2, "B": 0] && tie.live_seconds == 1 && tie.confirmed_backfill_seconds == 1,
          "equal remainders use category identity then source; a secondary tag earns nothing")
    let same = export([timed(0.5, [], .manualLocal), timed(0.5, [])])
    check(same.by_category_seconds == ["未分类": 1] && same.live_seconds == 1 && same.confirmed_backfill_seconds == 0,
          "live precedes backfill for equal fractions within the same empty category")
    let ranked = export([timed(0.49, ["A"]), timed(0.49, ["A"]), timed(0.6, ["B"], .manualLocal),
                         timed(0.6, ["C"], .museAssistedConfirmed)])
    check(ranked.by_category_seconds == ["A": 1, "B": 1, "C": 0] && ranked.live_seconds == 1 &&
          ranked.confirmed_backfill_seconds == 1, "aggregate each cell before comparing remainders")
    let excluded = [timed(0.49, ["A"]), timed(0.9, ["B"], .chatGPTAssistedConfirmed),
                    timed(0.9, ["C"], .geminiAssistedConfirmed), timed(0.9, ["D"], hidden: true),
                    timed(0.9, ["E"], linked: true)]
    let allowed = export(excluded)
    check(allowed.live_seconds == 0 && allowed.confirmed_backfill_seconds == 0 &&
          allowed.by_category_seconds == ["A": 0] && !allowed.has_estimated_entries,
          "filtered sources, sticky privacy and foreign tasks cannot affect allocation or estimate flag")
    let local = FocusSummary(records: excluded, period: .day, date: start, calendar: utc)
    check(local.totals.reportedSeconds == 4 && local.totals.hasEstimated && local.categories.count == 5,
          "local analysis includes private records without expanding the export")
    let midnight = timed(1.25, ["night"], offset: -0.5)
    let note = FocusRecord(id: UUID(), name: "QA", startedAt: nil, endedAt: nil, plannedSeconds: nil,
                           completed: false, segments: [], recordedSeconds: 120, source: .manualLocal,
                           precision: .durationOnly, isEstimated: true,
                           occurredDayKey: FocusRecord.dayKey(for: start, calendar: utc))
    let prior = export([midnight, note], day: start.addingTimeInterval(-1)), current = export([midnight, note])
    check(prior.live_seconds == 1 && prior.confirmed_backfill_seconds == 0 && !prior.has_estimated_entries &&
          current.live_seconds == 1 && current.confirmed_backfill_seconds == 120 && current.has_estimated_entries &&
          note.startedAt == nil && note.segments.isEmpty, "clip timed segments before rounding and preserve duration-only day")
    let monthWindow = FocusSummary(records: [midnight, note], period: .month, date: start, calendar: utc)
    check(monthWindow.seconds == 120.75 && monthWindow.totals.reportedSeconds == 121 &&
          monthWindow.days.first?.reportedSeconds == 121,
          "chart raw fractions stay intact, daily labels use the allocated value")
    struct Generator: RandomNumberGenerator {
        var seed: UInt64 = 0x247104
        mutating func next() -> UInt64 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return seed
        }
    }
    var random = Generator()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let tags = [[], ["A"], ["a"], ["B", "A"], ["É"], ["e\u{301}"], ["Straße"], ["STRASSE"], ["数学"]]
    let sources: [FocusRecordSource] = [.liveTimer, .manualLocal, .museAssistedConfirmed, .chatGPTAssistedConfirmed]
    var batches = 0, generated = 0
    for batch in 0..<160 {
        var rows: [FocusRecord] = [], visible: [FocusRecord] = []
        var ticks = 0
        for index in 0..<80 {
            let units = Int.random(in: 0...2048, using: &random)
            let source = sources.randomElement(using: &random)!
            let hidden = Int.random(in: 0...7, using: &random) == 0
            let row = timed(Double(units) / 128, tags.randomElement(using: &random)!, source,
                            offset: Double(20 * index), hidden: hidden)
            rows.append(row)
            if !hidden && source != .chatGPTAssistedConfirmed {
                visible.append(row)
                ticks += units
            }
        }
        let expected = (ticks + 64) / 128
        let packet = export(rows)
        let local = FocusSummary(records: visible, period: .day, date: start, calendar: utc)
        check(packet.live_seconds + packet.confirmed_backfill_seconds == expected &&
              packet.by_category_seconds.values.reduce(0, +) == expected, "both margins match integer oracle \(batch)")
        check(packet.live_seconds >= 0 && packet.confirmed_backfill_seconds >= 0 &&
              packet.by_category_seconds.values.allSatisfy { $0 >= 0 }, "nonnegative allocations \(batch)")
        check(local.totals.reportedSeconds == expected && local.totals.liveSeconds == packet.live_seconds &&
              local.totals.backfillSeconds == packet.confirmed_backfill_seconds &&
              Dictionary(uniqueKeysWithValues: local.categories.map { ($0.name, $0.reportedSeconds) }) == packet.by_category_seconds,
              "local and export use identical seconds for identical scope \(batch)")
        let bytes = try encoder.encode(packet)
        let repeated = try encoder.encode(export(rows))
        rows.shuffle(using: &random)
        let shuffled = try encoder.encode(export(rows))
        check(bytes == repeated && repeated == shuffled, "byte-stable JSON across repeats and permutations \(batch)")
        batches += 1
        generated += rows.count
    }
    print("PASS: \(batches) fixed-seed permutations, \(generated) records, integer ticks and byte-identical JSON")
}
print("PASS: \(checks) total domain checks including W2 clock and reconciled summaries")

// A local duration edit changes the target, never the elapsed work or another timer.
do {
    let t = Date(timeIntervalSinceReferenceDate: 40000)
    var s = FocusState()
    s.startWork(name: "QA", seconds: 600, at: t)
    s.adjustWork(byMinutes: 5, at: t.addingTimeInterval(30))
    check(s.planned == 900 && s.remaining == 870 && s.deadline == t.addingTimeInterval(900),
          "adding time moves only this deadline")
    s.pause(at: t.addingTimeInterval(60))
    s.adjustWork(byMinutes: -5, at: t.addingTimeInterval(150))
    check(s.paused && s.deadline == nil && s.remaining == 540 && s.planned == 600,
          "a paused duration edit does not reopen work")
    s.resume(at: t.addingTimeInterval(180))
    s.adjustWork(byMinutes: -5, at: t.addingTimeInterval(420))
    check(s.planned == 600 && s.deadline == t.addingTimeInterval(720),
          "cannot shorten to zero remaining seconds")
    s.adjustWork(byMinutes: 5, at: t.addingTimeInterval(721))
    check(s.phase == .workFinished && s.records.first?.seconds == 600 && s.records.first?.segments.count == 2,
          "a late edit cannot revive an expired round or bill paused time")
    for mode in FocusTimingMode.allCases {
        var protected = FocusState()
        protected.startWork(name: "QA", seconds: 600, timingMode: mode,
                            assistantFocusID: mode == .fixed ? UUID() : nil, at: t)
        check(!protected.canAdjustWork(byMinutes: 5, at: t.addingTimeInterval(60)),
              "exclude one-shot authorizations, overtime and count-up")
    }
    var maxed = FocusState()
    maxed.startWork(name: "QA", seconds: 10800, at: t)
    check(!maxed.canAdjustWork(byMinutes: 5, at: t), "keep the 180 minute limit")
}
print("PASS: \(checks) total domain checks including active duration changes")

do {
    check(FocusRuler.minutes(from: 30, translation: 60) == 20, "dragging right slides earlier marks into the center")
    check(FocusRuler.minutes(from: 20, translation: -60) == 30, "reverse movement restores the duration")
    check(FocusRuler.minutes(from: 30, translation: 2) == 30, "ignore sub-tick drift")
    check(FocusRuler.minutes(from: 1, translation: 600) == 0 && FocusRuler.label(0) == "正计时",
          "left boundary is an open-ended session")
    check(FocusRuler.minutes(from: 239, translation: -600) == 240 && FocusRuler.label(240) == "4 小时",
          "stop at four hours")
    check(FocusRuler.label(75) == "1 小时 15 分钟", "mixed minutes format")
    let t = Date(timeIntervalSinceReferenceDate: 10000)
    var long = FocusState()
    long.startWork(name: "QA", seconds: 14400, at: t)
    check(!long.canAdjustWork(byMinutes: 5, at: t), "extended rounds retain the cap")
    long.adjustWork(byMinutes: -5, at: t.addingTimeInterval(30))
    check(long.planned == 14100 && long.deadline == t.addingTimeInterval(14100), "long round can be shortened")
    long.tick(at: t.addingTimeInterval(15000))
    check(long.records.first?.seconds == 14100, "long rounds still cap late ticks")
}
print("PASS: \(checks) total domain checks including the launch ruler")

do {
    for (before, target) in [(59,61),(65,75),(75,50),(4,1),(119,121),(239,240),(1,1)] {
        let turn = Double(target % 60) / 60
        check(RoundDial.minutes(turn: turn, near: before) == target, "wrap dial across noon")
    }
    check(RoundDial.minutes(turn: 0.05, near: 239) == 240, "dial stops at upper bound")
    check(RoundDial.minutes(turn: -0.05, near: 1) == 1, "dial stays in countdown")
    check(RoundDial.clock(3900) == "1:05:00" && RoundDial.clock(59) == "00:59", "clock format")
    var session = FocusState()
    session.takeBreak(seconds: 300, at: base)
    session.pause(at: base.addingTimeInterval(12))
    session.adjustBreak(byMinutes: 5, at: base.addingTimeInterval(100))
    check(session.paused && session.remaining == 588 && session.deadline == nil, "adjust paused rest")
    session.resume(at: base.addingTimeInterval(200))
    session.adjustBreak(byMinutes: -5, at: base.addingTimeInterval(203))
    check(session.deadline == base.addingTimeInterval(488), "rest shift retains elapsed time")
    session.tick(at: base.addingTimeInterval(488))
    check(session.phase == .restFinished && session.records.isEmpty && session.rounds == 0, "independent rest never counts")
}
print("PASS: \(checks) total domain checks including dial and breaks")

do {
    let overlap = statsRecord(day(2023,12,31,23,50), day(2024,1,1,0,10))
    let leap = statsRecord(day(2024,2,29,23,30), day(2024,3,1,0,30))
    let summary = FocusSummary(records: [overlap,leap], period: .year, date: day(2024,1,1), calendar: cal)
    check(summary.days.count == 366 && summary.totals.reportedSeconds == 4200, "leap year and cross-year credit")
    check(summary.days[0].seconds == 600 && summary.days[59].seconds == 1800 && summary.days[60].seconds == 1800, "annual buckets split at midnight")
    var repeating = FocusState()
    let original = TaskPlan(start: day(2024,2,28,10,5), due: day(2024,2,28,12,15), rule: .daily, startHasTime: true, dueHasTime: true)
    _ = try repeating.saveTask(nil, title: "QA", tags: [], plan: original, at: day(2024,2,28))
    repeating.todos[0].isCompleted = true
    repeating.scheduleSuccessor(for: 0, at: day(2024,2,28,11), calendar: cal)
    check(repeating.todos.last?.plan.start == day(2024,2,29,10,5) && repeating.todos.last?.plan.due == day(2024,2,29,12,15), "repeat retains local clock components")
}
print("PASS: \(checks) total domain checks including calendar precision")

do {
    var session = FocusState()
    session.startWork(name: "QA", seconds: 120, at: base)
    check(!session.offersEarlyFinish(at: base.addingTimeInterval(36)), "short stop prompt has two choices")
    session.pause(at: base.addingTimeInterval(36))
    check(!session.offersEarlyFinish(at: base.addingTimeInterval(136)), "pause cannot unlock early finish")
    session.resume(at: base.addingTimeInterval(136))
    check(!session.offersEarlyFinish(at: base.addingTimeInterval(159.99)) &&
          session.offersEarlyFinish(at: base.addingTimeInterval(160)), "one active minute unlocks the stop option")
    session.tick(at: base.addingTimeInterval(220))
    let saved = session.roundRecord!
    session.startRest(seconds: 300, at: base.addingTimeInterval(220))
    var stale = session
    try stale.deleteRecord(id: saved.id)
    stale.returnFromBreak(to: saved, at: base.addingTimeInterval(240))
    check(stale.phase == .restFinished && stale.roundRecord == nil, "deleted completion is not revived")
    session.pause(at: base.addingTimeInterval(230))
    session.returnFromBreak(to: saved, at: base.addingTimeInterval(270))
    check(session.phase == .workFinished && session.roundRecord == saved && !session.paused &&
          session.deadline == nil && session.restKind == nil && session.rounds == 1, "restore completed round after break")
    let restored = try JSONDecoder().decode(FocusState.self, from: JSONEncoder().encode(session))
    check(restored.roundRecord == saved, "returned round is valid after reload")
    session.extendRound(at: base.addingTimeInterval(280), continuous: false)
    check(session.timeLeft(at: base.addingTimeInterval(280)) == 180 && session.records == [saved],
          "return excludes break time and does not duplicate records")
}
print("PASS: \(checks) total domain checks including stop options and break return")
