import Foundation
import Darwin
import AppKit
import Combine
import CryptoKit
import SwiftUI

// Compile the real UI/bridge sources, but do not construct TBApp or launch windows.
// All IO is confined to a new child of QA13, never the live or existing QA sessions file.
let defaultQaRoot = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Containers/com.dilyar.TomatoBarPersonal.QA13/Data/Library/Application Support/TomatoBarPersonal")
let qaRoot: URL = {
    if let custom = ProcessInfo.processInfo.environment["TOMATOBAR_QA_ROOT"] {
        return URL(fileURLWithPath: custom)
    }
    do {
        try FileManager.default.createDirectory(at: defaultQaRoot, withIntermediateDirectories: true)
        let probe = defaultQaRoot.appendingPathComponent(".write_test_\(UUID().uuidString)")
        try Data("probe".utf8).write(to: probe)
        try FileManager.default.removeItem(at: probe)
        return defaultQaRoot
    } catch {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("TomatoBarPersonalQA13")
        try? FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        return tempRoot
    }
}()
let scratch = qaRoot.appendingPathComponent("review-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: scratch) }
let now = Date(timeIntervalSince1970: 1_800_000_000)
func record(_ tag: String) -> FocusRecord {
    FocusRecord(id: UUID(), name: "QA13 REVIEW", startedAt: now, endedAt: now.addingTimeInterval(60),
        plannedSeconds: 60, completed: true, segments: [FocusSegment(start: now, end: now.addingTimeInterval(60))], tags: [tag])
}
var checks = 0
func check(_ value: @autoclosure () -> Bool, _ name: String) {
    precondition(value(), name); checks += 1
}
// Obstruct a synthetic store temporarily without deleting its last known snapshot.
func blockSyntheticStore(_ directory: URL, message: String) throws {
    try FileManager.default.moveItem(at: directory, to: directory.appendingPathExtension("unavailable-fixture"))
    try Data(message.utf8).write(to: directory)
}

func restoreSyntheticStore(_ directory: URL) throws {
    try FileManager.default.removeItem(at: directory)
    try FileManager.default.moveItem(at: directory.appendingPathExtension("unavailable-fixture"), to: directory)
}

let a = record("Swift"), b = record("阅读")
var initial = FocusState()
initial.records = [a, b]
initial.rounds = 3
let store = FocusStore(url: scratch.appendingPathComponent("success/sessions.json"))
try store.save(initial)
let timer = TBTimer(store: store)
var historyEvents = 0
let observation = timer.history.objectWillChange.sink { historyEvents += 1 }
check(timer.editRecord(id: a.id, name: a.name, tags: ["swift"], styleChanges: ["swift": "star"]) == nil, "actual bridge style edit succeeds")
check(timer.categorySymbol("SWIFT") == "star", "actual bridge resolves ASCII override")
check(historyEvents == 1, "style-only edit publishes history even with unchanged records")
check(timer.deleteRecord(id: a.id) == nil, "actual bridge deletes by UUID")
check(timer.state.records.map(\.id) == [b.id] && timer.history.records.map(\.id) == [b.id], "history and state commit together")
let disk = try store.load()
check(disk.records.map(\.id) == [b.id] && disk.rounds == 3, "persisted delete preserves rounds")
check(timer.deleteRecord(id: a.id) != nil && timer.state.records.map(\.id) == [b.id], "repeated delete cannot remove another record")
timer.startWork()
check(timer.state.phase == .work && timer.state.startedAt != nil, "bridge starts a real work session")
timer.cancel()
check(timer.state.phase == .idle && timer.state.records.map(\.id) == [b.id] && timer.state.rounds == 3,
      "bridge cancel leaves no record and keeps rounds")
let diskAfterCancel = try store.load()
check(diskAfterCancel.phase == .idle && diskAfterCancel.records.map(\.id) == [b.id] && diskAfterCancel.rounds == 3
    && diskAfterCancel.startedAt == nil && diskAfterCancel.segments.isEmpty, "cancelled session persists as clean idle")

let failureParent = scratch.appendingPathComponent("failure")
let failingStore = FocusStore(url: failureParent.appendingPathComponent("sessions.json"))
try failingStore.save(initial)
let failing = TBTimer(store: failingStore)
// Turn ONLY this probe's own parent into a regular file to force createDirectory failure.
try FileManager.default.removeItem(at: failureParent)
try Data("QA13 write failure".utf8).write(to: failureParent)
check(failing.deleteRecord(id: a.id) != nil, "actual bridge returns write failure")
check(failing.state.records == initial.records && failing.history.records == initial.records, "failed delete preserves real bridge memory and history")
check(!failing.hasUnsavedChanges, "failed deletion does not invent an unsaved-change exit block")
check(failing.editRecord(id: a.id, name: "changed", tags: ["数学"], styleChanges: ["数学": "star"]) != nil,
      "actual bridge edit also returns write failure")
check(failing.state.records == initial.records && failing.state.categoryStyles.isEmpty, "failed edit preserves records and styles")

// P1 regression: the UI delta builder must keep removed keys with an explicit nil
// value; a bare `delta[key] = nil` on [Key: Value?] removes the key and the domain
// layer never learns the override should go away.
let delta = RecordEditor.styleDelta(initial: ["数学": "star", "阅读": "leaf"], current: ["阅读": "book"])
check(delta.keys.contains("数学") && delta["数学"] == .some(nil), "styleDelta keeps removals as explicit nil")
check(delta["阅读"] == "book" && delta.keys.count == 2, "styleDelta carries changes and nothing else")

// P3 regression: a completed-but-unsaved focus must not advance into rest.
let gateDir = scratch.appendingPathComponent("restgate")
let gateStore = FocusStore(url: gateDir.appendingPathComponent("sessions.json"))
var gate = FocusState()
gate.phase = .workFinished
gate.rounds = 1
gate.records = [record("复习")]
try gateStore.save(gate)
let gated = TBTimer(store: gateStore)
try blockSyntheticStore(gateDir, message: "QA13 rest gate")
gated.pause()
check(gated.storageError != nil, "rest-gate probe reached the failed-save state")
gated.startRest()
check(gated.state.phase == .workFinished, "startRest blocked while the completion is unsaved")
try restoreSyntheticStore(gateDir)
gated.retryStorage()
check(gated.storageError == nil, "retryStorage recovers once the disk is writable again")
gated.startRest()
check(gated.state.phase == .rest, "startRest proceeds after the record is on disk")
let gateOnDisk = try gateStore.load()
check(gateOnDisk.phase == .rest && gateOnDisk.records.count == 1, "rest advance persisted with the saved completion")

// P24 regression: a successful write must CLEAR the 30s failure backoff. Without the
// reset, the designed "≤5s of checkpoints lost on crash" guarantee silently degrades to
// ~30s right after the user recovers from a storage failure.
let backoffDir = scratch.appendingPathComponent("backoff")
let backoffStore = FocusStore(url: backoffDir.appendingPathComponent("sessions.json"))
var backoffSeed = FocusState()
backoffSeed.records = [record("复盘")]
try backoffStore.save(backoffSeed)
let recovering = TBTimer(store: backoffStore)
recovering.startWork()
check(recovering.state.phase == .work, "backoff probe started a work session")
try blockSyntheticStore(backoffDir, message: "QA13 backoff")
recovering.pause()
check(recovering.storageError != nil && recovering.lastFailedSave != .distantPast, "failed persist armed the 30s backoff")
try restoreSyntheticStore(backoffDir)
recovering.retryStorage()
check(recovering.storageError == nil && recovering.lastFailedSave == .distantPast, "manual retry success clears the backoff")
try blockSyntheticStore(backoffDir, message: "QA13 backoff")
recovering.cancel()
check(recovering.storageError != nil && recovering.lastFailedSave != .distantPast, "second failure re-armed the backoff")
try restoreSyntheticStore(backoffDir)
let backoffRecord = recovering.state.records[0]
check(recovering.editRecord(id: backoffRecord.id, name: "重命名", tags: backoffRecord.tags, expected: backoffRecord) == nil,
      "direct edit write succeeds once the disk is writable again")
check(recovering.lastFailedSave == .distantPast &&
      recovering.storageError == nil &&
      recovering.history.session.storageError == nil,
      "editRecord success clears the backoff, timer storageError, and history session storageError")
try blockSyntheticStore(backoffDir, message: "QA13 backoff")
recovering.startWork()
check(recovering.storageError != nil && recovering.history.session.storageError != nil,
      "failed write before deleteRecord surfaces storageError on both timer and history session")
try restoreSyntheticStore(backoffDir)
check(recovering.deleteRecord(id: backoffRecord.id) == nil,
      "deleteRecord succeeds once the disk is writable again")
check(recovering.lastFailedSave == .distantPast &&
      recovering.storageError == nil &&
      recovering.history.session.storageError == nil,
      "deleteRecord success clears the backoff, timer storageError, and history session storageError")

// P25 regression: the cancel dialog may only open while the session is still .work.
// pause() ticks first, so clicking at the exact deadline completes instead — the bridge
// must refuse to raise a dialog whose 「放弃这段」 would be a silent no-op.
let freezeDir = scratch.appendingPathComponent("freeze")
let freezeStore = FocusStore(url: freezeDir.appendingPathComponent("sessions.json"))
var freezeSeed = FocusState()
freezeSeed.records = [record("复盘")]
try freezeStore.save(freezeSeed)
let freezable = TBTimer(store: freezeStore)
freezable.startWork()
check(freezable.freezeForCancel(), "cancel dialog opens for live work")
check(freezable.state.phase == .work && freezable.state.paused, "freeze pauses without leaving the work phase")
freezable.cancel()
check(!freezable.freezeForCancel(), "idle session refuses the dialog")
check(gated.state.phase == .rest && !gated.freezeForCancel() && !gated.state.paused,
      "rest session refuses the dialog without freezing the rest")

// P26 regression across the real bridge: the UI hands its open-time snapshot to
// editRecord; a stale one returns the conflict message and nothing moves on disk.
let staleDraft = freezable.state.records[0]
check(freezable.editRecord(id: staleDraft.id, name: "另一窗口改名", tags: staleDraft.tags, expected: staleDraft) == nil,
      "bridge accepts a fresh snapshot edit")
check(freezable.editRecord(id: staleDraft.id, name: "旧草稿覆盖", tags: staleDraft.tags, expected: staleDraft) != nil,
      "bridge refuses the stale draft with an error")
let p26Disk = try freezeStore.load()
check(p26Disk.records[0].name == "另一窗口改名", "a refused bridge edit never reaches the disk")

// Todo continuation regression: a task selected for one Pomodoro set survives the rest
// boundary, so ReminderView's plain `startWork()` still attributes the next round.
let todoChainDir = scratch.appendingPathComponent("todo-chain")
let todoChainStore = FocusStore(url: todoChainDir.appendingPathComponent("sessions.json"))
var todoChainSeed = FocusState()
let chainTodoID = todoChainSeed.addTodo(title: "阅读章节", at: now)!
todoChainSeed.phase = .restFinished
todoChainSeed.name = "阅读章节"
todoChainSeed.rounds = 1
todoChainSeed.seriesTodoID = chainTodoID
try todoChainStore.save(todoChainSeed)
let todoChain = TBTimer(store: todoChainStore)
todoChain.setEventName("阅读章节")
todoChain.startWork()
check(todoChain.state.phase == .work && todoChain.state.activeTodoID == chainTodoID &&
      todoChain.state.seriesTodoID == chainTodoID,
      "bridge next round inherits the persisted todo series")
todoChain.stop()
check(todoChain.state.records.first?.todoID == chainTodoID && todoChain.state.seriesTodoID == nil,
      "bridge records the continued todo and ending the set clears continuation")

// Editing the name after rest is an explicit manual switch and must drop the carried task
// before the next focus starts.
let manualDir = scratch.appendingPathComponent("todo-manual-switch")
let manualStore = FocusStore(url: manualDir.appendingPathComponent("sessions.json"))
var manualSeed = FocusState()
let manualTodoID = manualSeed.addTodo(title: "任务 A", at: now)!
manualSeed.phase = .restFinished
manualSeed.name = "任务 A"
manualSeed.rounds = 1
manualSeed.seriesTodoID = manualTodoID
try manualStore.save(manualSeed)
let manualTimer = TBTimer(store: manualStore)
manualTimer.setEventName("手动任务")
check(manualTimer.state.seriesTodoID == nil, "manual name edit clears carried todo context")
manualTimer.startWork()
check(manualTimer.state.phase == .work && manualTimer.state.activeTodoID == nil,
      "manual next round does not inherit the previous todo")
let manualDisk = try manualStore.load()
// Skip rest via bridge: transitions to restFinished, preserves rounds, writes to disk.
let skipDir = scratch.appendingPathComponent("bridge-skip-rest")
let skipStore = FocusStore(url: skipDir.appendingPathComponent("sessions.json"))
var skipSeed = FocusState()
skipSeed.phase = .rest
skipSeed.rounds = 2
try skipStore.save(skipSeed)
let skipTimer = TBTimer(store: skipStore)
skipTimer.skipRest()
check(skipTimer.state.phase == .restFinished && skipTimer.state.rounds == 2,
      "bridge skipRest transitions to restFinished and keeps round count")
let skipDisk = try skipStore.load()
check(skipDisk.phase == .restFinished && skipDisk.rounds == 2,
      "bridge skipRest persists clean restFinished state without clearing rounds")

// Sticky currentTodo and start tags via bridge:
let currentTodoDir = scratch.appendingPathComponent("bridge-current-todo")
let currentTodoStore = FocusStore(url: currentTodoDir.appendingPathComponent("sessions.json"))
var currentTodoSeed = FocusState()
let todoWithTagsID = currentTodoSeed.addTodo(title: "期末复习", tags: ["学习", "考试"], at: now)!
try currentTodoStore.save(currentTodoSeed)
let currentTimer = TBTimer(store: currentTodoStore)
currentTimer.selectCurrentTodo(todoWithTagsID)
check(currentTimer.eventName == "期末复习" && currentTimer.state.currentTodoID == todoWithTagsID,
      "bridge selectCurrentTodo auto-fills eventName and sets currentTodoID")
currentTimer.startWork()
check(currentTimer.state.activeTags == ["学习", "考试"] && currentTimer.state.activeTodoID == todoWithTagsID,
      "bridge startWork inherits current todo tags and task ID")
currentTimer.stop()
check(currentTimer.state.records.first?.tags == ["学习", "考试"] &&
      currentTimer.state.records.first?.todoID == todoWithTagsID &&
      currentTimer.state.currentTodoID == todoWithTagsID,
      "bridge records inherited tags and keeps sticky current task after set completion")

// Free focus with draft tags via bridge:
currentTimer.selectCurrentTodo(nil)
currentTimer.setEventName("自主研究")
currentTimer.setDraftTags(["研究", "技术"])
currentTimer.startWork()
check(currentTimer.state.activeTags == ["研究", "技术"] && currentTimer.state.activeTodoID == nil,
      "bridge free focus uses draft tags and no task ID")
currentTimer.stop()
check(currentTimer.state.records.first?.tags == ["研究", "技术"] &&
      currentTimer.state.records.first?.category == "研究",
      "bridge free focus records draft tags and correct category")

// Projects via bridge:
let projectBridgeDir = scratch.appendingPathComponent("bridge-project")
let projectBridgeStore = FocusStore(url: projectBridgeDir.appendingPathComponent("sessions.json"))
var projectBridgeSeed = FocusState()
try projectBridgeStore.save(projectBridgeSeed)
let projectTimer = TBTimer(store: projectBridgeStore)
projectTimer.addProject(name: "考研数学", tags: ["考研"])
check(projectTimer.state.projects.count == 1 &&
      projectTimer.state.projects.first?.name == "考研数学" &&
      projectTimer.state.projects.first?.tags == ["考研"],
      "bridge addProject persists project and tags to state")
let projID = projectTimer.state.projects.first!.id
projectTimer.updateProject(id: projID, name: "考研数学一", tags: ["考研", "数一"])
check(projectTimer.state.projects.first?.name == "考研数学一" &&
      projectTimer.state.projects.first?.tags == ["考研", "数一"],
      "bridge updateProject updates project name and tags")
projectTimer.addTodo("高数第一章", tags: ["数学"], projectID: projID)
check(projectTimer.state.todos.count == 1 &&
      projectTimer.state.todos.first?.projectID == projID &&
      projectTimer.state.todos.first?.tags == ["考研", "数一", "数学"],
      "bridge addTodo with projectID inherits and merges parent project tags")
let subID = projectTimer.state.todos.first!.id
projectTimer.selectCurrentTodo(subID)
projectTimer.startWork()
projectTimer.stop()
check(projectTimer.state.records.first?.projectID == projID &&
      projectTimer.state.records.first?.todoID == subID &&
      projectTimer.state.records.first?.tags == ["考研", "数一", "数学"],
      "bridge session on project subtask writes projectID, todoID and inherited tags to record")
projectTimer.deleteProject(id: projID)
check(projectTimer.state.projects.isEmpty && projectTimer.state.todos.first?.projectID == nil,
      "bridge deleteProject safely detaches subtasks into loose todos")

// Garden palette & symbol mapping checks:
check(Garden.palette.contains { $0.symbol == "gearshape" && $0.label == "齿轮" },
      "Garden.palette exposes gearshape with 齿轮 label")
check(Garden.symbol("机械") == "gearshape" && Garden.symbol("工程") == "gearshape",
      "Garden.symbol maps 机械 and 工程 to gearshape")

func drainRunLoop(_ seconds: TimeInterval) {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline { RunLoop.main.run(until: min(deadline, Date().addingTimeInterval(0.01))) }
}

// Main-window summaries reuse a bounded snapshot, but edits with unchanged record
// count invalidate it. Task/style updates refresh the parent independently of ticks.
let snapshotStore = FocusStore(url: scratch.appendingPathComponent("snapshot/sessions.json"))
var snapshotSeed = FocusState()
let snapshotDate = Date()
let snapshotRecord = FocusRecord(id: UUID(), name: "QA SNAPSHOT", startedAt: snapshotDate,
    endedAt: snapshotDate.addingTimeInterval(60), plannedSeconds: 60, completed: true,
    segments: [FocusSegment(start: snapshotDate, end: snapshotDate.addingTimeInterval(60))], tags: ["Straße"])
snapshotSeed.records = [snapshotRecord]
try snapshotStore.save(snapshotSeed)
let snapshotTimer = TBTimer(store: snapshotStore)
let snapshots = snapshotTimer.history
check(Garden.symbol("Straße") == Garden.symbol("STRASSE"),
      "equivalent Unicode categories share the automatic chart symbol")
check(Garden.color("Straße") == Garden.color("STRASSE"),
      "equivalent Unicode categories share the automatic chart color")
_ = snapshots.summary(period: .day, date: snapshotDate)
_ = snapshots.summary(period: .day, date: snapshotDate)
check(snapshots.summaryBuildCount == 1, "repeated overview reads reuse one summary")
_ = snapshots.summary(period: .day, date: snapshotDate, category: "Straße")
_ = snapshots.summary(period: .day, date: snapshotDate, category: "STRASSE")
check(snapshots.summaryBuildCount == 2, "equivalent category filters reuse the selected summary")
check(snapshotTimer.editRecord(id: snapshotRecord.id, name: snapshotRecord.name, tags: ["数学"]) == nil,
      "snapshot fixture commits a same-count category edit")
check(snapshots.summary(period: .day, date: snapshotDate).categories.first?.name == "数学" && snapshots.summaryBuildCount == 3,
      "same-count edits invalidate cached category totals")
let buildsBeforeStyle = snapshots.summaryBuildCount
check(snapshotTimer.editRecord(id: snapshotRecord.id, name: snapshotRecord.name, tags: ["数学"], styleChanges: ["数学": "star"]) == nil,
      "snapshot fixture commits a style-only edit")
_ = snapshots.summary(period: .day, date: snapshotDate)
check(snapshots.summaryBuildCount == buildsBeforeStyle && snapshotTimer.categorySymbol("数学") == "star",
      "style-only edits keep valid totals while updating display styles")
var workspaceChanges = 0
let workspaceObservation = snapshots.objectWillChange.sink { workspaceChanges += 1 }
snapshotTimer.addProject(name: "QA PROJECT")
let snapshotProject = snapshotTimer.state.projects.last!.id
snapshotTimer.addTodo("QA TASK", projectID: snapshotProject)
let snapshotTask = snapshotTimer.state.todos.last!.id
snapshotTimer.selectCurrentTodo(snapshotTask)
check(workspaceChanges == 3 && snapshotTimer.eventName == "[QA PROJECT] · QA TASK",
      "project, task and selection mutations refresh the slow parent and format its title")
snapshotTimer.renameProject(id: snapshotProject, name: "QA RENAMED")
check(snapshotTimer.eventName == "[QA RENAMED] · QA TASK", "project rename refreshes the selected task title")
snapshotTimer.startWork()
workspaceChanges = 0
var clockChanges = 0
let clockObservation = snapshotTimer.objectWillChange.sink { clockChanges += 1 }
drainRunLoop(2.2)
check(clockChanges >= 2 && workspaceChanges == 0,
      "running seconds publish to the timer without invalidating main-window history/context")
snapshotTimer.cancel()
snapshotTimer.toggleTodo(id: snapshotTask)
check(snapshotTimer.state.currentTodoID == nil, "completing the selected task clears the unified current selection")
snapshotTimer.deleteTodo(id: snapshotTask)
check(snapshotTimer.state.todos.isEmpty, "deleting the task leaves no prepared-selection path")
withExtendedLifetime((workspaceObservation, clockObservation)) {}

// Renaming the carried task must not overwrite the event field once another task is the
// explicit current selection: the next round would otherwise record the selected task
// under the old task's new name.
let renameDir = scratch.appendingPathComponent("bridge-rename")
let renameStore = FocusStore(url: renameDir.appendingPathComponent("sessions.json"))
var renameSeed = FocusState()
let renameA = renameSeed.addTodo(title: "旧任务", at: now)!
let renameB = renameSeed.addTodo(title: "历史作业", at: now)!
renameSeed.currentTodoID = renameB
renameSeed.seriesTodoID = renameA
try renameStore.save(renameSeed)
let renameTimer = TBTimer(store: renameStore)
check(renameTimer.eventName == "历史作业", "init mirrors the selected task into the event field")
renameTimer.renameTodo(id: renameA, title: "旧任务改名")
check(renameTimer.state.currentTodoID == renameB && renameTimer.eventName == "历史作业",
      "renaming the carried task leaves the selected task's event field alone")
renameTimer.renameTodo(id: renameB, title: "历史作业改名")
check(renameTimer.eventName == "历史作业改名", "renaming the current task follows into the event field")

// The event field mirrors the display name (with project prefix), so echoing that value
// back must not be mistaken for a manual edit that drops the task selection.
let prefixDir = scratch.appendingPathComponent("bridge-prefix")
let prefixStore = FocusStore(url: prefixDir.appendingPathComponent("sessions.json"))
var prefixSeed = FocusState()
let prefixProject = prefixSeed.addProject(name: "QA PROJECT", at: now)!
let prefixTodo = prefixSeed.addTodo(title: "复习", projectID: prefixProject, at: now)!
try prefixStore.save(prefixSeed)
let prefixTimer = TBTimer(store: prefixStore)
prefixTimer.selectCurrentTodo(prefixTodo)
check(prefixTimer.eventName == "[QA PROJECT] · 复习", "selection fills the prefixed display name")
prefixTimer.setEventName("[QA PROJECT] · 复习")
check(prefixTimer.state.currentTodoID == prefixTodo, "echoing the prefixed name keeps the selection")
prefixTimer.updateProject(id: prefixProject, name: "QA RENAMED")
prefixTimer.setEventName("[QA RENAMED] · 复习")
check(prefixTimer.state.currentTodoID == prefixTodo, "a renamed project's prefixed name keeps the selection")
prefixTimer.setEventName("临时改名")
check(prefixTimer.state.currentTodoID == nil, "a genuinely manual name clears the selection")

// A successful reload must re-mirror the recovered selection: the field could otherwise
// still hold the name typed while the file was unreadable.
let reloadDir = scratch.appendingPathComponent("bridge-reload")
let reloadURL = reloadDir.appendingPathComponent("sessions.json")
let reloadStore = FocusStore(url: reloadURL)
var reloadSeed = FocusState()
let reloadTodo = reloadSeed.addTodo(title: "恢复任务", at: now)!
reloadSeed.currentTodoID = reloadTodo
try FileManager.default.createDirectory(at: reloadDir, withIntermediateDirectories: true)
try Data("broken".utf8).write(to: reloadURL)
let reloadTimer = TBTimer(store: reloadStore)
check(reloadTimer.storageError != nil, "reload probe starts from an unreadable file")
reloadTimer.setEventName("临时名字")
check(reloadTimer.eventName != "临时名字",
      "setEventName is gated while storageError is active on failed load")
// Model the user repairing a corrupt synthetic source outside the app's write path.
try JSONEncoder().encode(reloadSeed).write(to: reloadURL, options: .atomic)
reloadTimer.retryStorage()
check(reloadTimer.storageError == nil && reloadTimer.state.currentTodoID == reloadTodo,
      "retryStorage recovers the selection")
check(reloadTimer.eventName == "恢复任务", "a successful reload re-mirrors the recovered selection")

// B1-5: setEventName must also be gated under write failure so it never drops todo selection
// or attempts persist() while storageError is active.
reloadTimer.selectCurrentTodo(reloadTodo)
let reloadEventBeforeError = reloadTimer.eventName
try blockSyntheticStore(reloadDir, message: "blocker")
reloadTimer.startWork()
check(reloadTimer.storageError != nil && reloadTimer.state.currentTodoID == reloadTodo,
      "write failure surfaces storageError while preserving currentTodoID")
reloadTimer.setEventName("磁盘错误期间修改")
check(reloadTimer.eventName == reloadEventBeforeError && reloadTimer.state.currentTodoID == reloadTodo,
      "setEventName does not mutate eventName or currentTodoID under write storageError")
try restoreSyntheticStore(reloadDir)
reloadTimer.retryStorage()
reloadTimer.cancel()

// Bounded summary cache: eviction must drop only filtered summaries, so the unfiltered
// one every panel reads stays cached across a category switch.
let evictStore = FocusStore(url: scratch.appendingPathComponent("evict/sessions.json"))
var evictSeed = FocusState()
let evictRecord = FocusRecord(id: UUID(), name: "QA EVICT", startedAt: now,
    endedAt: now.addingTimeInterval(60), plannedSeconds: 60, completed: true,
    segments: [FocusSegment(start: now, end: now.addingTimeInterval(60))], tags: ["Straße"])
evictSeed.records = [evictRecord]
try evictStore.save(evictSeed)
let evictTimer = TBTimer(store: evictStore)
let evictHistory = evictTimer.history
_ = evictHistory.summary(period: .day, date: now)
_ = evictHistory.summary(period: .day, date: now, category: "Straße")
let buildsBeforeSwitch = evictHistory.summaryBuildCount
_ = evictHistory.summary(period: .day, date: now, category: "STRASSE")
check(evictHistory.summaryBuildCount == buildsBeforeSwitch, "equivalent filters still reuse one summary")
_ = evictHistory.summary(period: .day, date: now, category: "数学")
check(evictHistory.summaryBuildCount == buildsBeforeSwitch + 1, "a new filter builds exactly one summary")
_ = evictHistory.summary(period: .day, date: now)
check(evictHistory.summaryBuildCount == buildsBeforeSwitch + 1,
      "switching filtered categories never evicts the unfiltered summary")
// B3: 16-entry cache retains multiple filtered categories across switches and still keeps unfiltered on eviction
let multiCats = ["物理", "化学", "生物", "历史", "地理", "政治", "英语", "体育", "音乐", "美术"]
for cat in multiCats {
    _ = evictHistory.summary(period: .day, date: now, category: cat)
}
let buildsAfterTen = evictHistory.summaryBuildCount
for cat in multiCats {
    _ = evictHistory.summary(period: .day, date: now, category: cat)
}
check(evictHistory.summaryBuildCount == buildsAfterTen,
      "revisiting 10 filtered categories hits the expanded 16-entry summary cache")
for extra in 1...8 {
    _ = evictHistory.summary(period: .day, date: now, category: "扩展\(extra)")
}
let buildsBeforeUnfiltered = evictHistory.summaryBuildCount
_ = evictHistory.summary(period: .day, date: now)
check(evictHistory.summaryBuildCount == buildsBeforeUnfiltered,
      "eviction past 16 entries still preserves the unfiltered summary")

// Row controls read the coarse session state from history (P5 layering: the parent stays
// on history only), so phase transitions must publish there while plain ticks must not.
let sessionStore = FocusStore(url: scratch.appendingPathComponent("session/sessions.json"))
try sessionStore.save(FocusState())
let sessionTimer = TBTimer(store: sessionStore)
check(!sessionTimer.history.session.isTiming && !sessionTimer.history.session.needsAttention,
      "history session starts idle")
sessionTimer.startWork()
check(sessionTimer.history.session.isTiming && sessionTimer.history.session.storageError == nil,
      "starting work publishes the running session to history")
let sessionHistory = sessionTimer.history
let changesWhileStarting = sessionHistory.summaryBuildCount
sessionTimer.stop()
check(!sessionHistory.session.isTiming && sessionHistory.summaryBuildCount == changesWhileStarting,
      "stopping work publishes the idle session without touching summaries")

let calendarHistory = FocusHistory()
var calendarChanges = 0
let calendarObservation = calendarHistory.objectWillChange.sink { calendarChanges += 1 }
var reviewCalendar = Calendar(identifier: .gregorian)
reviewCalendar.timeZone = TimeZone(secondsFromGMT: 0)!
calendarHistory.updateCalendar(at: now, calendar: reviewCalendar)
calendarChanges = 0
calendarHistory.updateCalendar(at: now.addingTimeInterval(1), calendar: reviewCalendar)
check(calendarChanges == 0, "same-day seconds do not refresh the statistics parent")
calendarHistory.updateCalendar(at: now.addingTimeInterval(86_400), calendar: reviewCalendar)
check(calendarChanges == 1, "day rollover refreshes date headings even with unchanged records")
reviewCalendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
calendarHistory.updateCalendar(at: now.addingTimeInterval(86_400), calendar: reviewCalendar)
check(calendarChanges == 2, "calendar/time-zone changes refresh the parent independently of records")
withExtendedLifetime(calendarObservation) {}

// Status bar title stability & trailing-anchor geometry checks:
let savedShowTimer = UserDefaults.standard.object(forKey: "showTimerInMenuBar")
let savedWorkLen = UserDefaults.standard.object(forKey: "workIntervalLength")
defer {
    if let v = savedShowTimer { UserDefaults.standard.set(v, forKey: "showTimerInMenuBar") }
    else { UserDefaults.standard.removeObject(forKey: "showTimerInMenuBar") }
    if let v = savedWorkLen { UserDefaults.standard.set(v, forKey: "workIntervalLength") }
    else { UserDefaults.standard.removeObject(forKey: "workIntervalLength") }
}
let statusDir = scratch.appendingPathComponent("status-title")
let statusStore = FocusStore(url: statusDir.appendingPathComponent("sessions.json"))
try statusStore.save(FocusState())
let statusTimer = TBTimer(store: statusStore)
statusTimer.showTimerInMenuBar = true
statusTimer.workIntervalLength = 25
check(statusTimer.statusTitle == nil && !statusTimer.isStatusPaused, "idle status item has no title and is not paused")
statusTimer.startWork()
let runningTitle = statusTimer.statusTitle
check(runningTitle == statusTimer.timeLeft && !(runningTitle?.contains("Ⅱ") ?? true) && !statusTimer.isStatusPaused,
      "running status title omits pause prefix")
statusTimer.pause()
let pausedTitle = statusTimer.statusTitle
check(pausedTitle == runningTitle && !(pausedTitle?.contains("Ⅱ") ?? true) && statusTimer.isStatusPaused,
      "paused status title keeps identical text without Ⅱ prefix while marking paused")
statusTimer.showTimerInMenuBar = false
check(statusTimer.statusTitle == nil && statusTimer.isStatusPaused,
      "hiding menu bar timer clears title while preserving paused state for icon feedback")
statusTimer.togglePause()
check(statusTimer.statusTitle == nil && !statusTimer.isStatusPaused, "resuming clears paused state even when timer text is hidden")
statusTimer.stop()

var attentionSeed = FocusState()
attentionSeed.phase = .workFinished
let attentionStore = FocusStore(url: scratch.appendingPathComponent("status-attention/sessions.json"))
try attentionStore.save(attentionSeed)
let attentionTimer = TBTimer(store: attentionStore)
attentionTimer.showTimerInMenuBar = false
check(attentionTimer.statusTitle == "请确认" && !attentionTimer.isStatusPaused,
      "attention state always shows 请确认 even when timer text is hidden")

check(TBStatusItem.trailingAnchorRect(for: NSRect(x: 0, y: 0, width: 32, height: 22)) == NSRect(x: 0, y: 0, width: 32, height: 22),
      "idle bounds anchor to full 32pt width")
check(TBStatusItem.trailingAnchorRect(for: NSRect(x: 0, y: 0, width: 78, height: 22)) == NSRect(x: 46, y: 0, width: 32, height: 22),
      "running bounds anchor to trailing 32pt region")
check(TBStatusItem.trailingAnchorRect(for: NSRect(x: 0, y: 0, width: 86, height: 22)) == NSRect(x: 54, y: 0, width: 32, height: 22),
      "three-digit timer bounds anchor to trailing 32pt region")
check(TBStatusItem.trailingAnchorRect(for: NSRect(x: 0, y: 0, width: 18, height: 22)) == NSRect(x: 0, y: 0, width: 18, height: 22),
      "narrow bounds clamp trailing anchor width cleanly")

let emptyAttr = TBStatusItem.titleAttributedString(title: nil)
check(emptyAttr.string.isEmpty, "nil status title produces empty attributed string")
let activeAttr = TBStatusItem.titleAttributedString(title: "25:00")
let zeroAttr = TBStatusItem.titleAttributedString(title: "00:00")
let maxTwoDigitAttr = TBStatusItem.titleAttributedString(title: "99:59")
let maxThreeDigitAttr = TBStatusItem.titleAttributedString(title: "180:00")
let attentionAttr = TBStatusItem.titleAttributedString(title: "请确认")
check(activeAttr.string == " 25:00" && zeroAttr.string == " 00:00" && maxThreeDigitAttr.string == " 180:00",
      "attributed title keeps expected leading space and digits")
check(abs(activeAttr.size().width - zeroAttr.size().width) < 0.001 &&
      abs(activeAttr.size().width - maxTwoDigitAttr.size().width) < 0.001,
      "monospaced digit title width stays constant across running, paused, and digit ticks")
check(maxThreeDigitAttr.size().width > activeAttr.size().width && attentionAttr.size().width > 0,
      "three-digit timer and attention titles measure cleanly")
let titleColor = activeAttr.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
check(titleColor == NSColor.labelColor,
      "status title preserves dynamic NSColor.labelColor for menu-bar vibrancy")
var darkLuma: CGFloat = 0
var lightLuma: CGFloat = 1
NSAppearance(named: .vibrantDark)?.performAsCurrentDrawingAppearance {
    darkLuma = titleColor?.usingColorSpace(.sRGB)?.redComponent ?? 0
}
NSAppearance(named: .vibrantLight)?.performAsCurrentDrawingAppearance {
    lightLuma = titleColor?.usingColorSpace(.sRGB)?.redComponent ?? 1
}
check(darkLuma > 0.8 && lightLuma < 0.2,
      "status title color adapts dynamically between VibrantDark and VibrantLight")
check(abs(TBStatusItem.pausedButtonAlpha - 0.45) < 0.001,
      "paused state uses 0.45 button alpha without breaking template vibrancy")

statusTimer.workIntervalLength = 180
statusTimer.showTimerInMenuBar = true
statusTimer.startWork()
check(statusTimer.statusTitle == "180:00" && !statusTimer.isStatusPaused,
      "180-minute work interval formats cleanly in menu bar title")
statusTimer.cancel()

let headlessStatusItem = TBStatusItem()
headlessStatusItem.setStatus(icon: .asset(.idle), title: nil, paused: false, phaseLabel: "准备开始")
headlessStatusItem.setStatus(icon: .emoji("🚬"), title: "05:00", paused: true, phaseLabel: "休息已暂停")
headlessStatusItem.setStatus(icon: .emoji("🚬"), title: "05:00", paused: true, phaseLabel: "休息已暂停")
headlessStatusItem.showPopover(nil)
headlessStatusItem.closePopover(nil)
check(TBStatusItem.StatusIcon.asset(.work) != TBStatusItem.StatusIcon.emoji("🚬"),
      "TBStatusItem.StatusIcon distinguishes asset and emoji representations")
let headlessButton = NSStatusBarButton()
check(TBStatusItem.trailingAnchorScreenRect(for: headlessButton) == nil,
      "trailingAnchorScreenRect returns nil before the status button has a window")

// B2-3: Long rest status bar icon & FocusRestKind bridge checks
do {
    let savedShort = UserDefaults.standard.object(forKey: "shortRestIntervalLength")
    let savedLong = UserDefaults.standard.object(forKey: "longRestIntervalLength")
    let savedGroup = UserDefaults.standard.object(forKey: "workIntervalsInSet")
    let savedSmoke = UserDefaults.standard.object(forKey: "smokeBreakEasterEgg")
    defer {
        if let v = savedShort { UserDefaults.standard.set(v, forKey: "shortRestIntervalLength") }
        else { UserDefaults.standard.removeObject(forKey: "shortRestIntervalLength") }
        if let v = savedLong { UserDefaults.standard.set(v, forKey: "longRestIntervalLength") }
        else { UserDefaults.standard.removeObject(forKey: "longRestIntervalLength") }
        if let v = savedGroup { UserDefaults.standard.set(v, forKey: "workIntervalsInSet") }
        else { UserDefaults.standard.removeObject(forKey: "workIntervalsInSet") }
        if let v = savedSmoke { UserDefaults.standard.set(v, forKey: "smokeBreakEasterEgg") }
        else { UserDefaults.standard.removeObject(forKey: "smokeBreakEasterEgg") }
    }
    UserDefaults.standard.set(false, forKey: "smokeBreakEasterEgg")

    let restIconDir = scratch.appendingPathComponent("long-rest-icon")
    let restIconStore = FocusStore(url: restIconDir.appendingPathComponent("sessions.json"))

    // 1) Round 4 of 4 with equal short & long durations still selects .longRest
    var longSeed = FocusState()
    longSeed.phase = .workFinished
    longSeed.rounds = 4
    try restIconStore.save(longSeed)
    let restTimer = TBTimer(store: restIconStore)
    restTimer.workIntervalsInSet = 4
    restTimer.shortRestIntervalLength = 10
    restTimer.longRestIntervalLength = 10
    check(restTimer.isLongRestNext, "rounds % groupSize == 0 signals long rest next")
    restTimer.startRest()
    check(restTimer.state.phase == .rest && restTimer.state.restKind == .long &&
          restTimer.statusIcon == .asset(.longRest),
          "long rest sets restKind == .long and statusIcon == .asset(.longRest) even when short==long")

    // Changing groupSize mid-rest must NOT flip active status icon
    restTimer.workIntervalsInSet = 3
    check(!restTimer.isLongRestNext && restTimer.statusIcon == .asset(.longRest),
          "changing groupSize mid-rest does not flip active longRest status icon")

    // Smoke break easter egg still overrides rest icon, then restores .longRest
    check(restTimer.toggleSmokeBreakEasterEgg() && restTimer.statusIcon == .emoji("🚬"),
          "smokeBreakEasterEgg overrides longRest icon during rest")
    check(!restTimer.toggleSmokeBreakEasterEgg() && restTimer.statusIcon == .asset(.longRest),
          "toggling smokeBreakEasterEgg off restores longRest icon")

    restTimer.skipRest()
    check(restTimer.state.phase == .restFinished && restTimer.state.restKind == nil &&
          restTimer.statusIcon == .asset(.idle),
          "skipRest clears restKind and returns statusIcon to .idle")

    // 2) Round 1 of 4 selects .shortRest
    var shortSeed = FocusState()
    shortSeed.phase = .workFinished
    shortSeed.rounds = 1
    let shortRestStore = FocusStore(url: scratch.appendingPathComponent("short-rest-icon/sessions.json"))
    try shortRestStore.save(shortSeed)
    let shortTimer = TBTimer(store: shortRestStore)
    shortTimer.workIntervalsInSet = 4
    check(!shortTimer.isLongRestNext, "rounds % groupSize != 0 signals short rest next")
    shortTimer.startRest()
    check(shortTimer.state.phase == .rest && shortTimer.state.restKind == .short &&
          shortTimer.statusIcon == .asset(.shortRest),
          "short rest sets restKind == .short and statusIcon == .asset(.shortRest)")

    // 3) Legacy .rest save with restKind == nil falls back to .shortRest
    var legacyRestSeed = FocusState()
    legacyRestSeed.phase = .rest
    legacyRestSeed.restKind = nil
    let legacyRestStore = FocusStore(url: scratch.appendingPathComponent("legacy-rest-icon/sessions.json"))
    try legacyRestStore.save(legacyRestSeed)
    let legacyRestTimer = TBTimer(store: legacyRestStore)
    check(legacyRestTimer.statusIcon == .asset(.shortRest),
          "legacy .rest state with nil restKind falls back to .shortRest icon")
}

// Tomy Desktop Pet native Retina atlas, O(1) hit-mask orientation, drawing & cancel-hook bridge checks
do {
    let atlas = TomySpriteAtlas.shared
    check(atlas.isLoaded && atlas.cellPixelWidth == 192 && atlas.cellPixelHeight == 208,
          "TomySpriteAtlas loads native @2x 192x208 Retina cells")
    for row in TomyAtlasRow.allCases {
        for col in 0..<row.frameCount {
            check(atlas.cellImage(row: row, col: col) != nil,
                  "TomySpriteAtlas crops non-nil CGImage for \(row) frame \(col)")
        }
    }

    let box = CGSize(width: 80, height: 87)
    let idlePose = TomyPose(row: .idle, col: 0)
    check(atlas.contains(point: CGPoint(x: 40, y: 50), in: box, pose: idlePose),
          "opaque torso center hits Tomy hit-mask")
    check(!atlas.contains(point: CGPoint(x: 3, y: 3), in: box, pose: idlePose) &&
          !atlas.contains(point: CGPoint(x: 77, y: 3), in: box, pose: idlePose) &&
          !atlas.contains(point: CGPoint(x: 3, y: 84), in: box, pose: idlePose),
          "transparent corners inside 80x87 panel pass mouse events through")
    // Orientation proof: grounded idle hits near feet (y=74), whereas apex celebrate col=4 clears y=74!
    let jumpPose = TomyPose(row: .celebrate, col: 4)
    check(atlas.contains(point: CGPoint(x: 34, y: 74), in: box, pose: idlePose) &&
          !atlas.contains(point: CGPoint(x: 40, y: 74), in: box, pose: jumpPose),
          "hit-mask Y axis is upright: grounded feet hit at y=74 while airborne jump apex clears y=74")

    // Verify actual CoreGraphics drawing via TomyCanvasView hosted in TomyPetPanel across all 9 rows
    _ = NSApplication.shared
    let testPanel = TomyPetPanel(contentRect: NSRect(x: 100, y: 100, width: 96, height: 104))
    let canvas = TomyCanvasView(frame: NSRect(x: 0, y: 0, width: 96, height: 104))
    testPanel.contentView = canvas
    for row in TomyAtlasRow.allCases {
        canvas.pose = TomyPose(row: row, col: row.staticFrame)
        guard let rep = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds) else {
            check(false, "allocates bitmap rep for TomyCanvasView \(row)")
            continue
        }
        canvas.cacheDisplay(in: canvas.bounds, to: rep)
        let cx = rep.pixelsWide / 2
        let cy = (rep.pixelsHigh * 56) / 104
        let centerAlpha = rep.colorAt(x: cx, y: cy)?.alphaComponent ?? 0
        let cornerAlpha = rep.colorAt(x: 1, y: 1)?.alphaComponent ?? 1
        check(centerAlpha > 0.9 && cornerAlpha == 0,
              "TomyCanvasView renders opaque sprite center and transparent background for \(row)")
    }

    // Verify stem-pivot drag tilt agrees between rendered bitmap and hit-mask inverse transform
    let tiltedPose = TomyPose(row: .drag, col: 0, tiltDegrees: 10.0)
    canvas.pose = tiltedPose
    if let tiltedRep = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds) {
        canvas.cacheDisplay(in: canvas.bounds, to: tiltedRep)
        let probePt = CGPoint(x: 38, y: 73)
        let px = (tiltedRep.pixelsWide * Int(probePt.x)) / 96
        let py = (tiltedRep.pixelsHigh * Int(probePt.y)) / 104
        let probeAlpha = tiltedRep.colorAt(x: px, y: py)?.alphaComponent ?? 0
        let cornerAlpha = tiltedRep.colorAt(x: 1, y: 1)?.alphaComponent ?? 1
        check(probeAlpha > 0.85 && cornerAlpha == 0 &&
              atlas.contains(point: probePt, in: CGSize(width: 96, height: 104), pose: tiltedPose),
              "tilted pendulum draw (+10 deg swings body left) matches hit-mask inverse rotation without edge clipping")
    } else {
        check(false, "allocates bitmap rep for tilted TomyCanvasView")
    }
    testPanel.contentView = nil

    // Verify TBTimer.onWorkCancelled fires strictly on active work cancellation
    var cancelFiredCount = 0
    statusTimer.onWorkCancelled = { cancelFiredCount += 1 }
    statusTimer.cancel()
    check(cancelFiredCount == 0, "cancelling while idle does not fire onWorkCancelled")
    statusTimer.startWork()
    _ = statusTimer.freezeForCancel()
    statusTimer.cancel()
    check(cancelFiredCount == 1 && statusTimer.state.phase == .idle,
          "cancelling frozen work fires onWorkCancelled exactly once")
    statusTimer.onWorkCancelled = nil

    // Verify TomyPetController.applyCancelWorkDecision preserves pre-modal running/paused state
    let petCancelController = TomyPetController(timer: statusTimer)
    statusTimer.startWork()
    let wasPausedRunning = statusTimer.state.paused
    check(!wasPausedRunning && statusTimer.freezeForCancel() && statusTimer.state.paused,
          "freezeForCancel pauses active work before cancel alert opens")
    petCancelController.applyCancelWorkDecision(confirmedCancel: false, wasPaused: wasPausedRunning)
    check(statusTimer.state.phase == .work && !statusTimer.state.paused,
          "choosing continue on cancel prompt resumes work when timer was previously running")

    statusTimer.pause()
    let wasPausedBeforeModal = statusTimer.state.paused
    check(wasPausedBeforeModal && statusTimer.freezeForCancel() && statusTimer.state.paused,
          "freezeForCancel preserves paused state when work was already paused")
    petCancelController.applyCancelWorkDecision(confirmedCancel: false, wasPaused: wasPausedBeforeModal)
    check(statusTimer.state.phase == .work && statusTimer.state.paused,
          "choosing continue on cancel prompt keeps work paused if it was already paused")

    var menuCancelFired = 0
    statusTimer.onWorkCancelled = { menuCancelFired += 1 }
    petCancelController.applyCancelWorkDecision(confirmedCancel: true, wasPaused: wasPausedBeforeModal)
    check(menuCancelFired == 1 && statusTimer.state.phase == .idle,
          "confirming cancel via applyCancelWorkDecision discards work and fires onWorkCancelled")
    statusTimer.onWorkCancelled = nil
    petCancelController.shutdown()

    // Verify TBReminder auto-dismisses when needsAttention is confirmed externally via Tomy
    let reminderStore = FocusStore(url: scratch.appendingPathComponent("tomy-reminder/sessions.json"))
    var reminderSeed = FocusState()
    reminderSeed.phase = .workFinished
    try reminderStore.save(reminderSeed)
    let reminderTimer = TBTimer(store: reminderStore)
    let reminderController = TomyPetController(timer: reminderTimer)
    let reminder = TBReminder()
    reminder.show(timer: reminderTimer)
    check(reminder.isVisible && reminderTimer.state.needsAttention,
          "TBReminder opens visibly when focus completion awaits attention")
    reminderController.confirmAttentionFromClick()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    check(!reminder.isVisible && reminderTimer.state.phase == .rest && !reminderTimer.state.needsAttention,
          "confirming attention from Tomy automatically dismisses TBReminder and starts rest")
    reminder.dismiss()
    reminderController.shutdown()

    // B1-5: TBReminder dynamically resizes when storageError appears and dismisses/shrinks when cleared
    let resizeDir = scratch.appendingPathComponent("reminder-resize")
    let resizeStore = FocusStore(url: resizeDir.appendingPathComponent("sessions.json"))
    var resizeSeed = FocusState()
    resizeSeed.phase = .workFinished
    resizeSeed.name = "提醒测试"
    try resizeStore.save(resizeSeed)
    let resizeTimer = TBTimer(store: resizeStore)
    let resizeReminder = TBReminder()
    resizeReminder.show(timer: resizeTimer)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    let reminderPanel = NSApp.windows.last(where: { $0.title == "番茄钟 · 时间到了" && $0.isVisible })
    let baseHeight = reminderPanel?.contentView?.frame.height ?? 0
    check(resizeReminder.isVisible && baseHeight > 0, "TBReminder shows visible panel with initial height")

    // Trigger write failure on stop(): panel must remain visible and grow to fit the error banner
    try blockSyntheticStore(resizeDir, message: "blocker")
    resizeTimer.stop()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    let errorHeight = reminderPanel?.contentView?.frame.height ?? 0
    check(resizeReminder.isVisible && resizeTimer.storageError != nil && errorHeight > baseHeight + 10,
          "TBReminder stays open and grows vertically when storageError banner appears")

    // Recover disk and retry: panel automatically dismisses because phase is now .idle
    try restoreSyntheticStore(resizeDir)
    resizeTimer.retryStorage()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    check(!resizeReminder.isVisible && resizeTimer.storageError == nil,
          "TBReminder dismisses once retryStorage clears storageError in non-attention phase")

    // Also verify shrinking when storageError clears while still in .workFinished
    let shrinkDir = scratch.appendingPathComponent("reminder-shrink")
    let shrinkStore = FocusStore(url: shrinkDir.appendingPathComponent("sessions.json"))
    var shrinkSeed = FocusState()
    shrinkSeed.phase = .workFinished
    shrinkSeed.name = "收缩测试"
    try shrinkStore.save(shrinkSeed)
    let shrinkTimer = TBTimer(store: shrinkStore)
    try blockSyntheticStore(shrinkDir, message: "blocker")
    shrinkTimer.pause() // Triggers persist() failure while keeping .workFinished
    resizeReminder.show(timer: shrinkTimer)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    let shrinkErrorHeight = reminderPanel?.contentView?.frame.height ?? 0
    try restoreSyntheticStore(shrinkDir)
    shrinkTimer.retryStorage()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    let shrinkCleanHeight = reminderPanel?.contentView?.frame.height ?? 0
    check(resizeReminder.isVisible && shrinkTimer.storageError == nil && shrinkCleanHeight < shrinkErrorHeight - 10,
          "TBReminder remains open in .workFinished and shrinks back after storageError clears")
    resizeReminder.dismiss()
}

do {
    let uxStore = FocusStore(url: scratch.appendingPathComponent("ux-bridge/sessions.json"))
    try uxStore.save(FocusState())
    let uxTimer = TBTimer(store: uxStore)

    // 1. Free focus #tag parsing + draftTags merge/dedupe
    uxTimer.setEventName("复习高数 #数学 #期中")
    uxTimer.setDraftTags(["考研", "数学"])
    uxTimer.startWork()
    check(uxTimer.state.name == "复习高数" &&
          uxTimer.state.activeTags == ["考研", "数学", "期中"] &&
          uxTimer.state.activeTodoID == nil,
          "free focus startWork parses inline #tags and merges with draftTags")
    uxTimer.stop()
    check(uxTimer.state.records.first?.name == "复习高数" &&
          uxTimer.state.records.first?.tags == ["考研", "数学", "期中"],
          "recorded free focus session retains parsed title and merged tags")

    uxTimer.setDraftTags([])
    uxTimer.setEventName("背单词 #英语 #高频")
    uxTimer.startWork()
    uxTimer.stop()
    check(uxTimer.state.records.first?.name == "背单词" &&
          uxTimer.state.records.first?.tags == ["英语", "高频"] &&
          uxTimer.state.records.first?.category == "英语",
          "free focus without draftTags uses first inline #tag as primary category")

    // 2. Clearing auto-filled eventName when deselecting, completing, deleting, or completing project
    uxTimer.addProject(name: "课程", tags: ["学习"])
    let proj1 = uxTimer.state.projects.first!.id
    uxTimer.addProject(name: "新课程", tags: ["编程"])
    let proj2 = uxTimer.state.projects.last!.id
    uxTimer.addTodo("第一章", projectID: proj1)
    let t1 = uxTimer.state.todos[0].id
    uxTimer.addTodo("第二章", projectID: proj1)
    let t2 = uxTimer.state.todos[1].id
    uxTimer.addTodo("第三章", projectID: proj1)
    let t3 = uxTimer.state.todos[2].id

    uxTimer.selectCurrentTodo(t1)
    check(uxTimer.eventName == "[课程] · 第一章", "selecting project subtask fills prefixed title")
    uxTimer.selectCurrentTodo(nil)
    check(uxTimer.eventName == "", "returning to free focus clears stale auto-filled eventName")

    uxTimer.selectCurrentTodo(t1)
    uxTimer.toggleTodo(id: t1)
    check(uxTimer.state.currentTodoID == nil && uxTimer.eventName == "",
          "completing the current todo clears its auto-filled eventName")

    uxTimer.selectCurrentTodo(t2)
    uxTimer.deleteTodo(id: t2)
    check(uxTimer.state.currentTodoID == nil && uxTimer.eventName == "",
          "deleting the current todo clears its auto-filled eventName")

    uxTimer.selectCurrentTodo(t3)
    uxTimer.toggleProjectCompleted(id: proj1)
    check(uxTimer.state.currentTodoID == nil && uxTimer.eventName == "" && uxTimer.state.pendingTodos.isEmpty,
          "completing parent project clears selection, hides subtasks, and clears auto-filled eventName")

    uxTimer.toggleProjectCompleted(id: proj1)
    check(uxTimer.state.pendingTodos.map(\.id) == [t3],
          "reopening project via bridge restores unfinished subtask visibility")

    uxTimer.selectCurrentTodo(t3)
    uxTimer.setEventName("手动自定义")
    check(uxTimer.state.currentTodoID == nil && uxTimer.eventName == "手动自定义",
          "manual typing preserves user eventName while dropping task link")

    uxTimer.selectCurrentTodo(t3)
    uxTimer.relocateTodo(id: t3, toProject: proj2)
    check(uxTimer.eventName == "[新课程] · 第三章" && uxTimer.state.todos.first { $0.id == t3 }?.projectID == proj2,
          "relocating current task updates project ownership and refreshes eventName prefix")

    // 3. B1-1 bridge regression: switching A -> B during .work then completing/deleting B
    // clears seriesTodoID + eventName so the next round never ghost-attributes to A.
    uxTimer.stop()
    uxTimer.addTodo("任务A")
    let todoA = uxTimer.state.todos.last!.id
    uxTimer.addTodo("任务B", projectID: proj2)
    let todoB = uxTimer.state.todos.last!.id
    uxTimer.addTodo("任务C")
    let todoC = uxTimer.state.todos.last!.id

    uxTimer.selectCurrentTodo(todoA)
    uxTimer.startWork()
    uxTimer.selectCurrentTodo(todoB)
    uxTimer.toggleTodo(id: todoB)
    check(uxTimer.state.activeTodoID == todoA && uxTimer.state.currentTodoID == nil &&
          uxTimer.state.seriesTodoID == nil && uxTimer.eventName == "",
          "bridge completing switched task B during work A clears seriesTodoID and eventName")
    uxTimer.stop()
    check(uxTimer.state.records.first?.todoID == todoA, "stopped work A still attributes to A")

    uxTimer.selectCurrentTodo(todoA)
    uxTimer.startWork()
    uxTimer.selectCurrentTodo(todoC)
    uxTimer.deleteTodo(id: todoC)
    check(uxTimer.state.activeTodoID == todoA && uxTimer.state.currentTodoID == nil &&
          uxTimer.state.seriesTodoID == nil && uxTimer.eventName == "",
          "bridge deleting switched task C during work A clears seriesTodoID and eventName")
    uxTimer.cancel()

    // Completing switched task's project during work A
    uxTimer.toggleTodo(id: todoB) // uncomplete B
    uxTimer.selectCurrentTodo(todoA)
    uxTimer.startWork()
    uxTimer.selectCurrentTodo(todoB)
    uxTimer.toggleProjectCompleted(id: proj2)
    check(uxTimer.state.activeTodoID == todoA && uxTimer.state.currentTodoID == nil &&
          uxTimer.state.seriesTodoID == nil && uxTimer.eventName == "",
          "bridge completing switched project during work A clears seriesTodoID and eventName")
    uxTimer.cancel()

    // Stale seriesTodoID in .restFinished is ignored, and empty eventName stays free focus
    let ghostStore = FocusStore(url: scratch.appendingPathComponent("b1-1-ghost/sessions.json"))
    var ghostSeed = FocusState()
    let validTodo = ghostSeed.addTodo(title: "有效任务", tags: ["学习"], at: now)!
    let doneTodo = ghostSeed.addTodo(title: "已完成任务", at: now)!
    ghostSeed.toggleTodo(id: doneTodo, at: now)
    ghostSeed.phase = .restFinished
    ghostSeed.rounds = 1
    ghostSeed.seriesTodoID = doneTodo
    try ghostStore.save(ghostSeed)
    let ghostTimer = TBTimer(store: ghostStore)
    ghostTimer.setEventName("已完成任务")
    ghostTimer.startWork()
    check(ghostTimer.state.activeTodoID == nil && ghostTimer.state.seriesTodoID == nil,
          "bridge ignores completed seriesTodoID on restFinished startWork")
    ghostTimer.cancel()

    ghostSeed.phase = .restFinished
    ghostSeed.seriesTodoID = validTodo
    let emptyNameStore = FocusStore(url: scratch.appendingPathComponent("b1-1-ghost-empty/sessions.json"))
    try emptyNameStore.save(ghostSeed)
    let emptyNameTimer = TBTimer(store: emptyNameStore)
    emptyNameTimer.setEventName("")
    emptyNameTimer.startWork()
    check(emptyNameTimer.state.name == "未命名专注" &&
          emptyNameTimer.state.activeTodoID == nil &&
          emptyNameTimer.state.seriesTodoID == nil,
          "bridge empty eventName never inherits a ghost todo")
    emptyNameTimer.cancel()

    let continueStore = FocusStore(url: scratch.appendingPathComponent("b1-1-ghost-continue/sessions.json"))
    try continueStore.save(ghostSeed)
    let continueTimer = TBTimer(store: continueStore)
    continueTimer.setEventName("有效任务")
    continueTimer.startWork()
    check(continueTimer.state.activeTodoID == validTodo &&
          continueTimer.state.seriesTodoID == validTodo &&
          continueTimer.state.activeTags == ["学习"],
          "bridge continues valid seriesTodoID with task tags when eventName matches")
    continueTimer.cancel()
}

// MARK: - Phase 0.5B UI Regression Tests

do {
    // B1-3: ProjectFormSheet multi-tag parsing, merging, and preservation across name-only edits
    check(ProjectFormSheet.parseTagTokens("#数学 #考研, 重点，数学 #") == ["数学", "考研", "重点"],
          "ProjectFormSheet parses space, comma, Chinese comma, and # tokens while deduping")
    check(ProjectFormSheet.mergedTags(["数学", "考研"], pendingInput: "") == ["数学", "考研"],
          "mergedTags preserves all existing project tags when pending input is empty")
    check(ProjectFormSheet.mergedTags(["数学", "考研"], pendingInput: "#冲刺, 数学") == ["数学", "考研", "冲刺"],
          "mergedTags appends parsed tokens without dropping existing 2nd+ tags")

    let projStore = FocusStore(url: scratch.appendingPathComponent("b1-3-project-tags/sessions.json"))
    try projStore.save(FocusState())
    let projTimer = TBTimer(store: projStore)
    projTimer.addProject(name: "旧名称", tags: ["数学", "考研", "冲刺"])
    let proj = projTimer.state.projects[0]
    let savedTags = ProjectFormSheet.mergedTags(proj.tags, pendingInput: "")
    projTimer.updateProject(id: proj.id, name: "新名称", tags: savedTags)
    check(projTimer.state.projects[0].name == "新名称" &&
          projTimer.state.projects[0].tags == ["数学", "考研", "冲刺"],
          "editing project name preserves 2nd and 3rd tags via ProjectFormSheet")

    // B1-4: Tiered delete confirmation predicates and messages
    var deleteState = FocusState()
    let zeroTodoID = deleteState.addTodo(title: "零秒待办", at: now)!
    let timedTodoID = deleteState.addTodo(title: "已累计待办", at: now)!
    let zeroTodo = deleteState.todos.first { $0.id == zeroTodoID }!
    let timedTodo = deleteState.todos.first { $0.id == timedTodoID }!
    deleteState.records = [
        FocusRecord(id: UUID(), name: "已累计待办", startedAt: now, endedAt: now.addingTimeInterval(600),
                    plannedSeconds: 600, completed: true,
                    segments: [FocusSegment(start: now, end: now.addingTimeInterval(600))],
                    tags: [], todoID: timedTodoID, projectID: nil)
    ]
    check(!DeleteConfirmation.needsTodoConfirmation(zeroTodo, in: deleteState),
          "0-second inactive todo deletes directly without confirmation modal")
    check(DeleteConfirmation.needsTodoConfirmation(timedTodo, in: deleteState),
          "todo with accumulated focus time requires delete confirmation")
    check(DeleteConfirmation.todoMessage(timedTodo, in: deleteState).contains("保留"),
          "timed todo delete message states focus history preservation")

    deleteState.startWork(name: "零秒待办", seconds: 1500, todoID: zeroTodoID, at: now)
    check(DeleteConfirmation.needsTodoConfirmation(zeroTodo, in: deleteState),
          "active timing todo requires delete confirmation even with 0s historical records")
    check(DeleteConfirmation.todoMessage(zeroTodo, in: deleteState).contains("正在进行专注"),
          "active todo delete message states active session")

    let projWithSubs = FocusProject(name: "毕业设计", createdAt: now)
    check(DeleteConfirmation.projectMessage(projWithSubs, subtaskCount: 3).contains("转为独立待办") &&
          DeleteConfirmation.projectMessage(projWithSubs, subtaskCount: 3).contains("保留"),
          "project delete message states subtask detachment and history preservation")
    check(DeleteConfirmation.projectMessage(projWithSubs, subtaskCount: 0).contains("保留"),
          "empty project delete message states history preservation")
    check(DeleteConfirmation.clearCompletedLooseMessage(count: 4).contains("4") &&
          DeleteConfirmation.clearCompletedLooseMessage(count: 4).contains("保留"),
          "batch clear message shows count and history preservation")

    // B1-5: TimerCard / ExpandedTimer / ReminderView disabled consistency under storageError
    check(TimerCard.isPrimaryActionDisabled(phase: .idle, storageError: "磁盘已满"),
          "primary action is disabled on idle when storageError is present")
    check(!TimerCard.isPrimaryActionDisabled(phase: .restFinished, storageError: "磁盘已满"),
          "open-reminder action remains enabled on restFinished even when storageError is present")
    check(!TimerCard.isPrimaryActionDisabled(phase: .work, storageError: "磁盘已满"),
          "pause/resume remains enabled during active work even when storageError is present")
    check(!TimerCard.isPrimaryActionDisabled(phase: .rest, storageError: "磁盘已满"),
          "pause/resume remains enabled during active rest even when storageError is present")
    check(!TimerCard.isPrimaryActionDisabled(phase: .workFinished, storageError: "磁盘已满"),
          "open-reminder action remains enabled on workFinished even when storageError is present")
    check(!TimerCard.isPrimaryActionDisabled(phase: .idle, storageError: nil),
          "primary action is enabled on idle when storageError is nil")
    check(TBReminder.isSkipRestDisabled(storageError: "磁盘已满") &&
          TBReminder.isContinueActionDisabled(storageError: "磁盘已满"),
          "ReminderView skip-rest and continue buttons are disabled under storageError")
    check(!TBReminder.isSkipRestDisabled(storageError: nil) &&
          !TBReminder.isContinueActionDisabled(storageError: nil),
          "ReminderView skip-rest and continue buttons are enabled when storageError is nil")

    // B2-1: Popover size clamping and non-inflated fitting height
    check(TBStatusItem.clampedPopoverSize(NSSize(width: 340, height: 480), visibleHeight: 900) == NSSize(width: 340, height: 480),
          "popover keeps natural fitting height on normal screens")
    check(TBStatusItem.clampedPopoverSize(NSSize(width: 340, height: 480), visibleHeight: 360) == NSSize(width: 340, height: 336),
          "popover clamps fitting height to visible screen height minus margin on short screens")
    check(TBStatusItem.clampedPopoverSize(NSSize(width: 340, height: 480), visibleHeight: 200) == NSSize(width: 340, height: 240),
          "popover enforces safe 240pt minimum height floor on extreme screen sizes")

    let sizingContext = PopoverSizingContext(maxPopoverHeight: 800)
    let popoverHost = NSHostingController(rootView: TBPopoverView(timer: projTimer, sizingContext: sizingContext))
    popoverHost.view.layoutSubtreeIfNeeded()
    let normalFitting = popoverHost.view.fittingSize
    check(abs(normalFitting.width - 340) < 1 && normalFitting.height > 180 && normalFitting.height < 600,
          "TBPopoverView focus route measures natural non-inflated fitting size")

    // B2-6: WorkDurationMenuButton non-preset selection item & menu rebuild caching
    let presets = WorkDurationMenuButton.defaultPresets
    let presetMenu = WorkDurationMenuButton.buildMenu(selection: 25, presets: presets)
    check(presetMenu.items.first(where: { $0.tag == 25 })?.state == .on &&
          !presetMenu.items.contains(where: { $0.title.hasPrefix("当前：") }),
          "preset duration marks matching preset item without extra current item")

    let customMenu = WorkDurationMenuButton.buildMenu(selection: 30, presets: presets)
    check(customMenu.items.contains(where: { $0.title == "当前：30 分钟" && $0.state == .on && $0.tag == 30 }),
          "non-preset duration shows explicit checked current item in menu")
    check(customMenu.items.filter { $0.tag > 0 && $0.state == .on }.count == 1,
          "non-preset menu has exactly one checked duration item")

    let durationBtn = NSPopUpButton(frame: .zero, pullsDown: true)
    let durationCoord = WorkDurationMenuButton.Coordinator(onSelectPreset: { _ in }, onCustom: {})
    durationCoord.applyMenuIfNeeded(to: durationBtn, selection: 25, presets: presets)
    durationCoord.applyMenuIfNeeded(to: durationBtn, selection: 25, presets: presets)
    durationCoord.applyMenuIfNeeded(to: durationBtn, selection: 25, presets: presets)
    check(durationCoord.menuBuildCount == 1,
          "WorkDurationMenuButton Coordinator caches menu across unchanged updates")
    durationCoord.applyMenuIfNeeded(to: durationBtn, selection: 30, presets: presets)
    check(durationCoord.menuBuildCount == 2,
          "WorkDurationMenuButton Coordinator rebuilds menu when selection changes")

    // B2-8: WCAG contrast foreground selection across every Garden palette swatch & uncategorized
    for entry in Garden.colorPalette + [Garden.mutedPalette] {
        let bg = Garden.blended(entry.rgb, alpha: 0.85, over: Garden.paperRGB)
        let darkSelected = Garden.prefersDarkForeground(for: entry.rgb, opacity: 0.85)
        let chosenRGB = darkSelected ? Garden.inkRGB : Garden.paperRGB
        let otherRGB = darkSelected ? Garden.paperRGB : Garden.inkRGB
        let chosenCR = Garden.contrastRatio(bg, chosenRGB)
        let otherCR = Garden.contrastRatio(bg, otherRGB)
        check(chosenCR >= otherCR && chosenCR >= 3.5,
              "swatch \(entry.name) picks higher-contrast foreground (\(chosenCR) vs \(otherCR)) >= 3.5")
    }
    check(!Garden.prefersDarkForeground(for: Garden.colorPalette[0].rgb, opacity: 0.85),
          "dark tomato-red swatch continues to use Garden.paper")
    check(Garden.prefersDarkForeground(for: Garden.colorPalette[2].rgb, opacity: 0.85),
          "light warm-yellow swatch switches to Garden.ink for readable contrast")
    check(Garden.prefersDarkForeground(for: Garden.mutedPalette.rgb, opacity: 0.85),
          "uncategorized muted swatch uses Garden.ink for higher contrast")

    // B3: TBTimer 1Hz ticker runs only during active unpaused timing and stops when idle/paused/finished
    let tickerDir = scratch.appendingPathComponent("b3-ticker")
    let tickerStore = FocusStore(url: tickerDir.appendingPathComponent("sessions.json"))
    try tickerStore.save(FocusState())
    let tickerTimer = TBTimer(store: tickerStore)
    check(!tickerTimer.isTickerRunning, "idle timer does not schedule 1Hz wakeup timer")
    tickerTimer.startWork()
    check(tickerTimer.isTickerRunning, "active work schedules 1Hz wakeup timer")
    tickerTimer.pause()
    check(!tickerTimer.isTickerRunning, "pausing work invalidates 1Hz wakeup timer")
    tickerTimer.togglePause()
    check(tickerTimer.isTickerRunning, "resuming work restarts 1Hz wakeup timer")
    tickerTimer.stop()
    check(!tickerTimer.isTickerRunning, "stopping work invalidates 1Hz wakeup timer")

    var finishedSeed = FocusState()
    finishedSeed.phase = .workFinished
    let finishedStore = FocusStore(url: scratch.appendingPathComponent("b3-ticker-finished/sessions.json"))
    try finishedStore.save(finishedSeed)
    let finishedTimer = TBTimer(store: finishedStore)
    check(!finishedTimer.isTickerRunning, "attention phase keeps 1Hz wakeup timer stopped")
    finishedTimer.startRest()
    check(finishedTimer.isTickerRunning, "active rest schedules 1Hz wakeup timer")
    finishedTimer.skipRest()
    check(!finishedTimer.isTickerRunning, "skipRest invalidates 1Hz wakeup timer")
    NotificationCenter.default.post(name: .NSCalendarDayChanged, object: nil)
    NotificationCenter.default.post(name: .NSSystemTimeZoneDidChange, object: nil)
    let nextDayDate = Date().addingTimeInterval(86_400)
    finishedTimer.refreshCalendarIfNeeded(at: nextDayDate)
    check(Calendar.current.isDate(finishedTimer.now, inSameDayAs: nextDayDate),
          "refreshCalendarIfNeeded advances idle timer now across day rollover")

    // B3: FocusHistory caches todaySeconds/todayCount and invalidates only on records or day change
    let todayDir = scratch.appendingPathComponent("b3-today-cache")
    let todayStore = FocusStore(url: todayDir.appendingPathComponent("sessions.json"))
    var todaySeed = FocusState()
    let todayBase = Calendar.current.startOfDay(for: Date()).addingTimeInterval(60)
    let todayRec = FocusRecord(id: UUID(), name: "今日缓存", startedAt: todayBase,
                               endedAt: todayBase.addingTimeInterval(60), plannedSeconds: 60, completed: true,
                               segments: [FocusSegment(start: todayBase, end: todayBase.addingTimeInterval(60))],
                               tags: ["学习"])
    todaySeed.records = [todayRec]
    try todayStore.save(todaySeed)
    let todayTimer = TBTimer(store: todayStore)
    check(todayTimer.todaySeconds == 60 && todayTimer.todayCount == 1,
          "cached todaySeconds/todayCount match initial today totals")
    let buildsAfterFirstRead = todayTimer.history.todayRecomputeCount
    _ = todayTimer.todaySeconds
    _ = todayTimer.todayCount
    _ = todayTimer.history.todayTotals(at: todayTimer.now)
    check(todayTimer.history.todayRecomputeCount == buildsAfterFirstRead,
          "repeated todaySeconds/todayCount reads hit FocusHistory cache without recomputation")

    // Starting/pausing without changing records preserves the today cache
    todayTimer.startWork()
    todayTimer.pause()
    _ = todayTimer.todaySeconds
    _ = todayTimer.todayCount
    check(todayTimer.history.todayRecomputeCount == buildsAfterFirstRead,
          "timer transitions without record changes preserve today cache")

    // Stopping work writes a new record and invalidates the today cache
    todayTimer.stop()
    check(todayTimer.todayCount == 1 && todayTimer.todaySeconds >= 60,
          "stopped incomplete work updates todaySeconds without inflating completed todayCount")
    check(todayTimer.history.todayRecomputeCount == buildsAfterFirstRead + 1,
          "record list change invalidates and recomputes today cache once")

    // Different day query recomputes cleanly for that day
    let tomorrowTotals = todayTimer.history.todayTotals(at: todayBase.addingTimeInterval(86_400))
    check(tomorrowTotals.seconds == 0 && tomorrowTotals.count == 0,
          "todayTotals recomputes cleanly on calendar day change")

    // B3 + Verifier #18: TBStatusItem lazy mount, modal close guard, and deferred teardown
    let lazyStatusItem = TBStatusItem()
    check(!lazyStatusItem.hasPopoverContentController,
          "TBStatusItem does not eagerly mount TBPopoverView before showPopover")
    lazyStatusItem.mountPopoverForTesting(timer: todayTimer)
    check(lazyStatusItem.hasPopoverContentController,
          "mounting popover creates contentViewController lazily")
    lazyStatusItem.popoverDidClose(Notification(name: NSPopover.didCloseNotification))
    check(!lazyStatusItem.hasPopoverContentController,
          "normal popoverDidClose tears down contentViewController to stop hidden tick recomputation")

    // Active alert blocks accidental transient close and retains content until dismissed
    lazyStatusItem.mountPopoverForTesting(timer: todayTimer)
    lazyStatusItem.popoverModalContext.hasActiveAlert = true
    check(!lazyStatusItem.popoverShouldClose(NSPopover()),
          "popoverShouldClose refuses accidental close while an alert modal is active")
    lazyStatusItem.popoverDidClose(Notification(name: NSPopover.didCloseNotification))
    check(lazyStatusItem.hasPopoverContentController,
          "popoverDidClose retains contentViewController while hasActiveAlert is true")
    lazyStatusItem.popoverModalContext.hasActiveAlert = false
    check(!lazyStatusItem.hasPopoverContentController,
          "clearing hasActiveAlert while closed triggers deferred contentViewController teardown")

    // Active RecordEditor retains content across popoverDidClose until editing finishes
    lazyStatusItem.mountPopoverForTesting(timer: todayTimer)
    lazyStatusItem.popoverModalContext.hasActiveEditor = true
    lazyStatusItem.popoverDidClose(Notification(name: NSPopover.didCloseNotification))
    check(lazyStatusItem.hasPopoverContentController,
          "popoverDidClose retains contentViewController while RecordEditor is active")
    lazyStatusItem.popoverModalContext.hasActiveEditor = false
    check(!lazyStatusItem.hasPopoverContentController,
          "clearing hasActiveEditor while closed tears down retained contentViewController")
}

// B1-6: a pre-v1.1 sessions.json in a read-only folder, end to end through the real TBTimer.
// Reading must succeed, but no write may replace the sole original until its backup exists.
do {
    let legacyDir = scratch.appendingPathComponent("b1-6-legacy-bridge")
    try FileManager.default.createDirectory(at: legacyDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: legacyDir.path) }
    var legacySeed = FocusState()
    legacySeed.records = [record("旧版"), record("旧版二")]
    var legacyObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacySeed)) as! [String: Any]
    var legacyRecordObjects = legacyObject["records"] as! [[String: Any]]
    for index in legacyRecordObjects.indices { legacyRecordObjects[index].removeValue(forKey: "tags") }
    legacyObject["records"] = legacyRecordObjects
    let legacyBytes = try JSONSerialization.data(withJSONObject: legacyObject)
    let legacyURL = legacyDir.appendingPathComponent("sessions.json")
    try legacyBytes.write(to: legacyURL)
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: legacyDir.path)
    let legacyStore = FocusStore(url: legacyURL)
    let legacyTimer = TBTimer(store: legacyStore)
    check(legacyTimer.storageError == nil && legacyTimer.state.records.count == 2 &&
          legacyTimer.state.records.allSatisfy { $0.tags.isEmpty } && legacyStore.pendingLegacyBackup,
          "pre-v1.1 file in a read-only folder loads cleanly with the backup guard armed")
    let legacyFirst = legacyTimer.state.records[0]
    check(legacyTimer.editRecord(id: legacyFirst.id, name: "QA 改名", tags: ["学习"], expected: legacyFirst) != nil &&
          legacyTimer.state.records[0] == legacyFirst,
          "editRecord fails safely while the legacy backup cannot be written")
    let bytesAfterEdit = try Data(contentsOf: legacyURL)
    check(bytesAfterEdit == legacyBytes, "refused edit leaves the original pre-v1.1 bytes untouched")
    legacyTimer.startWork()
    check(legacyTimer.storageError != nil && legacyTimer.hasUnsavedChanges,
          "startWork surfaces the refused save instead of silently overwriting the original")
    let bytesAfterStart = try Data(contentsOf: legacyURL)
    check(bytesAfterStart == legacyBytes && !FileManager.default.fileExists(atPath: legacyStore.legacyBackupURL.path),
          "refused checkpoint keeps the original byte-identical and invents no backup")
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: legacyDir.path)
    legacyTimer.retryStorage()
    check(legacyTimer.storageError == nil && !legacyStore.pendingLegacyBackup,
          "retryStorage succeeds once the folder is writable and disarms the guard")
    let legacyBackupBytes = try Data(contentsOf: legacyStore.legacyBackupURL)
    check(legacyBackupBytes == legacyBytes, "retryStorage writes sessions.pre-v1.1.json with the exact original bytes first")
    let recoveredDisk = try FocusStore(url: legacyURL).load()
    check(recoveredDisk.phase == .work && recoveredDisk.records.count == 2,
          "retried checkpoint persists the running session in the tagged format")
    let legacyCurrent = legacyTimer.state.records[0]
    check(legacyTimer.editRecord(id: legacyCurrent.id, name: "QA 改名", tags: ["学习"], expected: legacyCurrent) == nil &&
          legacyTimer.storageError == nil,
          "editRecord succeeds after recovery")
    let editedDisk = try FocusStore(url: legacyURL).load()
    let backupAfterEdit = try Data(contentsOf: legacyStore.legacyBackupURL)
    check(editedDisk.records[0].name == "QA 改名" && editedDisk.records[0].tags == ["学习"] && backupAfterEdit == legacyBytes,
          "recovered edit persists to sessions.json while the backup keeps the original bytes")
    legacyTimer.cancel()
}

// Idle / paused calendar boundaries. With no 1Hz ticker outside active timing, midnight,
// wake, time-zone and wall-clock changes reach the caches only via these entry points.
do {
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(secondsFromGMT: 0)!
    var tokyo = Calendar(identifier: .gregorian)
    tokyo.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
    let utcDay = utc.startOfDay(for: now)
    let evening = utcDay.addingTimeInterval(20 * 3600)           // 20:00 UTC = 05:00 next day in Tokyo
    let lateStart = utcDay.addingTimeInterval(19 * 3600)         // Tokyo: next day 04:00
    let earlyStart = utcDay.addingTimeInterval(1 * 3600)         // Tokyo: same day 10:00
    func boundaryRecord(_ start: Date, _ seconds: TimeInterval) -> FocusRecord {
        FocusRecord(id: UUID(), name: "QA BOUNDARY", startedAt: start, endedAt: start.addingTimeInterval(seconds),
                    plannedSeconds: seconds, completed: true,
                    segments: [FocusSegment(start: start, end: start.addingTimeInterval(seconds))], tags: ["边界"])
    }
    let lateRecord = boundaryRecord(lateStart, 600)
    let earlyRecord = boundaryRecord(earlyStart, 300)
    let boundaryStore = FocusStore(url: scratch.appendingPathComponent("calendar-boundaries/sessions.json"))
    var boundarySeed = FocusState()
    boundarySeed.records = [lateRecord, earlyRecord]
    try boundaryStore.save(boundarySeed)
    let boundaryTimer = TBTimer(store: boundaryStore)
    let boundaryHistory = boundaryTimer.history
    check(!boundaryTimer.isTickerRunning, "calendar boundary probe starts idle without a ticker")

    boundaryTimer.refreshCalendarIfNeeded(at: evening, calendar: utc)
    check(boundaryTimer.now == evening && boundaryHistory.calendarDay == utcDay &&
          boundaryHistory.calendarTimeZone == utc.timeZone,
          "refresh adopts the UTC calendar context")
    let utcTotals = boundaryHistory.todayTotals(at: boundaryTimer.now, calendar: utc)
    let recomputesAfterUTC = boundaryHistory.todayRecomputeCount
    _ = boundaryHistory.todayTotals(at: boundaryTimer.now, calendar: utc)
    _ = boundaryHistory.summary(period: .day, date: boundaryTimer.now, calendar: utc)
    check(utcTotals.seconds == 900 && utcTotals.count == 2 && boundaryHistory.todayRecomputeCount == recomputesAfterUTC &&
          boundaryHistory.cachedSummaryCount == 1,
          "UTC today totals count both records and are served from cache")

    // 1) Midnight rollover while idle.
    let nextUTCDay = utcDay.addingTimeInterval(86_400 + 60)
    boundaryTimer.refreshCalendarIfNeeded(at: nextUTCDay, calendar: utc)
    let rolledTotals = boundaryHistory.todayTotals(at: boundaryTimer.now, calendar: utc)
    check(!boundaryTimer.isTickerRunning && boundaryTimer.now == nextUTCDay &&
          boundaryHistory.calendarDay == utcDay.addingTimeInterval(86_400) &&
          rolledTotals.seconds == 0 && rolledTotals.count == 0 &&
          boundaryHistory.todayRecomputeCount == recomputesAfterUTC + 1,
          "idle midnight rollover publishes now and recomputes today totals once for the new day")

    // 2) Wall clock set backwards across the day boundary.
    boundaryTimer.systemClockDidChange(at: evening, calendar: utc)
    let backTotals = boundaryHistory.todayTotals(at: boundaryTimer.now, calendar: utc)
    check(boundaryTimer.now == evening && boundaryHistory.calendarDay == utcDay &&
          backTotals.seconds == 900 && backTotals.count == 2 &&
          boundaryHistory.todayRecomputeCount == recomputesAfterUTC + 2,
          "clock set backwards across midnight restores the earlier day and its totals")

    // 3) Time-zone change at the SAME instant: same-day comparison in the new zone would
    // have hidden it, so the calendar change itself must publish now and drop the caches.
    var nowPublishes = 0
    let nowObservation = boundaryTimer.objectWillChange.sink { nowPublishes += 1 }
    _ = boundaryHistory.summary(period: .day, date: evening, calendar: utc)
    boundaryTimer.refreshCalendarIfNeeded(at: evening, calendar: tokyo)
    check(nowPublishes >= 1 && boundaryTimer.now == evening &&
          boundaryHistory.calendarTimeZone == tokyo.timeZone &&
          boundaryHistory.calendarDay == tokyo.startOfDay(for: evening) &&
          boundaryHistory.cachedSummaryCount == 0,
          "same-instant time-zone change publishes now, adopts the new zone and evicts old-zone summaries")
    let tokyoTotals = boundaryHistory.todayTotals(at: boundaryTimer.now, calendar: tokyo)
    check(tokyoTotals.seconds == 600 && tokyoTotals.count == 1 &&
          boundaryHistory.todayRecomputeCount == recomputesAfterUTC + 3,
          "today totals recompute for the Tokyo day and exclude the record that fell on the previous local day")
    let publishesAfterZone = nowPublishes
    boundaryTimer.refreshCalendarIfNeeded(at: evening.addingTimeInterval(5), calendar: tokyo)
    check(nowPublishes == publishesAfterZone, "an unchanged calendar and day stays silent")

    // 4) Wall clock jumps forward across the Tokyo day, then back.
    let tokyoTomorrow = evening.addingTimeInterval(86_400)
    boundaryTimer.systemClockDidChange(at: tokyoTomorrow, calendar: tokyo)
    let forwardTotals = boundaryHistory.todayTotals(at: boundaryTimer.now, calendar: tokyo)
    check(boundaryTimer.now == tokyoTomorrow && boundaryHistory.calendarDay == tokyo.startOfDay(for: tokyoTomorrow) &&
          forwardTotals.seconds == 0 && forwardTotals.count == 0,
          "clock jumping forward across midnight moves the calendar context and empties today")
    boundaryTimer.systemClockDidChange(at: evening, calendar: tokyo)
    check(boundaryHistory.calendarDay == tokyo.startOfDay(for: evening) &&
          boundaryHistory.todayTotals(at: boundaryTimer.now, calendar: tokyo).seconds == 600,
          "clock jumping back restores the earlier Tokyo day totals")
    // Same-day clock nudge while idle still refreshes the displayed clock.
    boundaryTimer.systemClockDidChange(at: evening.addingTimeInterval(120), calendar: tokyo)
    check(boundaryTimer.now == evening.addingTimeInterval(120), "same-day clock change refreshes now while idle")
    // The real notification path reaches the observer and re-syncs to the live clock.
    NotificationCenter.default.post(name: .NSSystemClockDidChange, object: nil)
    check(abs(boundaryTimer.now.timeIntervalSinceNow) < 5 &&
          boundaryHistory.calendarDay == Calendar.current.startOfDay(for: Date()) &&
          boundaryHistory.calendarTimeZone == Calendar.current.timeZone,
          "NSSystemClockDidChange notification re-syncs now and the calendar context to the live clock")

    // 5) Record edit/delete drop the today cache and summaries immediately.
    _ = boundaryHistory.todayTotals(at: evening, calendar: tokyo)
    _ = boundaryHistory.summary(period: .day, date: evening, calendar: tokyo)
    let recomputesBeforeEdit = boundaryHistory.todayRecomputeCount
    check(boundaryTimer.editRecord(id: lateRecord.id, name: "QA 边界改名", tags: ["复盘"], expected: lateRecord) == nil &&
          boundaryHistory.cachedSummaryCount == 0,
          "record edit evicts cached summaries immediately")
    _ = boundaryHistory.todayTotals(at: evening, calendar: tokyo)
    check(boundaryHistory.todayRecomputeCount == recomputesBeforeEdit + 1, "record edit invalidates the today cache")
    _ = boundaryHistory.summary(period: .day, date: evening, calendar: tokyo)
    check(boundaryTimer.deleteRecord(id: lateRecord.id) == nil && boundaryHistory.cachedSummaryCount == 0,
          "record delete evicts cached summaries immediately")
    let afterDelete = boundaryHistory.todayTotals(at: evening, calendar: tokyo)
    check(afterDelete.seconds == 0 && afterDelete.count == 0 &&
          boundaryHistory.todayRecomputeCount == recomputesBeforeEdit + 2,
          "record delete invalidates and recomputes the today cache")
    withExtendedLifetime(nowObservation) {}

    // 6) Sleep/wake while paused, then resume: the ticker stays off across the wake refresh,
    // and neither the pause nor the sleep gap is counted as focus.
    let sleepStore = FocusStore(url: scratch.appendingPathComponent("calendar-sleep/sessions.json"))
    try sleepStore.save(FocusState())
    let sleepTimer = TBTimer(store: sleepStore)
    sleepTimer.startWork()
    sleepTimer.pause()                                   // what TBStatusItem.willSleep does
    let pausedSegments = sleepTimer.state.segments
    let pausedRemaining = sleepTimer.state.remaining
    check(!sleepTimer.isTickerRunning && sleepTimer.state.paused && sleepTimer.state.segmentStart == nil,
          "sleep pause closes the segment and stops the ticker")
    let wakeDate = Date().addingTimeInterval(86_400)
    sleepTimer.refreshCalendarIfNeeded(at: wakeDate) // what TBStatusItem.didWake does
    check(!sleepTimer.isTickerRunning && sleepTimer.state.paused && sleepTimer.now == wakeDate &&
          sleepTimer.history.calendarDay == Calendar.current.startOfDay(for: wakeDate) &&
          sleepTimer.history.todayTotals(at: sleepTimer.now).seconds == 0,
          "wake refresh while paused updates the day and caches without restarting the ticker")
    let resumeFloor = Date()
    drainRunLoop(0.3)
    sleepTimer.togglePause()
    let resumedStart = sleepTimer.state.segmentStart
    check(sleepTimer.isTickerRunning && !sleepTimer.state.paused && sleepTimer.state.phase == .work &&
          sleepTimer.state.segments == pausedSegments && sleepTimer.state.remaining == pausedRemaining &&
          resumedStart != nil && resumedStart! >= resumeFloor.addingTimeInterval(0.3) &&
          sleepTimer.state.deadline == resumedStart!.addingTimeInterval(pausedRemaining),
          "resume restarts the ticker and excludes the paused/sleep gap from focus time")
    check(Calendar.current.isDate(sleepTimer.now, inSameDayAs: Date()) &&
          sleepTimer.history.calendarDay == Calendar.current.startOfDay(for: Date()),
          "resume re-syncs now and the calendar context to the live clock")
    sleepTimer.cancel()
    check(!sleepTimer.isTickerRunning, "cancelling the resumed session stops the ticker")
}

print("PASS: \(checks) actual TBTimer bridge checks; isolated QA13 IO, no UI interaction")
withExtendedLifetime(observation) {}

// MARK: - Phase 0.5B Pet Regression Tests

do {
    let petDir = scratch.appendingPathComponent("tomy-b2-5")
    let petStore = FocusStore(url: petDir.appendingPathComponent("sessions.json"))
    try petStore.save(FocusState())
    let petTimer = TBTimer(store: petStore)

    let suiteName = "com.dilyar.TomatoBarPersonal.BridgeReview.\(UUID().uuidString)"
    let petDefaults = UserDefaults(suiteName: suiteName)!
    defer { petDefaults.removePersistentDomain(forName: suiteName) }

    let builtInScreen = CGRect(x: 0, y: 52, width: 1440, height: 848)
    let externalScreen = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
    var activeScreens: [CGRect] = [builtInScreen, externalScreen]

    let petController = TomyPetController(
        timer: petTimer,
        defaults: petDefaults,
        visibleScreensProvider: { activeScreens },
        primaryScreenProvider: { builtInScreen }
    )
    defer { petController.shutdown() }

    // 1. User drags Tomy onto external monitor -> saved position persists at (2600, 140).
    petDefaults.set(true, forKey: TomyPetController.showKey)
    petController.setup()
    let savedX = 2600.0
    let savedY = 140.0
    petController.beginDrag()
    petController.movePanelDuringDrag(to: NSPoint(x: savedX, y: savedY), panelSize: TomyPetSize.medium.pointSize)
    petController.finishDrag()
    check(petDefaults.bool(forKey: TomyPetController.originSavedKey) &&
          petDefaults.double(forKey: TomyPetController.originXKey) == savedX &&
          petDefaults.double(forKey: TomyPetController.originYKey) == savedY,
          "user drag end persists Tomy coordinates on external monitor")

    // 2. External monitor disconnects -> Tomy clamps transiently to built-in screen WITHOUT overwriting saved coords.
    activeScreens = [builtInScreen]
    petController.screenParametersDidChange()
    if let panel = petController.panel {
        // Also simulate AppKit firing windowDidMove after programmatic or system clamp.
        petController.windowDidMove(Notification(name: NSWindow.didMoveNotification, object: panel))
        check(panel.frame.maxX <= builtInScreen.maxX && panel.frame.minX >= builtInScreen.minX,
              "disconnecting external monitor transiently clamps panel onto remaining built-in screen")
    } else {
        check(false, "pet panel exists during disconnect test")
    }
    check(petDefaults.double(forKey: TomyPetController.originXKey) == savedX &&
          petDefaults.double(forKey: TomyPetController.originYKey) == savedY,
          "external monitor disconnect and windowDidMove do not overwrite saved UserDefaults coordinates")

    // 3. Resizing while transiently off-screen keeps saved external coordinates intact.
    petDefaults.set(TomyPetSize.large.rawValue, forKey: TomyPetController.sizeKey)
    petController.applyConfiguredSize()
    check(petDefaults.double(forKey: TomyPetController.originXKey) == savedX &&
          petDefaults.double(forKey: TomyPetController.originYKey) == savedY,
          "resizing while external monitor is disconnected preserves saved external coordinates")

    // 4. External monitor reconnects -> Tomy restores its saved external monitor position.
    activeScreens = [builtInScreen, externalScreen]
    petController.screenParametersDidChange()
    if let panel = petController.panel {
        let largeSize = TomyPetSize.large.pointSize
        let expectedReconnect = TomyPetPlacement.resolveOrigin(
            savedOrigin: CGPoint(x: savedX, y: savedY),
            size: largeSize,
            visibleScreens: activeScreens,
            primaryVisibleFrame: builtInScreen
        )
        check(panel.frame.origin == expectedReconnect,
              "reconnecting external monitor restores Tomy to saved external monitor coordinates")
    }

    // 5. Explicit resetToDefaultCorner() is a user action and DOES persist the new corner
    // (on the active screen Tomy currently occupies).
    petController.resetToDefaultCorner()
    let expectedDefault = TomyPetPlacement.defaultOrigin(
        size: TomyPetSize.large.pointSize,
        visibleFrame: externalScreen
    )
    check(petController.panel?.frame.origin == expectedDefault &&
          petDefaults.double(forKey: TomyPetController.originXKey) == Double(expectedDefault.x) &&
          petDefaults.double(forKey: TomyPetController.originYKey) == Double(expectedDefault.y),
          "explicit resetToDefaultCorner updates panel and persisted coordinates")
}
print("PASS: \(checks) actual TBTimer bridge checks including Phase 0.5B pet regression tests")

// MARK: - Phase 0.5C Dark Mode, Dynamic Tokens & WCAG AA Regression Tests

do {
    func resolvedRGB(_ color: NSColor, dark: Bool) -> (rgb: Garden.RGB, alpha: Double)? {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        var result: (Garden.RGB, Double)?
        appearance.performAsCurrentDrawingAppearance {
            if let srgb = color.usingColorSpace(.sRGB) {
                result = (
                    Garden.RGB(red: Double(srgb.redComponent), green: Double(srgb.greenComponent), blue: Double(srgb.blueComponent)),
                    Double(srgb.alphaComponent)
                )
            }
        }
        return result
    }

    func approxEqual(_ lhs: Garden.RGB, _ rhs: Garden.RGB, tolerance: Double = 0.004) -> Bool {
        abs(lhs.red - rhs.red) <= tolerance &&
        abs(lhs.green - rhs.green) <= tolerance &&
        abs(lhs.blue - rhs.blue) <= tolerance
    }

    // 1. AppAppearance AppKit mapping, UserDefaults lookup, and nil-safe apply
    check(AppAppearance.system.nsAppearance == nil &&
          AppAppearance.light.nsAppearance?.name == .aqua &&
          AppAppearance.dark.nsAppearance?.name == .darkAqua,
          "AppAppearance maps cleanly to nil, .aqua, and .darkAqua")
    let appearanceSuite = "com.dilyar.TomatoBarPersonal.AppearanceTest.\(UUID().uuidString)"
    let appearanceDefaults = UserDefaults(suiteName: appearanceSuite)!
    defer { appearanceDefaults.removePersistentDomain(forName: appearanceSuite) }
    check(AppAppearance.current(in: appearanceDefaults) == .system,
          "AppAppearance.current defaults to .system when unset")
    appearanceDefaults.set("dark", forKey: AppAppearance.defaultsKey)
    check(AppAppearance.current(in: appearanceDefaults) == .dark,
          "AppAppearance.current reads persisted dark preference")
    appearanceDefaults.set("light", forKey: AppAppearance.defaultsKey)
    check(AppAppearance.current(in: appearanceDefaults) == .light,
          "AppAppearance.current reads persisted light preference")
    appearanceDefaults.set("corrupt", forKey: AppAppearance.defaultsKey)
    check(AppAppearance.current(in: appearanceDefaults) == .system,
          "AppAppearance.current falls back to .system on unknown values")
    AppAppearance.apply(.dark, to: nil)
    check(true, "AppAppearance.apply safely handles nil NSApplication")

    // 2. Dynamic NSColor resolution in .aqua and .darkAqua + Light Mode exact backward compatibility
    check(Garden.isDarkAppearance(NSAppearance(named: .darkAqua)!) &&
          !Garden.isDarkAppearance(NSAppearance(named: .aqua)!),
          "Garden.isDarkAppearance distinguishes .darkAqua and .aqua")

    let expectedLightSemantic: [(NSColor, Garden.RGB, Double, String)] = [
        (Garden.paperNSColor, Garden.paperRGB, 1.0, "paper"),
        (NSColor(Garden.ink), Garden.inkRGB, 1.0, "ink"),
        (NSColor(Garden.muted), Garden.mutedRGB, 1.0, "muted"),
        (NSColor(Garden.red), Garden.redRGB, 1.0, "red"),
        (NSColor(Garden.redFill), Garden.redRGB, 1.0, "redFill"),
        (NSColor(Garden.onAccent), Garden.paperRGB, 1.0, "onAccent"),
        (NSColor(Garden.line), Garden.lineRGB, 1.0, "line"),
        (NSColor(Garden.surface), Garden.surfaceRGB, 1.0, "surface"),
        (NSColor(Garden.surfaceMuted), Garden.surfaceMutedRGB, 1.0, "surfaceMuted"),
        (NSColor(Garden.cardSurface), Garden.surfaceRGB, 0.36, "cardSurface"),
        (NSColor(Garden.cardSurfaceLower), Garden.surfaceRGB, 0.30, "cardSurfaceLower"),
        (NSColor(Garden.projectHeaderSurface), Garden.surfaceRGB, 0.55, "projectHeaderSurface"),
        (NSColor(Garden.projectBodySurface), Garden.surfaceRGB, 0.24, "projectBodySurface"),
        (NSColor(Garden.looseBodySurface), Garden.surfaceRGB, 0.15, "looseBodySurface"),
        (NSColor(Garden.popoverNextSurface), Garden.lineRGB, 0.16, "popoverNextSurface"),
        (NSColor(Garden.popoverNextRowSurface), Garden.surfaceRGB, 0.72, "popoverNextRowSurface"),
        (NSColor(Garden.cardBorder), Garden.lineRGB, 0.34, "cardBorder"),
        (NSColor(Garden.projectBorder), Garden.lineRGB, 0.40, "projectBorder"),
        (NSColor(Garden.looseBorder), Garden.lineRGB, 0.30, "looseBorder"),
        (NSColor(Garden.inputBorder), Garden.lineRGB, 0.85, "inputBorder"),
        (NSColor(Garden.pillTrack), Garden.lineRGB, 0.30, "pillTrack"),
        (NSColor(Garden.chipMutedBackground), Garden.lineRGB, 0.40, "chipMutedBackground"),
        (NSColor(Garden.projectPillBackground), Garden.surfaceRGB, 0.90, "projectPillBackground"),
        (NSColor(Garden.rowHover), Garden.lineRGB, 0.20, "rowHover"),
        (NSColor(Garden.hoverCapsuleSurface), Garden.paperRGB, 0.95, "hoverCapsuleSurface"),
        (NSColor(Garden.heatmapEmpty), Garden.lineRGB, 0.32, "heatmapEmpty"),
        (Garden.swatchStrokeNSColor, Garden.RGB(red: 0, green: 0, blue: 0), 0.14, "swatchStroke")
    ]
    for (color, rgb, alpha, label) in expectedLightSemantic {
        let resolved = resolvedRGB(color, dark: false)
        check(resolved != nil && approxEqual(resolved!.rgb, rgb) && abs(resolved!.alpha - alpha) <= 0.01,
              "Light semantic token \(label) preserves exact Light RGB and alpha")
    }

    let expectedDarkSemantic: [(NSColor, Garden.RGB, Double, String)] = [
        (Garden.paperNSColor, Garden.darkPaperRGB, 1.0, "paper"),
        (NSColor(Garden.ink), Garden.darkInkRGB, 1.0, "ink"),
        (NSColor(Garden.muted), Garden.darkMutedRGB, 1.0, "muted"),
        (NSColor(Garden.red), Garden.darkRedRGB, 1.0, "red"),
        (NSColor(Garden.redFill), Garden.darkRedFillRGB, 1.0, "redFill"),
        (NSColor(Garden.onAccent), Garden.darkOnAccentRGB, 1.0, "onAccent"),
        (NSColor(Garden.line), Garden.darkLineRGB, 1.0, "line"),
        (NSColor(Garden.surface), Garden.darkSurfaceRGB, 1.0, "surface"),
        (NSColor(Garden.surfaceMuted), Garden.darkSurfaceMutedRGB, 1.0, "surfaceMuted"),
        (NSColor(Garden.cardSurface), Garden.darkSurfaceRGB, 1.0, "cardSurface"),
        (NSColor(Garden.cardSurfaceLower), Garden.darkSurfaceRGB, 1.0, "cardSurfaceLower"),
        (NSColor(Garden.projectHeaderSurface), Garden.darkSurfaceRGB, 1.0, "projectHeaderSurface"),
        (NSColor(Garden.projectBodySurface), Garden.darkSubtleSurfaceRGB, 1.0, "projectBodySurface"),
        (NSColor(Garden.looseBodySurface), Garden.darkSubtleSurfaceRGB, 1.0, "looseBodySurface"),
        (NSColor(Garden.popoverNextSurface), Garden.darkSubtleSurfaceRGB, 1.0, "popoverNextSurface"),
        (NSColor(Garden.popoverNextRowSurface), Garden.darkSurfaceRGB, 1.0, "popoverNextRowSurface"),
        (NSColor(Garden.cardBorder), Garden.darkLineRGB, 1.0, "cardBorder"),
        (NSColor(Garden.projectBorder), Garden.darkLineRGB, 1.0, "projectBorder"),
        (NSColor(Garden.looseBorder), Garden.darkLineRGB, 1.0, "looseBorder"),
        (NSColor(Garden.inputBorder), Garden.darkLineRGB, 1.0, "inputBorder"),
        (NSColor(Garden.pillTrack), Garden.darkSurfaceMutedRGB, 1.0, "pillTrack"),
        (NSColor(Garden.chipMutedBackground), Garden.darkSurfaceMutedRGB, 1.0, "chipMutedBackground"),
        (NSColor(Garden.projectPillBackground), Garden.darkSurfaceMutedRGB, 1.0, "projectPillBackground"),
        (NSColor(Garden.rowHover), Garden.darkSurfaceMutedRGB, 1.0, "rowHover"),
        (NSColor(Garden.hoverCapsuleSurface), Garden.darkPaperRGB, 0.96, "hoverCapsuleSurface"),
        (NSColor(Garden.heatmapEmpty), Garden.darkLineRGB, 0.42, "heatmapEmpty"),
        (Garden.swatchStrokeNSColor, Garden.RGB(red: 1, green: 1, blue: 1), 0.20, "swatchStroke")
    ]
    for (color, rgb, alpha, label) in expectedDarkSemantic {
        let resolved = resolvedRGB(color, dark: true)
        check(resolved != nil && approxEqual(resolved!.rgb, rgb) && abs(resolved!.alpha - alpha) <= 0.01,
              "Dark semantic token \(label) resolves to Warm Charcoal RGB and alpha")
    }

    // 3. All 9 palette entries resolve cleanly in Light & Dark and satisfy Dark WCAG AA (>= 4.5:1)
    let darkBgSurfaces: [(Garden.RGB, String)] = [
        (Garden.darkPaperRGB, "darkPaper"),
        (Garden.darkSurfaceRGB, "darkSurface"),
        (Garden.darkSubtleSurfaceRGB, "darkSubtleSurface")
    ]
    for entry in Garden.colorPalette + [Garden.mutedPalette] {
        let lightResolved = resolvedRGB(entry.nsColor, dark: false)
        let darkResolved = resolvedRGB(entry.nsColor, dark: true)
        check(lightResolved != nil && approxEqual(lightResolved!.rgb, entry.rgb) &&
              darkResolved != nil && approxEqual(darkResolved!.rgb, entry.darkRGB) &&
              approxEqual(resolvedRGB(entry.nsColor(isDark: false), dark: false)!.rgb, entry.rgb) &&
              approxEqual(resolvedRGB(entry.nsColor(isDark: true), dark: true)!.rgb, entry.darkRGB),
              "PaletteColor \(entry.name) resolves exact Light and Dark RGBs")

        for (bg, bgName) in darkBgSurfaces {
            let cr = Garden.contrastRatio(entry.darkRGB, bg)
            check(cr >= 4.5, "Dark palette text \(entry.name) over \(bgName) meets WCAG AA (\(cr) >= 4.5)")
        }

        // Day tile foreground contrast (0.85 alpha over darkSurfaceRGB)
        let tileComposite = Garden.blended(entry.darkRGB, alpha: 0.85, over: Garden.darkSurfaceRGB)
        let prefersDark = Garden.prefersDarkForeground(for: entry.darkRGB, opacity: 0.85, isDark: true)
        let chosenRGB = prefersDark ? Garden.darkPaperRGB : Garden.darkOnAccentRGB
        let otherRGB = prefersDark ? Garden.darkOnAccentRGB : Garden.darkPaperRGB
        let chosenCR = Garden.contrastRatio(tileComposite, chosenRGB)
        let otherCR = Garden.contrastRatio(tileComposite, otherRGB)
        check(chosenCR >= otherCR && chosenCR >= 4.5,
              "Dark day tile \(entry.name) picks higher-contrast foreground (\(chosenCR) vs \(otherCR)) >= 4.5")

        let fgNS = Garden.foregroundNSColor(for: entry, opacity: 1.0, isDark: true).usingColorSpace(.sRGB)
        let expectedNS = Garden.prefersDarkForeground(for: entry.darkRGB, opacity: 1.0, isDark: true)
            ? Garden.darkPaperRGB : Garden.darkOnAccentRGB
        check(fgNS != nil && approxEqual(Garden.RGB(red: Double(fgNS!.redComponent), green: Double(fgNS!.greenComponent), blue: Double(fgNS!.blueComponent)), expectedNS),
              "foregroundNSColor(for: \(entry.name), isDark: true) returns explicit fixed dark/light sRGB")
    }

    // Explicit fixed sRGB check on foregroundColor(..., isDark: true) so adaptive ink/paper cannot invert it
    let darkTileFg = Garden.foregroundColor(for: "番茄红", opacity: 0.85, isDark: true)
    let darkTileResolved = resolvedRGB(NSColor(darkTileFg), dark: false)
    let darkTileDarkResolved = resolvedRGB(NSColor(darkTileFg), dark: true)
    check(darkTileResolved != nil && darkTileDarkResolved != nil &&
          approxEqual(darkTileResolved!.rgb, darkTileDarkResolved!.rgb),
          "foregroundColor(..., isDark: true) returns non-adaptive fixed sRGB color")

    // 4. Core dark UI surfaces, primary accent button, Month L0-L5, and Tomy capsule WCAG AA >= 4.5:1
    for (bg, bgName) in darkBgSurfaces + [(Garden.darkSurfaceMutedRGB, "darkSurfaceMuted")] {
        check(Garden.contrastRatio(Garden.darkInkRGB, bg) >= 4.5,
              "darkInk over \(bgName) meets WCAG AA")
        check(Garden.contrastRatio(Garden.darkMutedRGB, bg) >= 4.5,
              "darkMuted over \(bgName) meets WCAG AA")
        check(Garden.contrastRatio(Garden.darkRedRGB, bg) >= 4.5,
              "darkRed over \(bgName) meets WCAG AA")
    }
    check(Garden.contrastRatio(Garden.darkOnAccentRGB, Garden.darkRedFillRGB) >= 4.5,
          "darkOnAccent over darkRedFill meets WCAG AA")

    let monthL0 = Garden.blended(Garden.darkLineRGB, alpha: 0.42, over: Garden.darkSurfaceRGB)
    check(Garden.contrastRatio(Garden.darkInkRGB, monthL0) >= 4.5,
          "Dark Month L0 cell meets WCAG AA with darkInk")
    for level in 0..<5 {
        let alpha = 0.20 + Double(level) * 0.15
        let cellBg = Garden.blended(Garden.darkRedFillRGB, alpha: alpha, over: Garden.darkSurfaceRGB)
        check(Garden.contrastRatio(Garden.darkInkRGB, cellBg) >= 4.5,
              "Dark Month L\(level + 1) cell (alpha \(alpha)) meets WCAG AA with darkInk")
    }

    let black = Garden.RGB(red: 0, green: 0, blue: 0)
    let white = Garden.RGB(red: 1, green: 1, blue: 1)
    for (backdrop, name) in [(black, "#000000"), (white, "#FFFFFF")] {
        let capsuleBg = Garden.blended(Garden.darkPaperRGB, alpha: 0.96, over: backdrop)
        check(Garden.contrastRatio(Garden.darkInkRGB, capsuleBg) >= 4.5 &&
              Garden.contrastRatio(Garden.darkMutedRGB, capsuleBg) >= 4.5 &&
              Garden.contrastRatio(Garden.darkRedRGB, capsuleBg) >= 4.5,
              "Dark Tomy hover capsule over \(name) meets WCAG AA for ink, muted, and red")
    }

    // 5. TBStatusItem delta-filtered appearance sync + refresh hooks
    let savedAppearance = UserDefaults.standard.object(forKey: AppAppearance.defaultsKey)
    let savedAppAppearance = NSApp?.appearance
    defer {
        if let v = savedAppearance { UserDefaults.standard.set(v, forKey: AppAppearance.defaultsKey) }
        else { UserDefaults.standard.removeObject(forKey: AppAppearance.defaultsKey) }
        NSApp?.appearance = savedAppAppearance
    }
    UserDefaults.standard.removeObject(forKey: AppAppearance.defaultsKey)
    let syncStatusItem = TBStatusItem()
    check(syncStatusItem.applyAppearanceIfNeeded() && syncStatusItem.lastAppliedAppearance == .system,
          "TBStatusItem applies initial system appearance")
    check(!syncStatusItem.applyAppearanceIfNeeded(),
          "TBStatusItem ignores repeated apply when appearance preference is unchanged")
    UserDefaults.standard.set("dark", forKey: AppAppearance.defaultsKey)
    check(syncStatusItem.applyAppearanceIfNeeded() &&
          syncStatusItem.lastAppliedAppearance == .dark &&
          NSApp?.appearance?.name == .darkAqua,
          "TBStatusItem updates NSApp.appearance when preference flips to dark")
    UserDefaults.standard.set("anything", forKey: "qa13UnrelatedDefaultsProbe")
    UserDefaults.standard.removeObject(forKey: "qa13UnrelatedDefaultsProbe")
    check(!syncStatusItem.applyAppearanceIfNeeded(),
          "TBStatusItem ignores unrelated UserDefaults changes")
    UserDefaults.standard.set("light", forKey: AppAppearance.defaultsKey)
    check(syncStatusItem.applyAppearanceIfNeeded() &&
          syncStatusItem.lastAppliedAppearance == .light &&
          NSApp?.appearance?.name == .aqua,
          "TBStatusItem updates NSApp.appearance when preference flips to light")

    let syncReminder = TBReminder()
    syncReminder.refreshAppearance()
    let syncPet = TomyPetController(timer: statusTimer)
    syncPet.refreshAppearance()
    syncPet.shutdown()
}
print("PASS: \(checks) actual TBTimer bridge checks including Phase 0.5C dark mode & WCAG AA tests")

// Synthetic clocks; no wall-clock waits, real preference changes or real-user store.
do {
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(secondsFromGMT: 0)!
    for seconds: TimeInterval in [172_800, -172_800] {
        let store = FocusStore(url: scratch.appendingPathComponent("countdown-clock-\(Int(seconds))/sessions.json"))
        let clockTimer = TBTimer(store: store)
        clockTimer.startWork()
        let checkpoint = clockTimer.state.checkpoint
        let newWallTime = checkpoint.addingTimeInterval(seconds)
        let elapsedAtCheckpoint = clockTimer.state.elapsedWorkSeconds(at: checkpoint)
        clockTimer.systemClockDidChange(at: newWallTime, calendar: utc)
        check(clockTimer.now == newWallTime && clockTimer.state.phase == .work &&
              clockTimer.state.paused && !clockTimer.isTickerRunning &&
              clockTimer.history.calendarDay == utc.startOfDay(for: newWallTime),
              "large clock jump across a day pauses active countdown and updates the calendar")
        let persisted = try store.load()
        check(persisted.paused && persisted.checkpoint == newWallTime && persisted.records.isEmpty &&
              persisted.elapsedWorkSeconds(at: newWallTime) == elapsedAtCheckpoint,
              "forward/backward clock jump never earns focus time or a completed round")
    }
    // Synchronized progress is a late callback, not a wall-clock discontinuity.
    var sample: TBTimer.ClockSample = (Date(timeIntervalSince1970: 1_799_971_199), 0)
    let fixed = TBTimer(store: FocusStore(url: scratch.appendingPathComponent("fixed-clock/sessions.json")),
                        clock: { sample })
    fixed.workIntervalLength = 25
    fixed.startWork(timingMode: .fixed)
    let originalDeadline = fixed.state.deadline!
    let jumped = originalDeadline.addingTimeInterval(172_800)
    sample.uptime += jumped.timeIntervalSince(sample.wall)
    sample.wall = jumped
    fixed.systemClockDidChange(at: jumped, calendar: utc)
    check(fixed.now == jumped && fixed.state.phase == .workFinished &&
          fixed.state.records.first?.endedAt == originalDeadline,
          "fixed timer receives the exact injected clock and caps completion at its existing deadline")

    let midnight = utc.startOfDay(for: sample.wall).addingTimeInterval(86400)
    func advance(_ seconds: Double, offset: Double = 0) {
        sample.wall.addTimeInterval(seconds + offset)
        sample.uptime += seconds
    }
    func makeTimer() -> TBTimer {
        TBTimer(store: FocusStore(url: scratch.appendingPathComponent("dual-\(UUID()).json")), clock: { sample })
    }
    for jump in [-300.0, 300.0, -2.0, 2.0] {
        let timer = makeTimer()
        let id = UUID()
        let minutes = jump < 0 ? 120 : 1
        check(timer.startAssistantFocus(id: id, minutes: minutes, label: "QA") == .started, "start synthetic G03")
        advance(0, offset: jump)
        timer.systemClockDidChange()
        let status = timer.assistantFocusStatus(id: id)
        check(status.0 == .paused && status.1 == minutes * 60 && timer.state.records.isEmpty &&
              timer.timeLeft == (minutes == 120 ? "120:00" : "01:00"), "G03 freezes both directions")
        check(!timer.isTickerRunning && timer.pausedForClock && timer.phaseLabel.contains("系统时间变化"),
              "clock freeze is visible and requires human resume")
        advance(400)
        timer.systemClockDidChange()
        check(timer.state.paused && timer.state.remaining == Double(minutes * 60), "no auto resume")
        timer.togglePause()
        advance(17)
        timer.stop()
        check(timer.state.records.count == 1 && timer.state.records[0].seconds == 17 &&
              timer.assistantFocusStatus(id: id).0 == .endedWithoutCompletion && !timer.pausedForClock,
              "early stop excludes untrusted and paused time")
    }
    let cancelClock = makeTimer()
    cancelClock.startWork()
    advance(1, offset: 300)
    check(!cancelClock.freezeForCancel() && cancelClock.pausedForClock && cancelClock.state.paused,
          "a new anomaly cannot open a cancel dialog whose dismissal would resume")
    check(cancelClock.freezeForCancel(), "a second explicit cancel still works while paused")
    cancelClock.cancel()
    sample.wall = midnight.addingTimeInterval(-4)
    let delayed = makeTimer()
    delayed.startWork()
    advance(6, offset: 0.75)
    delayed.systemClockDidChange(calendar: utc)
    check(delayed.history.calendarDay == midnight && !delayed.state.paused && delayed.timeLeft == "24:54",
          "midnight and a small correction use monotonic elapsed time")
    var tokyo = utc
    tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    delayed.refreshCalendarIfNeeded(calendar: tokyo)
    check(!delayed.state.paused && delayed.history.calendarTimeZone == tokyo.timeZone,
          "a zone change updates the calendar, not the countdown")
    advance(3594, offset: -1.25)
    delayed.systemClockDidChange()
    delayed.systemClockDidChange()
    check(delayed.state.records.count == 1 && delayed.state.records[0].seconds == 1500 &&
          delayed.state.records[0].completed, "one hour late still credits only 25 minutes once")
    delayed.startRest()
    advance(0, offset: 300)
    delayed.systemClockDidChange()
    check(delayed.state.phase == .rest && delayed.state.paused && delayed.state.records.count == 1,
          "a rest jump cannot finish rest or create work")

    let crashStore = FocusStore(url: scratch.appendingPathComponent("clock-crash.json"))
    let active = TBTimer(store: crashStore, clock: { sample })
    active.startWork()
    advance(7)
    active.systemClockDidChange()
    let checkpoint = active.state.checkpoint
    advance(0, offset: 3000)
    check(active.addTodo("QA") == nil && active.state.checkpoint == checkpoint,
          "an unrelated transaction cannot advance a running checkpoint with an unverified wall time")
    let restored = TBTimer(store: crashStore, clock: { sample })
    check(restored.state.paused && restored.state.remaining == 1493 && restored.state.records.isEmpty &&
          restored.state.elapsedWorkSeconds(at: sample.wall) == 7, "restart recovers the trusted checkpoint only")
    active.togglePause()
    check(active.pausedForClock && active.state.remaining == 1493, "first button event cannot implicitly resume")
    active.togglePause()
    advance(3)
    active.pauseForLifecycle()
    advance(0, offset: 86400)
    active.refreshCalendarIfNeeded()
    check(active.state.paused && active.state.remaining == 1490 && !active.isTickerRunning, "sleep excludes offline time")
    active.togglePause()
    advance(2)
    active.stop()
    check(active.state.records.first?.seconds == 12 && active.state.records.first?.segments.count == 3,
          "resume starts a fresh segment; sleep and jump gaps are not credited")

    let actions = makeTimer()
    actions.startWork(roundMinutes: 7)
    advance(12)
    actions.togglePause()
    advance(33)
    actions.systemClockDidChange()
    check(actions.state.paused && actions.displayClock == "06:48", "pause keeps the dial frozen")
    actions.togglePause()
    advance(4)
    actions.discardFromDial()
    check(actions.state.phase == .idle && actions.draftMinutes == 7 && actions.state.records.isEmpty,
          "discard after resume returns to the same draft without a record")
    actions.startWork()
    advance(12)
    actions.togglePause()
    advance(33)
    actions.togglePause()
    advance(4)
    actions.endWork()
    actions.endWork()
    check(actions.state.records.count == 1 && actions.state.records.first?.seconds == 16 &&
          actions.state.records.first?.segments.count == 2, "early save once excludes the pause")
    actions.startWork(roundMinutes: 1)
    advance(60)
    actions.endWork()
    actions.endWork()
    check(actions.showingCompletion && actions.state.records.count == 2 && actions.state.records.first?.seconds == 60,
          "a late or repeated early-finish action must not clear a completed round")
    actions.extendRound()
    advance(9)
    actions.endWork()
    check(actions.state.records.count == 2 && actions.state.records.first?.seconds == 69,
          "early finish during continuation merges the new seconds exactly once")

    check(FocusSound.off.buffer() == nil, "sound defaults to silence without an audio buffer")
    for type in [FocusSound.white, .brown] {
        let buffer = type.buffer()!
        let data = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        check(data.allSatisfy { $0.isFinite && abs($0) <= 1 } && data.contains { $0 != 0 },
              "ambient loop has bounded nonzero samples")
    }
    let returning = makeTimer()
    returning.selectSound(.white)
    check(returning.sound == .off, "cannot start audio in idle")
    returning.startWork(roundMinutes: 1)
    advance(60)
    returning.systemClockDidChange()
    let savedBeforeBreak = returning.state.records
    returning.startRest()
    returning.resumeAfterBreak = true
    advance(25)
    returning.returnFromBreak()
    returning.returnFromBreak()
    check(returning.showingCompletion && !returning.resumeAfterBreak && returning.displayClock == "已完成",
          "back cancels automatic start and severs the overtime anchor")
    returning.extendRound()
    check(returning.displayClock == "04:00" && returning.state.records == savedBeforeBreak,
          "break never counts toward a restored countdown")
    returning.discardFromDial()
    returning.draftMinutes = 215
    returning.takeBreak()
    returning.returnFromBreak()
    check(returning.state.phase == .idle && returning.draftMinutes == 215 && returning.state.records == savedBeforeBreak,
          "independent break returns to the unchanged draft")

    returning.takeBreak()
    returning.endBreakNow(startNext: true)
    check(returning.state.phase == .work && returning.state.planned == 215 * 60,
          "independent play consumes today's draft, never the last completed round length")
    returning.discardFromDial()

    let quiet = makeTimer()
    var interrupts = 0
    quiet.onAttention = { interrupts += 1 }
    quiet.startWork(roundMinutes: 1)
    quiet.quietFocus = true
    advance(60)
    quiet.systemClockDidChange()
    advance(25)
    quiet.systemClockDidChange()
    check(quiet.showingCompletion && !quiet.quietFocus && quiet.displayClock == "+00:25" &&
          quiet.timeLeft == "+00:25" && interrupts == 0, "inline completion leaves both surfaces open")
    quiet.extendRound()
    advance(1)
    quiet.systemClockDidChange()
    check(quiet.displayClock == "03:34" && quiet.state.planned == 300, "same target and clock after +")
    quiet.adjustWork(byMinutes: -5)
    check(quiet.displayClock == "+00:26" && quiet.state.records.count == 1 && quiet.state.rounds == 1,
          "undo does not double book")
    quiet.startRest()
    quiet.resumeAfterBreak = true
    quiet.endBreakNow(startNext: true)
    check(quiet.state.phase == .work && quiet.state.planned == 60 && !quiet.resumeAfterBreak, "repeat the one minute draft once")
    check(interrupts == 0, "direct next round must not briefly interrupt with a rest reminder")
    advance(60)
    quiet.discardFromDial()
    check(quiet.state.phase == .workFinished && quiet.state.records.count == 2, "deadline beats an open stop panel")
    advance(0, offset: 3600)
    quiet.systemClockDidChange()
    quiet.extendRound()
    check(quiet.displayClock == "04:00", "a wall jump cannot earn an extra hour")
    quiet.discardFromDial()
    check(quiet.state.records.count == 2 && quiet.state.records.first?.seconds == 60,
          "discard extension preserves completed record")

    let resumed = makeTimer()
    resumed.startWork(roundMinutes: 1)
    advance(65)
    resumed.systemClockDidChange()
    resumed.extendRound()
    advance(5)
    resumed.pauseForLifecycle()
    advance(3600)
    resumed.togglePause()
    resumed.adjustWork(byMinutes: -5)
    resumed.extendRound()
    check(resumed.displayClock == "04:00" && resumed.state.planned == 300,
          "undo after sleep cannot turn the sleep gap into credited overtime")
    advance(240)
    resumed.systemClockDidChange()
    check(resumed.state.records.count == 1 && resumed.state.records[0].seconds == 300 &&
          resumed.state.rounds == 1, "extension after a gap only merges validated segments")

    let retarget = makeTimer()
    for title in ["Alpha", "Beta"] {
        check(retarget.saveTask(nil, title: title, tags: [title], plan: TaskPlan()) == nil, "seed two local tasks")
    }
    retarget.startWork(roundMinutes: 1)
    let deadline = retarget.state.deadline
    advance(9)
    retarget.pickForRound(retarget.state.todos[0].id)
    advance(10)
    retarget.pickForRound(retarget.state.todos[1].id)
    check(retarget.state.deadline == deadline && retarget.displayClock == "00:41", "task selection never pauses or restarts")
    advance(41)
    retarget.systemClockDidChange()
    check(retarget.state.records.count == 1 && retarget.state.records[0].todoID == retarget.state.todos[1].id &&
          retarget.state.records[0].tags == ["Beta"], "only the final selected task receives the completed round")
    let assistant = makeTimer()
    let token = UUID()
    check(assistant.startAssistantFocus(id: token, minutes: 1, label: "Test") == .started, "assistant control fixture")
    advance(60)
    assistant.systemClockDidChange()
    assistant.extendRound()
    check(assistant.state.phase == .workFinished && !assistant.canExtend && assistant.state.records.first?.id == token,
          "a one-shot assistant round cannot be extended")

}

// MARK: - Phase 4.2 Path B Local UX & TBTimer Bridge Tests

do {
    let p42Dir = scratch.appendingPathComponent("phase4-2-pathb")
    try FileManager.default.createDirectory(at: p42Dir, withIntermediateDirectories: true)
    let p42Store = FocusStore(url: p42Dir.appendingPathComponent("sessions.json"))
    let p42Timer = TBTimer(store: p42Store)
    p42Timer.workIntervalLength = 25

    check(p42Timer.nextSessionTimingMode == .fixed, "TBTimer starts with a countdown")
    p42Timer.startWork(timingMode: .countUp)
    p42Timer.stop()
    check(p42Timer.state.phase == .idle && p42Timer.nextSessionTimingMode == .fixed, "one-off count up")
    p42Timer.startWork()
    check(p42Timer.state.timingMode == .fixed, "countdown remains the default")
    p42Timer.cancel()

    var gSeed = FocusState()
    let gStart = Date().addingTimeInterval(-1900)
    gSeed.startWork(name: "桥接测试", seconds: 1500, tags: ["数学"], at: gStart)
    gSeed.tick(at: gStart.addingTimeInterval(1500))
    gSeed.checkpoint = gStart.addingTimeInterval(1500)
    let gStore = FocusStore(url: scratch.appendingPathComponent("phase4-2-complete/sessions.json"))
    try gStore.save(gSeed)
    let gTimer = TBTimer(store: gStore)
    check(gTimer.showingCompletion && gTimer.state.records.count == 1, "inline completion survives reload")
    gTimer.skipRest()

    // 2. Manual durationOnly & exact timed backfill + reviewStats + todayCount isolation
    let cal = Calendar.current
    let todayDate = gTimer.now
    let todayKey = FocusRecord.dayKey(for: todayDate, calendar: cal)
    let yesterdayDate = cal.date(byAdding: .day, value: -1, to: todayDate)!
    let yesterdayKey = FocusRecord.dayKey(for: yesterdayDate, calendar: cal)

    let countBeforeBackfill = gTimer.todayCount
    let yErr = gTimer.addDurationOnlyBackfill(
        name: "昨日补录练习",
        occurredDayKey: yesterdayKey,
        minutes: 45,
        tags: ["物理"],
        isEstimated: true
    )
    check(yErr == nil, "yesterday durationOnly backfill saves cleanly")
    let yRec = gTimer.state.records[0]
    check(yRec.startedAt == nil && yRec.endedAt == nil && yRec.plannedSeconds == nil &&
          yRec.segments.isEmpty && !yRec.completed && yRec.recordedSeconds == 2700 &&
          gTimer.todayCount == countBeforeBackfill,
          "backfill sets nil timestamps/plannedSeconds, completed=false, and does not inflate todayCount")

    let todayStats = gTimer.history.reviewStats(period: .day, date: todayDate, calendar: cal)
    let yesterdayStats = gTimer.history.reviewStats(period: .day, date: yesterdayDate, calendar: cal)
    check(todayStats.backfillSeconds == 0 && yesterdayStats.backfillSeconds == 2700 && yesterdayStats.hasEstimated,
          "reviewStats isolates yesterday 45m backfill from today")

    // Exact backfill overlap check through TBTimer
    let slotBase = cal.startOfDay(for: yesterdayDate).addingTimeInterval(11 * 3600)
    check(gTimer.addTimedBackfill(
        name: "精确补录A",
        startedAt: slotBase,
        endedAt: slotBase.addingTimeInterval(25 * 60)
    ) == nil, "exact timed backfill saves cleanly")
    check(gTimer.overlappingTimedRecords(
        start: slotBase.addingTimeInterval(25 * 60),
        end: slotBase.addingTimeInterval(30 * 60)
    ).isEmpty, "adjacent 11:25-11:30 reports zero overlap")
    let hits = gTimer.overlappingTimedRecords(
        start: slotBase.addingTimeInterval(24 * 60),
        end: slotBase.addingTimeInterval(30 * 60)
    )
    check(hits.count == 1 && hits[0].overlapSeconds == 60, "11:24-11:30 detects 60s overlap through TBTimer")

    // editRecord stamps updatedAt without modifying createdAt or occurredDayKey
    let beforeCreatedAt = yRec.createdAt
    check(gTimer.editRecord(id: yRec.id, name: "昨日补录修改", tags: ["物理"], expected: yRec) == nil,
          "editRecord succeeds on durationOnly record")
    let editedY = gTimer.state.records.first { $0.id == yRec.id }!
    check(editedY.createdAt == beforeCreatedAt && editedY.updatedAt != nil && editedY.occurredDayKey == yesterdayKey,
          "editRecord stamps updatedAt while preserving createdAt and occurredDayKey")

    // 3. Reflection CRUD + FocusHistory publishing + archived completed todo count accuracy
    gTimer.addTodo("待归档已完成任务", tags: ["英语"])
    let completedTodoID = gTimer.state.todos.last!.id
    gTimer.toggleTodo(id: completedTodoID)
    var seededWithArchive = gTimer.state
    if let idx = seededWithArchive.todos.firstIndex(where: { $0.id == completedTodoID }) {
        seededWithArchive.todos[idx].isArchivedBySync = true
        seededWithArchive.todos[idx].archivedBySyncAt = todayDate
    }
    try gStore.save(seededWithArchive)
    let archTimer = TBTimer(store: gStore)
    check(archTimer.history.reviewStats(period: .day, date: todayDate, calendar: cal).completedTodosCount >= 1,
          "reviewStats keeps archived completed todos in today's completedTodosCount")

    check(archTimer.addReflection(dayKey: todayKey, todoID: completedTodoID, takeaway: "掌握了桥接契约") == nil,
          "addReflection saves cleanly")
    let reflID = archTimer.state.reflections[0].id
    check(archTimer.history.reflections.count == 1 && !archTimer.history.reflections[0].shareWithMuse,
          "FocusHistory publishes reflections with default shareWithMuse=false")
    check(archTimer.setReflectionShared(id: reflID, shared: true) == nil &&
          archTimer.history.reflections[0].shareWithMuse,
          "setReflectionShared updates and publishes to FocusHistory")
    check(archTimer.deleteReflection(id: reflID) == nil && archTimer.history.reflections.isEmpty,
          "deleteReflection removes and publishes cleanly")

    // 4. loadFailed lock-guard blocks all new 4.2 mutations and preserves corrupt disk bytes
    let corruptDir = scratch.appendingPathComponent("phase4-2-corrupt")
    try FileManager.default.createDirectory(at: corruptDir, withIntermediateDirectories: true)
    let corruptURL = corruptDir.appendingPathComponent("sessions.json")
    let corruptBytes = Data("{not-json".utf8)
    try corruptBytes.write(to: corruptURL)
    let lockedTimer = TBTimer(store: FocusStore(url: corruptURL))
    check(lockedTimer.storageError != nil, "corrupt store locks TBTimer")
    let lockedDiskBytes = try Data(contentsOf: corruptURL)
    check(lockedTimer.addDurationOnlyBackfill(name: "锁库", occurredDayKey: todayKey, minutes: 20) != nil &&
          lockedTimer.addTimedBackfill(name: "锁库2", startedAt: slotBase, endedAt: slotBase.addingTimeInterval(600)) != nil &&
          lockedTimer.addReflection(dayKey: todayKey, takeaway: "锁库笔记") != nil &&
          lockedTimer.setReflectionShared(id: UUID(), shared: true) != nil &&
          lockedTimer.deleteReflection(id: UUID()) != nil &&
          lockedDiskBytes == corruptBytes,
          "loadFailed blocks all backfill and reflection writes and preserves corrupt file bytes")
}
print("PASS: \(checks) actual TBTimer bridge checks including Phase 4.2 Path B UX tests")

// MARK: - Phase 4.3 Path A BridgeCoordinator File-System & Privacy Tests

do {
    func jsonBytes(_ obj: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])
    }

    let p43AppSupport = scratch.appendingPathComponent("phase4-3-support")
    let p43SyncDir = scratch.appendingPathComponent("phase4-3-sync")
    try FileManager.default.createDirectory(at: p43AppSupport, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: p43SyncDir, withIntermediateDirectories: true)

    let p43Store = FocusStore(url: p43AppSupport.appendingPathComponent("sessions.json"))
    let p43Timer = TBTimer(store: p43Store)
    p43Timer.addTodo("纯本地自建保密任务", tags: ["个人"])
    let localTodoID = p43Timer.state.todos.first!.id
    p43Timer.toggleTodo(id: localTodoID) // completed local task MUST be excluded from bridge summary & tasks.json!

    let metaURL = p43AppSupport.appendingPathComponent("bridge-state.json")

    // 1. Default OFF: fresh coordinator has bridgeEnabled=false & creates zero files
    let offCoord = BridgeCoordinator(timer: p43Timer, metadataURL: metaURL, testDirectoryOverrideURL: p43SyncDir)
    let syncContentsInitial = try FileManager.default.contentsOfDirectory(atPath: p43SyncDir.path)
    check(!offCoord.config.bridgeEnabled && !offCoord.config.exportRecentSessions && syncContentsInitial.isEmpty,
          "fresh BridgeCoordinator defaults to disabled and writes zero files")

    // 2. Corrupt bridge-state.json fails closed without clearing its own FocusState
    // ledger. Use a separate fixture rather than making the later test's writer stale.
    let ledgerStore = FocusStore(url: p43AppSupport.appendingPathComponent("corrupt-fixture/sessions.json"))
    var seedLedgerState = FocusState()
    seedLedgerState.appliedRequestLedger["muse|keep-ledger"] = AppliedRequestRecord(
        localPayloadSHA256: "abc", status: .applied, appliedAt: now, requestCreatedAt: now, targetID: nil
    )
    try ledgerStore.save(seedLedgerState)
    let ledgerTimer = TBTimer(store: ledgerStore)
    let corruptMetaURL = scratch.appendingPathComponent("corrupt-bridge-state.json")
    try Data("{bad-meta".utf8).write(to: corruptMetaURL)
    let corruptCoord = BridgeCoordinator(timer: ledgerTimer, metadataURL: corruptMetaURL, testDirectoryOverrideURL: p43SyncDir)
    corruptCoord.scanInbox(now: now)
    corruptCoord.refreshExports(now: now)
    let corruptSyncContents = try FileManager.default.contentsOfDirectory(atPath: p43SyncDir.path)
    check(corruptCoord.isMetadataCorrupt && !corruptCoord.config.bridgeEnabled &&
          corruptCoord.bridgeError != nil &&
          ledgerTimer.state.appliedRequestLedger["muse|keep-ledger"] != nil &&
          corruptSyncContents.isEmpty,
          "corrupt bridge-state.json pauses automation fail-closed without clearing FocusState ledger")

    // Enable bridge for real file-exchange tests
    let coord = BridgeCoordinator(timer: p43Timer, metadataURL: metaURL, testDirectoryOverrideURL: p43SyncDir)
    coord.configureDirectoryForTesting(p43SyncDir)
    coord.setBridgeEnabled(true, acknowledgeDisclosure: true)
    check(coord.config.bridgeEnabled, "Path A bridge enables cleanly after directory & disclosure confirmation")

    let inboxDir = p43SyncDir.appendingPathComponent("inbox", isDirectory: true)
    let outboxDir = p43SyncDir.appendingPathComponent("outbox", isDirectory: true)
    let exportsDir = p43SyncDir.appendingPathComponent("exports", isDirectory: true)
    let rejectedDir = p43SyncDir.appendingPathComponent("rejected", isDirectory: true)

    // Wire onStateCommitted -> refreshExportsIfEnabled
    p43Timer.onStateCommitted = { [weak coord] in coord?.refreshExportsIfEnabled() }

    // 3. End-to-end sync_tasks v1 -> confirm -> outbox receipt + 11-key summary + row-filtered 8-key tasks.json
    let bridgeNow = p43Timer.now
    let bridgeNowUTC = BridgeContract.formatISO8601UTC(bridgeNow)
    let syncV1Req = inboxDir.appendingPathComponent("01_sync_v1.req.json")
    try jsonBytes([
        "schema_version": 1,
        "source": "muse",
        "created_at": bridgeNowUTC,
        "idempotency_key": "e2e-sync-v1",
        "op": "sync_tasks",
        "scope": "daily_study_plan",
        "snapshot_version": 1,
        "is_complete_snapshot": true,
        "tasks": [
            ["external_id": "m-1", "title": "线性代数习题", "tags": ["数学"]],
            ["external_id": "m-2", "title": "页表实验", "tags": ["OS"]]
        ]
    ]).write(to: syncV1Req)
    coord.scanInbox(now: bridgeNow)
    check(coord.pendingProposals.count == 1 && !FileManager.default.fileExists(atPath: outboxDir.path + "/muse-e2e-sync-v1"),
          "sync_tasks queues for preview without prematurely confirming")
    let v1Outcome = coord.confirmPendingItem(id: coord.pendingProposals[0].id, now: bridgeNow)
    if case let .applied(receipt) = v1Outcome {
        check(receipt.status == "applied" && !FileManager.default.fileExists(atPath: syncV1Req.path),
              "confirmPendingItem applies atomically and removes processed inbox request")
    } else { fatalError("sync_tasks v1 confirm must return .applied") }

    // Mark authorized Muse task m-1 completed so summary & tasks reflect 1 authorized completion (not pure local one)
    let m1ID = p43Timer.state.todos.first { $0.externalID == "m-1" }!.id
    p43Timer.toggleTodo(id: m1ID)

    let summaryData = try Data(contentsOf: exportsDir.appendingPathComponent("summary.json"))
    let summaryJSON = try JSONSerialization.jsonObject(with: summaryData) as! [String: Any]
    let expectedSummaryKeys: Set<String> = [
        "schema_version", "exported_at", "freshness_hint", "day_key",
        "live_seconds", "confirmed_backfill_seconds", "has_estimated_entries",
        "by_category_seconds", "completed_tasks_count",
        "authorized_scope_tasks_count", "shared_reflections_count"
    ]
    check(Set(summaryJSON.keys) == expectedSummaryKeys &&
          (summaryJSON["completed_tasks_count"] as? Int) == 1 &&
          (summaryJSON["authorized_scope_tasks_count"] as? Int) == 2 &&
          summaryJSON["authorized_scope"] == nil &&
          summaryJSON["excluded_local_tasks_count"] == nil,
          "exports/summary.json emits EXACT 11 keys and excludes completed pure local tasks")

    let tasksData = try Data(contentsOf: exportsDir.appendingPathComponent("tasks.json"))
    let tasksJSON = try JSONSerialization.jsonObject(with: tasksData) as! [String: Any]
    let exportedRows = tasksJSON["tasks"] as! [[String: Any]]
    check(exportedRows.count == 2 &&
          !exportedRows.contains { ($0["title"] as? String) == "纯本地自建保密任务" } &&
          Set(exportedRows[0].keys) == ["id", "external_id", "scope", "title", "tags", "isCompleted", "completedDayKey", "isArchivedBySync"],
          "exports/tasks.json excludes pure local tasks and strictly obeys 8-key allowlist")

    // 4. sync_tasks v2 -> local rename drift -> previewStaleRefreshed -> confirm refreshed succeeds
    let syncV2Req = inboxDir.appendingPathComponent("02_sync_v2.req.json")
    try jsonBytes([
        "schema_version": 1,
        "source": "muse",
        "created_at": bridgeNowUTC,
        "idempotency_key": "e2e-sync-v2",
        "op": "sync_tasks",
        "scope": "daily_study_plan",
        "snapshot_version": 2,
        "is_complete_snapshot": true,
        "tasks": [
            ["external_id": "m-1", "title": "线性代数全套整理", "tags": ["数学"]]
        ]
    ]).write(to: syncV2Req)
    coord.scanInbox(now: bridgeNow)
    check(coord.pendingProposals.count == 1, "v2 queued for preview")
    let oldV2ProposalID = coord.pendingProposals[0].id
    p43Timer.renameTodo(id: m1ID, title: "用户刚刚手改标题")
    let staleOutcome = coord.confirmPendingItem(id: oldV2ProposalID, now: bridgeNow)
    check(staleOutcome == .previewStaleRefreshed &&
          coord.pendingProposals.count == 1 &&
          coord.pendingProposals[0].id != oldV2ProposalID &&
          coord.pendingProposals[0].staleRefreshNotice != nil,
          "local rename during open preview catches drift, issues fresh UUID, and refreshes diff without silent overwrite")
    let v2Confirm = coord.confirmPendingItem(id: coord.pendingProposals[0].id, now: bridgeNow)
    if case .applied = v2Confirm { checks += 1 } else { fatalError("confirming refreshed v2 proposal failed") }
    let m2AfterV2 = p43Timer.state.todos.first { $0.externalID == "m-2" }!
    check(m2AfterV2.isArchivedBySync && p43Timer.state.todos.contains { $0.id == localTodoID },
          "refreshed v2 archives removed Muse task while keeping local task untouched")

    // 5. Crash-replay: apply manual session -> delete outbox receipt & re-drop same req -> duplicate_ignored rebuilt, zero dup records
    let backfillReq = inboxDir.appendingPathComponent("03_backfill.req.json")
    let backfillBytes = try jsonBytes([
        "schema_version": 1,
        "source": "muse",
        "created_at": bridgeNowUTC,
        "idempotency_key": "e2e-backfill-01",
        "op": "propose_manual_session",
        "title": "图书馆补充复习",
        "occurred_day": FocusRecord.dayKey(for: bridgeNow),
        "time_zone": TimeZone.current.identifier,
        "recorded_minutes": 40,
        "is_estimated": true
    ])
    try backfillBytes.write(to: backfillReq)
    coord.scanInbox(now: bridgeNow)
    let recordsBeforeBackfill = p43Timer.state.records.count
    _ = coord.confirmPendingItem(id: coord.pendingProposals[0].id, now: bridgeNow)
    check(p43Timer.state.records.count == recordsBeforeBackfill + 1, "manual backfill proposal applied once")
    // Simulate crash by wiping outbox/ and re-dropping the identical inbox file
    for f in try FileManager.default.contentsOfDirectory(at: outboxDir, includingPropertiesForKeys: nil) {
        try FileManager.default.removeItem(at: f)
    }
    try backfillBytes.write(to: backfillReq)
    coord.scanInbox(now: bridgeNow)
    let rebuiltOutbox = try FileManager.default.contentsOfDirectory(at: outboxDir, includingPropertiesForKeys: nil)
    check(rebuiltOutbox.count == 1 && !FileManager.default.fileExists(atPath: backfillReq.path) &&
          p43Timer.state.records.count == recordsBeforeBackfill + 1,
          "crash replay rebuilds duplicate_ignored receipt inside outbox/ with zero duplicate records")

    // 6. Path-traversal idempotency_key cannot escape outbox/
    let traversalReq = inboxDir.appendingPathComponent("04_traversal.req.json")
    try jsonBytes([
        "schema_version": 1,
        "source": "muse",
        "created_at": bridgeNowUTC,
        "idempotency_key": "../../escape-secret",
        "op": "propose_reflection",
        "day_key": FocusRecord.dayKey(for: bridgeNow),
        "takeaway": "路径穿越防护"
    ]).write(to: traversalReq)
    coord.scanInbox(now: bridgeNow)
    _ = coord.confirmPendingItem(id: coord.pendingProposals[0].id, now: bridgeNow)
    let escapedURL = p43SyncDir.appendingPathComponent("escape-secret.receipt.json")
    let outboxFilesAfterTraversal = try FileManager.default.contentsOfDirectory(at: outboxDir, includingPropertiesForKeys: nil)
    check(!FileManager.default.fileExists(atPath: escapedURL.path) &&
          outboxFilesAfterTraversal.contains { $0.lastPathComponent.contains("escape-secret") },
          "path-traversal characters in idempotency_key are sanitized cleanly inside outbox/")

    // 7. Forbidden op & missing created_at -> rejected/; rejected proposal replay -> previously_rejected; reflection shareWithMuse=false default
    let forbidReq = inboxDir.appendingPathComponent("05_forbidden.req.json")
    try jsonBytes([
        "schema_version": 1, "source": "muse", "created_at": bridgeNowUTC,
        "idempotency_key": "forbid-start", "op": "start_timer"
    ]).write(to: forbidReq)
    let noDateReq = inboxDir.appendingPathComponent("06_nodate.req.json")
    try jsonBytes([
        "schema_version": 1, "source": "muse",
        "idempotency_key": "nodate-1", "op": "propose_reflection",
        "day_key": FocusRecord.dayKey(for: bridgeNow), "takeaway": "缺日期"
    ]).write(to: noDateReq)
    coord.scanInbox(now: bridgeNow)
    let rejectedList = try FileManager.default.contentsOfDirectory(at: rejectedDir, includingPropertiesForKeys: nil).map(\.lastPathComponent)
    check(rejectedList.contains("05_forbidden.req.json") && rejectedList.contains("06_nodate.req.json") &&
          coord.pendingProposals.isEmpty,
          "forbidden ops and missing created_at quarantine into rejected/ without entering preview queue")

    let rejRefReq = inboxDir.appendingPathComponent("07_reject_ref.req.json")
    let rejRefBytes = try jsonBytes([
        "schema_version": 1, "source": "muse", "created_at": bridgeNowUTC,
        "idempotency_key": "user-rej-ref-1", "op": "propose_reflection",
        "day_key": FocusRecord.dayKey(for: bridgeNow), "takeaway": "用户不想接受的总结"
    ])
    try rejRefBytes.write(to: rejRefReq)
    coord.scanInbox(now: bridgeNow)
    check(coord.rejectPendingItem(id: coord.pendingProposals[0].id, now: bridgeNow), "user rejection succeeds")
    try rejRefBytes.write(to: rejRefReq)
    coord.scanInbox(now: bridgeNow)
    check(coord.pendingProposals.isEmpty && !FileManager.default.fileExists(atPath: rejRefReq.path),
          "replaying previously rejected request never re-queues preview")

    let sharedRefData = try Data(contentsOf: exportsDir.appendingPathComponent("reflections_shared.json"))
    let sharedRefJSON = try JSONSerialization.jsonObject(with: sharedRefData) as! [String: Any]
    check((sharedRefJSON["reflections"] as! [[String: Any]]).isEmpty,
          "exports/reflections_shared.json stays empty while confirmed reflection has shareWithMuse=false")

    // 8. recent_sessions.json absent by default, created when opted in, deleted when turned back off
    let recentExportURL = exportsDir.appendingPathComponent("recent_sessions.json")
    check(!FileManager.default.fileExists(atPath: recentExportURL.path), "recent_sessions.json absent by default")
    coord.setExportRecentSessions(true)
    check(FileManager.default.fileExists(atPath: recentExportURL.path), "recent_sessions.json created when explicitly enabled")
    coord.setExportRecentSessions(false)
    check(!FileManager.default.fileExists(atPath: recentExportURL.path), "recent_sessions.json deleted when opted back out")

    // 8b. R1: Symlink, directory, FIFO (non-blocking), and >1 MB oversized files in inbox/ are safely quarantined to rejected/
    // WITHOUT dereferencing/reading contents, while valid siblings still queue cleanly.
    let symlinkReqURL = inboxDir.appendingPathComponent("08_symlink.req.json")
    try FileManager.default.createSymbolicLink(at: symlinkReqURL, withDestinationURL: p43Store.url)
    let dirReqURL = inboxDir.appendingPathComponent("08b_dir.req.json")
    try FileManager.default.createDirectory(at: dirReqURL, withIntermediateDirectories: true)
    let fifoReqURL = inboxDir.appendingPathComponent("08c_fifo.req.json")
    check(mkfifo(fifoReqURL.path, 0o600) == 0, "R1 mkfifo test fixture created")
    let oversizeReqURL = inboxDir.appendingPathComponent("09_oversize.req.json")
    let oversizeData = Data(repeating: 0x20, count: BridgeCoordinator.maxIncomingRequestBytes + 64)
    try oversizeData.write(to: oversizeReqURL)
    let validSiblingURL = inboxDir.appendingPathComponent("09b_sibling_valid.req.json")
    let symlinkTargetBefore = try Data(contentsOf: p43Store.url)
    try jsonBytes([
        "schema_version": 1, "source": "muse", "created_at": bridgeNowUTC,
        "idempotency_key": "sibling-valid-1", "op": "propose_reflection",
        "day_key": FocusRecord.dayKey(for: bridgeNow), "takeaway": "同目录合法请求仍可入队"
    ]).write(to: validSiblingURL)
    coord.scanInbox(now: bridgeNow)
    let rejectedAfterGuard = try FileManager.default.contentsOfDirectory(at: rejectedDir, includingPropertiesForKeys: nil).map(\.lastPathComponent)
    let symlinkTargetAfter = try Data(contentsOf: p43Store.url)
    check(rejectedAfterGuard.contains(where: { $0.hasPrefix("08_symlink") }) &&
          rejectedAfterGuard.contains(where: { $0.hasPrefix("08b_dir") }) &&
          rejectedAfterGuard.contains(where: { $0.hasPrefix("08c_fifo") }) &&
          rejectedAfterGuard.contains(where: { $0.hasPrefix("09_oversize") }) &&
          !FileManager.default.fileExists(atPath: symlinkReqURL.path) &&
          !FileManager.default.fileExists(atPath: dirReqURL.path) &&
          !FileManager.default.fileExists(atPath: fifoReqURL.path) &&
          !FileManager.default.fileExists(atPath: oversizeReqURL.path) &&
          symlinkTargetAfter == symlinkTargetBefore &&
          coord.quarantineError != nil &&
          coord.pendingProposals.count == 1 &&
          coord.pendingProposals[0].fileName == "09b_sibling_valid.req.json",
          "R1 inbox symlink/directory/FIFO/>1MB entries are safely quarantined into rejected/ without hanging/reading while valid sibling queues")
    if let sibID = coord.pendingProposals.first?.id {
        _ = coord.rejectPendingItem(id: sibID, now: bridgeNow)
    }

    // 9. stopAndClearLocalExports disables bridgeEnabled and prevents subsequent refresh recreation
    let stopCleanResult = coord.stopAndClearLocalExports()
    let exportsAfterClear = try FileManager.default.contentsOfDirectory(at: exportsDir, includingPropertiesForKeys: nil)
    coord.refreshExportsIfEnabled()
    let exportsAfterPostClearRefresh = try FileManager.default.contentsOfDirectory(at: exportsDir, includingPropertiesForKeys: nil)
    check(stopCleanResult.isFullyClean && !coord.config.bridgeEnabled &&
          exportsAfterClear.isEmpty && exportsAfterPostClearRefresh.isEmpty,
          "stopAndClearLocalExports deletes all owned exports cleanly and disables bridgeEnabled")

    // 10. loadFailed pauses inbox consumption cleanly without removing files
    let lockedSupport = scratch.appendingPathComponent("phase4-3-locked-support")
    try FileManager.default.createDirectory(at: lockedSupport, withIntermediateDirectories: true)
    let lockedSessionsURL = lockedSupport.appendingPathComponent("sessions.json")
    try Data("{bad-json".utf8).write(to: lockedSessionsURL)
    let lockedBridgeTimer = TBTimer(store: FocusStore(url: lockedSessionsURL))
    let lockedInbox = scratch.appendingPathComponent("phase4-3-locked-sync")
    let lockedInboxDir = lockedInbox.appendingPathComponent("inbox", isDirectory: true)
    try FileManager.default.createDirectory(at: lockedInboxDir, withIntermediateDirectories: true)
    let lockedReqURL = lockedInboxDir.appendingPathComponent("99_locked.req.json")
    try backfillBytes.write(to: lockedReqURL)
    let lockedMetaURL = scratch.appendingPathComponent("locked-bridge-state.json")
    let lockedCoord = BridgeCoordinator(timer: lockedBridgeTimer, metadataURL: lockedMetaURL, testDirectoryOverrideURL: lockedInbox)
    lockedCoord.configureDirectoryForTesting(lockedInbox)
    lockedCoord.setBridgeEnabled(true, acknowledgeDisclosure: true)
    lockedCoord.scanInbox(now: bridgeNow)
    check(lockedBridgeTimer.storageError != nil &&
          FileManager.default.fileExists(atPath: lockedReqURL.path) &&
          lockedCoord.pendingProposals.isEmpty,
          "storage loadFailed pauses inbox scanning and preserves request file untouched")

    // 11. R1 Role-directory symlink boundary + PREVIEW_STALE refresh symlink/oversize/swap guard
    do {
        let outsideTarget = scratch.appendingPathComponent("r1-outside-target")
        try FileManager.default.createDirectory(at: outsideTarget, withIntermediateDirectories: true)
        let outsideSentinel = outsideTarget.appendingPathComponent("summary.json")
        try Data("do-not-delete".utf8).write(to: outsideSentinel)

        let symSyncDir = scratch.appendingPathComponent("r1-symlink-sync")
        try FileManager.default.createDirectory(at: symSyncDir, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: symSyncDir.appendingPathComponent("exports"),
            withDestinationURL: outsideTarget
        )
        let r1Coord = BridgeCoordinator(
            timer: p43Timer,
            metadataURL: scratch.appendingPathComponent("r1-bridge-state.json"),
            testDirectoryOverrideURL: symSyncDir
        )
        r1Coord.configureDirectoryForTesting(symSyncDir)
        r1Coord.setBridgeEnabled(true, acknowledgeDisclosure: true)
        let outsideSentinelBytes = try Data(contentsOf: outsideSentinel)
        check(r1Coord.bridgeError != nil && outsideSentinelBytes == Data("do-not-delete".utf8),
              "R1 symlinked exports/ fails closed without overwriting symlink target")
        let symStop = r1Coord.stopAndClearLocalExports()
        check(!symStop.isFullyClean && symStop.directoryError != nil &&
              FileManager.default.fileExists(atPath: outsideSentinel.path) &&
              r1Coord.bridgeError != nil,
              "R1 stopAndClearLocalExports refuses symlinked exports/ and never deletes files in target")

        // Genuine PREVIEW_STALE refresh boundary: swap file AFTER .PREVIEW_STALE fires and BEFORE refresh read
        coord.setAuthorizedScopes(["daily_study_plan"])
        coord.setBridgeEnabled(true, acknowledgeDisclosure: true)

        func runStaleSwapBoundaryCase(key: String, swapAction: @escaping (URL) -> Void) throws -> (BridgeConfirmOutcome, URL) {
            let reqURL = inboxDir.appendingPathComponent("11_\(key).req.json")
            try jsonBytes([
                "schema_version": 1, "source": "muse", "created_at": bridgeNowUTC,
                "idempotency_key": key, "op": "upsert_task",
                "scope": "daily_study_plan", "external_id": "m-1",
                "title": "触发刷新边界-\(key)", "tags": ["数学"]
            ]).write(to: reqURL)
            coord.scanInbox(now: bridgeNow)
            check(coord.pendingProposals.count == 1, "R1 stale refresh case \(key) queued")
            let propID = coord.pendingProposals[0].id
            p43Timer.renameTodo(id: m1ID, title: "本地drift-\(key)")
            coord.onBeforeStaleRefreshForTesting = { swapAction(reqURL) }
            let outcome = coord.confirmPendingItem(id: propID, now: bridgeNow)
            coord.onBeforeStaleRefreshForTesting = nil
            return (outcome, reqURL)
        }

        // Case A: swapped to symlink right before PREVIEW_STALE refresh read
        let (staleSymOutcome, staleSymURL) = try runStaleSwapBoundaryCase(key: "r1-stale-symlink") { url in
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.createSymbolicLink(at: url, withDestinationURL: p43Store.url)
        }
        check(staleSymOutcome == .fileChanged &&
              coord.pendingProposals.isEmpty &&
              coord.scanError != nil &&
              FileManager.default.fileExists(atPath: staleSymURL.path),
              "R1 swapping to symlink during PREVIEW_STALE refresh aborts as .fileChanged without reading or deleting")
        try FileManager.default.removeItem(at: staleSymURL)

        // Case B: swapped to >1 MiB file right before PREVIEW_STALE refresh read
        let (staleBigOutcome, staleBigURL) = try runStaleSwapBoundaryCase(key: "r1-stale-oversize") { url in
            let big = Data(repeating: 0x20, count: BridgeCoordinator.maxIncomingRequestBytes + 128)
            try? big.write(to: url)
        }
        check(staleBigOutcome == .fileChanged &&
              coord.pendingProposals.isEmpty &&
              FileManager.default.fileExists(atPath: staleBigURL.path),
              "R1 swapping to >1MB file during PREVIEW_STALE refresh aborts as .fileChanged without reading")
        try FileManager.default.removeItem(at: staleBigURL)

        // Case C: swapped to newer valid file right before PREVIEW_STALE refresh read -> newer bytes preserved!
        let newerRefreshBytes = try jsonBytes([
            "schema_version": 1, "source": "muse", "created_at": bridgeNowUTC,
            "idempotency_key": "r1-stale-newer-v2", "op": "upsert_task",
            "scope": "daily_study_plan", "external_id": "m-1",
            "title": "更新版本不得被刷新误清", "tags": ["数学"]
        ])
        let (staleNewOutcome, staleNewURL) = try runStaleSwapBoundaryCase(key: "r1-stale-newer") { url in
            try? newerRefreshBytes.write(to: url)
        }
        let preservedNewerOnRefresh = try Data(contentsOf: staleNewURL)
        check(staleNewOutcome == .fileChanged &&
              coord.pendingProposals.isEmpty &&
              preservedNewerOnRefresh == newerRefreshBytes,
              "R1 swapping to newer request during PREVIEW_STALE refresh aborts cleanly and preserves newer file")
        try FileManager.default.removeItem(at: staleNewURL)
    }

    // 12. R2 Authorization invalidation + newer file preservation on confirm/reject
    do {
        coord.setAuthorizedScopes(["daily_study_plan"])
        coord.setBridgeEnabled(true, acknowledgeDisclosure: true)

        let r2Req = inboxDir.appendingPathComponent("12_r2_auth.req.json")
        let r2BytesV1 = try jsonBytes([
            "schema_version": 1, "source": "muse", "created_at": bridgeNowUTC,
            "idempotency_key": "r2-auth-1", "op": "propose_manual_session",
            "title": "权限撤销测试", "occurred_day": FocusRecord.dayKey(for: bridgeNow),
            "time_zone": TimeZone.current.identifier, "recorded_minutes": 15, "is_estimated": false,
            "scope": "daily_study_plan"
        ])
        try r2BytesV1.write(to: r2Req)
        coord.scanInbox(now: bridgeNow)
        check(coord.pendingProposals.count == 1, "R2 proposal queued")
        let revokedScopeID = coord.pendingProposals[0].id
        coord.setAuthorizedScopes(["other_scope"])
        check(coord.pendingProposals.isEmpty &&
              coord.confirmPendingItem(id: revokedScopeID, now: bridgeNow) == .missingItem,
              "R2 changing authorizedScopes invalidates pendingProposals")

        coord.setAuthorizedScopes(["daily_study_plan"])
        coord.scanInbox(now: bridgeNow)
        check(coord.pendingProposals.count == 1, "R2 proposal re-queued under restored scope")
        coord.setBridgeEnabled(false)
        check(coord.pendingProposals.isEmpty, "R2 disabling bridge invalidates pendingProposals")

        coord.setBridgeEnabled(true, acknowledgeDisclosure: true)
        check(coord.pendingProposals.count == 1, "R2 proposal queued before directory switch")
        let altSyncDir = scratch.appendingPathComponent("r2-alt-sync")
        try FileManager.default.createDirectory(at: altSyncDir, withIntermediateDirectories: true)
        coord.configureDirectoryForTesting(altSyncDir)
        check(coord.pendingProposals.isEmpty, "R2 switching sync directory invalidates pendingProposals")

        // Restore main sync dir and verify newer file preservation on confirm & reject
        coord.configureDirectoryForTesting(p43SyncDir)
        coord.setBridgeEnabled(true, acknowledgeDisclosure: true)
        coord.scanInbox(now: bridgeNow)
        check(coord.pendingProposals.count == 1, "R2 confirm file-change proposal queued")
        let v1ConfirmID = coord.pendingProposals[0].id
        let r2BytesV2 = try jsonBytes([
            "schema_version": 1, "source": "muse", "created_at": bridgeNowUTC,
            "idempotency_key": "r2-auth-2", "op": "propose_manual_session",
            "title": "磁盘已被写入的新版本", "occurred_day": FocusRecord.dayKey(for: bridgeNow),
            "time_zone": TimeZone.current.identifier, "recorded_minutes": 25, "is_estimated": false,
            "scope": "daily_study_plan"
        ])
        try r2BytesV2.write(to: r2Req)
        let recordsBeforeSwapConfirm = p43Timer.state.records.count
        let changedConfirm = coord.confirmPendingItem(id: v1ConfirmID, now: bridgeNow)
        let r2DiskBytesAfterConfirm = try Data(contentsOf: r2Req)
        check(changedConfirm == .fileChanged &&
              p43Timer.state.records.count == recordsBeforeSwapConfirm &&
              r2DiskBytesAfterConfirm == r2BytesV2,
              "R2 confirm detects file changed on disk, refuses old confirm, and preserves newer file")

        // Now scan v2, replace disk file with v3 BEFORE reject -> R2 MUST refuse stale reject with ZERO ledger write and ZERO receipt!
        coord.scanInbox(now: bridgeNow)
        check(coord.pendingProposals.count == 1, "R2 v2 queued before reject swap")
        let v2RejectID = coord.pendingProposals[0].id
        let r2BytesV3 = try jsonBytes([
            "schema_version": 1, "source": "muse", "created_at": bridgeNowUTC,
            "idempotency_key": "r2-auth-3", "op": "propose_reflection",
            "day_key": FocusRecord.dayKey(for: bridgeNow), "takeaway": "保留的最新文件"
        ])
        try r2BytesV3.write(to: r2Req)
        let outboxBeforeR2Reject = Set(try FileManager.default.contentsOfDirectory(at: outboxDir, includingPropertiesForKeys: nil).map(\.lastPathComponent))
        let rejectPreservedOK = coord.rejectPendingItem(id: v2RejectID, now: bridgeNow)
        let r2DiskBytesAfterReject = try Data(contentsOf: r2Req)
        let outboxAfterR2Reject = Set(try FileManager.default.contentsOfDirectory(at: outboxDir, includingPropertiesForKeys: nil).map(\.lastPathComponent))
        check(!rejectPreservedOK &&
              p43Timer.state.appliedRequestLedger["muse|r2-auth-2"] == nil &&
              outboxAfterR2Reject == outboxBeforeR2Reject &&
              coord.pendingProposals.isEmpty &&
              r2DiskBytesAfterReject == r2BytesV3,
              "R2 stale reject refuses without writing ledger or outbox receipt and preserves newer v3 file on disk")
        coord.scanInbox(now: bridgeNow)
        guard let expiringID = coord.pendingProposals.first?.id else { fatalError("v3 should queue before aging") }
        let lastValid = bridgeNow.addingTimeInterval(BridgeContract.acceptanceWindowSeconds)
        let expiredReject = coord.rejectPendingItem(id: expiringID, now: lastValid.addingTimeInterval(1))
        let diskAfterExpiry = try Data(contentsOf: r2Req)
        let receiptsAfterExpiry = Set(try FileManager.default.contentsOfDirectory(
            at: outboxDir, includingPropertiesForKeys: nil).map(\.lastPathComponent))
        check(!expiredReject &&
              p43Timer.state.appliedRequestLedger["muse|r2-auth-3"] == nil &&
              receiptsAfterExpiry == outboxBeforeR2Reject &&
              diskAfterExpiry == r2BytesV3,
              "R2 aged preview leaves ledger, receipts and inbox unchanged")

        // Simulate a stopped process with an ordinary request in the private claims directory.
        // Startup scan should resume it once, then rejection should finish the requeued work.
        let claimDirectory = r2Req.deletingLastPathComponent().appendingPathComponent(".tomatobar-claims")
        let interruptedClaim = claimDirectory.appendingPathComponent("\(UUID().uuidString).req.json")
        try FileManager.default.moveItem(at: r2Req, to: interruptedClaim)
        coord.scanInbox(now: bridgeNow)
        check(coord.pendingProposals.count == 1 &&
              !FileManager.default.fileExists(atPath: interruptedClaim.path),
              "R1 startup scan requeues an interrupted claim without losing the request")

        // Verify genuine unmodified reject on v3 still works
        coord.scanInbox(now: bridgeNow)
        if let v3ID = coord.pendingProposals.first?.id {
            check(coord.rejectPendingItem(id: v3ID, now: bridgeNow), "R2 unmodified rejectPendingItem succeeds cleanly")
        } else { fatalError("v3 should queue after stale v2 aborted") }
    }

    // 13. R4 Exact owned export file cleanup + independent recent_sessions removal + residual reporting
    do {
        coord.setExportRecentSessions(true)
        let userFile = exportsDir.appendingPathComponent("user_notes.json")
        try Data("{\"keep\":true}".utf8).write(to: userFile)

        // (a) Read-only exports/ prevents recent_sessions.json deletion -> independent error names recent_sessions.json & 残留
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: exportsDir.path)
        coord.setExportRecentSessions(false)
        let deleteFailError = coord.exportError
        let recentStillPresent = FileManager.default.fileExists(atPath: recentExportURL.path)
        let partialStop = coord.stopAndClearLocalExports()
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exportsDir.path)
        check(recentStillPresent &&
              deleteFailError?.contains("recent_sessions.json") == true &&
              deleteFailError?.contains("残留") == true &&
              !partialStop.isFullyClean &&
              partialStop.failedFiles.contains("recent_sessions.json") &&
              coord.stopClearError != nil &&
              coord.statusNotice == nil &&
              FileManager.default.fileExists(atPath: userFile.path),
              "R4 unwritable exports/ reports recent_sessions.json residual error cleanly and leaves user_notes.json untouched")

        // (b) Even when another export (summary.json) is obstructed by a directory, setExportRecentSessions(false) STILL deletes recent_sessions.json independently
        coord.setBridgeEnabled(true, acknowledgeDisclosure: true)
        coord.setExportRecentSessions(true)
        check(FileManager.default.fileExists(atPath: recentExportURL.path), "recent_sessions.json re-created")
        let summaryURL = exportsDir.appendingPathComponent("summary.json")
        try FileManager.default.removeItem(at: summaryURL)
        try FileManager.default.createDirectory(at: summaryURL, withIntermediateDirectories: true)
        coord.setExportRecentSessions(false)
        check(!FileManager.default.fileExists(atPath: recentExportURL.path) &&
              coord.exportError != nil,
              "R4 setExportRecentSessions(false) deletes recent_sessions.json independently even when summary.json refresh is obstructed")
        try FileManager.default.removeItem(at: summaryURL)

        // (c) Writable exports/ with user_notes.json + read-only metadata dir
        coord.refreshExports(now: bridgeNow)
        let metaParent = metaURL.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: metaParent.path)
        let metaFailStop = coord.stopAndClearLocalExports()
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: metaParent.path)
        check(!metaFailStop.persistedDisabled &&
              !metaFailStop.isFullyClean &&
              coord.stopClearError != nil &&
              coord.statusNotice == nil &&
              FileManager.default.fileExists(atPath: userFile.path) &&
              !FileManager.default.fileExists(atPath: summaryURL.path),
              "R4 metadata save failure reports persistedDisabled=false cleanly while deleting ONLY owned exports")
        try? FileManager.default.removeItem(at: userFile)
    }

    // 14. R5 Channel separation, receipt JSON content verification & quarantine sidecar honesty
    do {
        let r5MetaURL = scratch.appendingPathComponent("r5-bridge-state.json")
        let r5Coord = BridgeCoordinator(timer: p43Timer, metadataURL: r5MetaURL, testDirectoryOverrideURL: p43SyncDir)
        r5Coord.configureDirectoryForTesting(p43SyncDir)
        r5Coord.setBridgeEnabled(true, acknowledgeDisclosure: true)

        // (a) Confirm while outbox/ is read-only -> master commits once, receiptError survives unrelated refreshExports(), inbox kept
        let r5ConfirmReq = inboxDir.appendingPathComponent("14_r5_confirm.req.json")
        try jsonBytes([
            "schema_version": 1, "source": "muse", "created_at": bridgeNowUTC,
            "idempotency_key": "r5-confirm-retry", "op": "propose_manual_session",
            "title": "回执失败重试测试", "occurred_day": FocusRecord.dayKey(for: bridgeNow),
            "time_zone": TimeZone.current.identifier, "recorded_minutes": 18, "is_estimated": false
        ]).write(to: r5ConfirmReq)
        r5Coord.scanInbox(now: bridgeNow)
        let confirmID = r5Coord.pendingProposals[0].id
        let recsBeforeR5 = p43Timer.state.records.count

        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: outboxDir.path)
        let r5Outcome = r5Coord.confirmPendingItem(id: confirmID, now: bridgeNow)
        let errAfterConfirmFail = r5Coord.receiptError
        r5Coord.refreshExports(now: bridgeNow)
        let receiptErrAfterUnrelatedExport = r5Coord.receiptError
        r5Coord.scanInbox(now: bridgeNow)
        let errAfterRoRescan = r5Coord.receiptError
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: outboxDir.path)

        if case .applied = r5Outcome {
            check(p43Timer.state.records.count == recsBeforeR5 + 1 &&
                  errAfterConfirmFail != nil &&
                  receiptErrAfterUnrelatedExport != nil &&
                  errAfterRoRescan != nil &&
                  FileManager.default.fileExists(atPath: r5ConfirmReq.path),
                  "R5 outbox write failure keeps receiptError intact across unrelated export refresh and retains inbox file")
        } else { fatalError("R5 confirm should commit master store once") }

        r5Coord.scanInbox(now: bridgeNow)
        let r5OutboxFiles = try FileManager.default.contentsOfDirectory(at: outboxDir, includingPropertiesForKeys: nil)
        let confirmReceiptURL = r5OutboxFiles.first { $0.lastPathComponent.contains("r5-confirm-retry") }
        let decodedConfirmReceipt = try confirmReceiptURL.map {
            try JSONDecoder().decode(BridgeReceipt.self, from: Data(contentsOf: $0))
        }
        check(!FileManager.default.fileExists(atPath: r5ConfirmReq.path) &&
              p43Timer.state.records.count == recsBeforeR5 + 1 &&
              r5Coord.receiptError == nil &&
              decodedConfirmReceipt?.request_idempotency_key == "r5-confirm-retry" &&
              decodedConfirmReceipt?.source == "muse" &&
              decodedConfirmReceipt?.op == "propose_manual_session" &&
              decodedConfirmReceipt?.status == "duplicate_ignored" &&
              decodedConfirmReceipt?.local_payload_sha256 != nil,
              "R5 retry lands decoded BridgeReceipt JSON (duplicate_ignored) in outbox/ with zero duplicate records")

        // (b) Reject while outbox/ is read-only -> ledger records rejection, inbox kept, writable rescan lands previously_rejected receipt JSON
        let r5RejectReq = inboxDir.appendingPathComponent("14_r5_reject.req.json")
        try jsonBytes([
            "schema_version": 1, "source": "muse", "created_at": bridgeNowUTC,
            "idempotency_key": "r5-reject-retry", "op": "propose_reflection",
            "day_key": FocusRecord.dayKey(for: bridgeNow), "takeaway": "拒绝回执重试"
        ]).write(to: r5RejectReq)
        r5Coord.scanInbox(now: bridgeNow)
        let rejectID = r5Coord.pendingProposals[0].id
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: outboxDir.path)
        let rejectedOK = r5Coord.rejectPendingItem(id: rejectID, now: bridgeNow)
        let errAfterRejectFail = r5Coord.receiptError
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: outboxDir.path)
        check(rejectedOK && errAfterRejectFail != nil &&
              FileManager.default.fileExists(atPath: r5RejectReq.path) &&
              r5Coord.pendingProposals.isEmpty,
              "R5 reject while outbox/ read-only sets receiptError and retains inbox file")

        r5Coord.scanInbox(now: bridgeNow)
        let r5OutboxFiles2 = try FileManager.default.contentsOfDirectory(at: outboxDir, includingPropertiesForKeys: nil)
        let rejectReceiptURL = r5OutboxFiles2.first { $0.lastPathComponent.contains("r5-reject-retry") }
        let decodedRejectReceipt = try rejectReceiptURL.map {
            try JSONDecoder().decode(BridgeReceipt.self, from: Data(contentsOf: $0))
        }
        check(!FileManager.default.fileExists(atPath: r5RejectReq.path) &&
              r5Coord.receiptError == nil &&
              decodedRejectReceipt?.request_idempotency_key == "r5-reject-retry" &&
              decodedRejectReceipt?.status == "previously_rejected",
              "R5 writable retry lands decoded BridgeReceipt JSON (previously_rejected) and quarantines inbox file")

        // (c) Quarantine sidecar write failure reports move accurately without falsely claiming original stayed in inbox/
        let sidecarObstructionDir = rejectedDir.appendingPathComponent("14_r5_sidecar.req.json.error.json")
        try FileManager.default.createDirectory(at: sidecarObstructionDir, withIntermediateDirectories: true)
        let sidecarReqURL = inboxDir.appendingPathComponent("14_r5_sidecar.req.json")
        try jsonBytes([
            "schema_version": 1, "source": "muse", "created_at": bridgeNowUTC,
            "idempotency_key": "r5-sidecar-honesty", "op": "start_timer"
        ]).write(to: sidecarReqURL)
        r5Coord.scanInbox(now: bridgeNow)
        check(!FileManager.default.fileExists(atPath: sidecarReqURL.path) &&
              FileManager.default.fileExists(atPath: rejectedDir.appendingPathComponent("14_r5_sidecar.req.json").path) &&
              r5Coord.quarantineError?.contains("未留在 inbox/") == true &&
              r5Coord.receiptError == nil,
              "R5 quarantine sidecar failure accurately reports file moved to rejected/ instead of falsely claiming it stayed in inbox/")
        try? FileManager.default.removeItem(at: sidecarObstructionDir)
    }

    // 15. The final acceptance check protects the same delivery invariants as the UI precheck.
    do {
        func checkConfirmationBoundary(validAtCommit: Bool) throws {
            let label = validAtCommit ? "valid" : "expired"
            let root = scratch.appendingPathComponent("confirm-acceptance-\(label)")
            let sync = root.appendingPathComponent("sync")
            try FileManager.default.createDirectory(at: sync, withIntermediateDirectories: true)
            let storeURL = root.appendingPathComponent("sessions.json")
            let timer = TBTimer(store: FocusStore(url: storeURL))
            timer.addTodo("Synthetic baseline task", tags: [])
            let created = Date(timeIntervalSince1970: 1_800_000_000)
            let edge = created.addingTimeInterval(BridgeContract.acceptanceWindowSeconds)
            let coordinator = BridgeCoordinator(
                timer: timer,
                metadataURL: root.appendingPathComponent("bridge-state.json"),
                testDirectoryOverrideURL: sync,
                confirmationClock: { edge.addingTimeInterval(validAtCommit ? 0 : 1) }
            )
            coordinator.configureDirectoryForTesting(sync)
            coordinator.setBridgeEnabled(true, acknowledgeDisclosure: true)
            let inbox = sync.appendingPathComponent("inbox")
            let outbox = sync.appendingPathComponent("outbox")
            let rejected = sync.appendingPathComponent("rejected")
            let req = inbox.appendingPathComponent("confirmation-boundary.req.json")
            let key = "confirm-acceptance-\(label)"
            let bytes = try jsonBytes([
                "schema_version": 1, "source": "muse",
                "created_at": BridgeContract.formatISO8601UTC(created),
                "idempotency_key": key, "op": "upsert_task",
                "scope": "daily_study_plan", "external_id": key,
                "title": "Synthetic boundary task"
            ])
            try bytes.write(to: req)
            coordinator.scanInbox(now: edge.addingTimeInterval(-1))
            guard let proposal = coordinator.pendingProposals.first else {
                fatalError("boundary fixture must open a valid preview")
            }
            let before = try Data(contentsOf: storeURL)
            let revision = timer.state.localStateRevision
            let result = coordinator.confirmPendingItem(id: proposal.id, now: edge.addingTimeInterval(-1))
            let receipts = try FileManager.default.contentsOfDirectory(at: outbox, includingPropertiesForKeys: nil)
            let rejectedCount = try FileManager.default.contentsOfDirectory(atPath: rejected.path).count
            if validAtCommit {
                guard case let .applied(receipt) = result, receipts.count == 1 else {
                    fatalError("valid confirmation must apply and issue exactly one receipt")
                }
                let written = try JSONDecoder().decode(BridgeReceipt.self, from: Data(contentsOf: receipts[0]))
                check(written.status == "applied" && written.target_id == receipt.target_id &&
                      written.request_idempotency_key == key &&
                      timer.state.todos.filter { $0.externalID == key }.count == 1 &&
                      !FileManager.default.fileExists(atPath: req.path) && rejectedCount == 0,
                      "valid confirmation adds one task and publishes exactly one success receipt")
            } else {
                let after = try Data(contentsOf: storeURL)
                let retained = try Data(contentsOf: req)
                check(result == .rejected(.EXPIRED_REQUEST) && coordinator.pendingProposals.isEmpty &&
                      coordinator.scanError?.contains("有效时间") == true &&
                      timer.state.localStateRevision == revision && after == before &&
                      retained == bytes && receipts.isEmpty && rejectedCount == 0,
                      "expired confirmation only closes the preview, with no business or file side effects")
            }
        }
        try checkConfirmationBoundary(validAtCommit: false)
        try checkConfirmationBoundary(validAtCommit: true)
    }


    // 16. Manual transport is independent of Muse directory and explicit confirmation gates persistence.
    do {
        let root = scratch.appendingPathComponent("manual-assistant")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let storeURL = root.appendingPathComponent("sessions.json")
        let timer = TBTimer(store: FocusStore(url: storeURL))
        let review = ManualBridgeReview(timer: timer)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func envelope(_ source: String) throws -> String {
            String(decoding: try jsonBytes([
                "schema_version": 1, "source": source, "created_at": BridgeContract.formatISO8601UTC(now),
                "idempotency_key": "sample-manual", "op": "upsert_task", "scope": "daily_study_plan",
                "external_id": "sample-manual", "title": "Synthetic assistant task"
            ]), as: UTF8.self)
        }
        review.draft = try envelope("chatgpt")
        review.preview(at: now)
        guard let first = review.pending else { fatalError("manual transport should stage a preview") }
        check(timer.state.todos.isEmpty && !FileManager.default.fileExists(atPath: storeURL.path),
              "manual stage neither modifies business state nor writes disk")
        review.selectProvider(.gemini)
        review.confirm(id: first.id, clock: { now })
        check(timer.state.todos.isEmpty && review.pending == nil && review.draft.isEmpty,
              "changing the selected provider invalidates the old preview")
        review.draft = try envelope("gemini")
        review.preview(at: now)
        guard let second = review.pending else { fatalError("matching Gemini proposal should stage") }
        review.draft.append(" ")
        review.confirm(id: second.id, clock: { now })
        check(timer.state.todos.isEmpty && review.pending == nil,
              "editing the draft after preview requires a new confirmation")
        review.preview(at: now)
        guard let current = review.pending else { fatalError("fresh preview should stage") }
        review.confirm(id: current.id, clock: { now })
        check(timer.state.todos.count == 1 && timer.state.todos.first?.source == .gemini &&
              FileManager.default.fileExists(atPath: storeURL.path) &&
              review.receipt?.status == "applied" && review.tasksExport()?.tasks.count == 1,
              "explicit confirmation commits one row through the normal isolated store")
        let fields = try JSONSerialization.jsonObject(with: JSONEncoder().encode(review.receipt!)) as! [String: Any]
        check(fields["target_id"] == nil && fields["local_payload_sha256"] == nil,
              "manual receipt does not describe internal rows or local fingerprints")
    }


    // 17. A manually addressed provider cannot produce delivery artifacts in the Muse folder.
    do {
        let root = scratch.appendingPathComponent("manual-wrong-lane")
        let sync = root.appendingPathComponent("muse-sync")
        try FileManager.default.createDirectory(at: sync, withIntermediateDirectories: true)
        let timer = TBTimer(store: FocusStore(url: root.appendingPathComponent("sessions.json")))
        let coordinator = BridgeCoordinator(
            timer: timer, metadataURL: root.appendingPathComponent("bridge-state.json"),
            testDirectoryOverrideURL: sync
        )
        coordinator.configureDirectoryForTesting(sync)
        coordinator.setBridgeEnabled(true, acknowledgeDisclosure: true)
        let sampleURL = sync.appendingPathComponent("inbox/wrong-lane.req.json")
        let sample = try jsonBytes([
            "schema_version": 1, "source": "chatgpt", "created_at": BridgeContract.formatISO8601UTC(now),
            "idempotency_key": "sample-foreign-key", "op": "upsert_task", "scope": "daily_study_plan",
            "external_id": "sample-foreign-task", "title": "Synthetic foreign task"
        ])
        try sample.write(to: sampleURL)
        coordinator.scanInbox(now: now)
        let original = try Data(contentsOf: sampleURL)
        let outbox = try FileManager.default.contentsOfDirectory(atPath: sync.appendingPathComponent("outbox").path)
        let rejected = try FileManager.default.contentsOfDirectory(atPath: sync.appendingPathComponent("rejected").path)
        check(original == sample && outbox.isEmpty && rejected.isEmpty &&
              coordinator.pendingProposals.isEmpty && timer.state.appliedRequestLedger.isEmpty &&
              coordinator.scanError?.contains("其他来源") == true,
              "wrong-lane proposal creates no Muse receipt, quarantine file, sidecar or ledger entry")
    }

}

// Direct focus control: exercise the authenticated local App entry and the real TBTimer
// against synthetic stores only. The native clock is never changed for these checks.
do {
    let base = Date()
    let directoryURL = scratch.appendingPathComponent("TomatoBar-ChatGPT-Focus", isDirectory: true)
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: false,
                                            attributes: [.posixPermissions: 0o700])
    let focusStore = FocusStore(url: scratch.appendingPathComponent("chatgpt-live/sessions.json"))
    var focusClock: TBTimer.ClockSample = (base, 0)
    let localTimer = TBTimer(store: focusStore, clock: { focusClock })
    localTimer.addTodo("Synthetic current task", tags: ["Private local tag"])
    let todo = localTimer.state.todos.first!
    localTimer.selectCurrentTodo(todo.id)
    let bridge = ChatGPTFocusBridge(timer: localTimer)
    check(!bridge.enabled && localTimer.state.phase == .idle, "ChatGPT focus starts disabled")

    bridge.activate(directoryURL, at: base, requireSecurityScope: false, schedulePolling: false)
    guard let folder = ChatGPTFocusDirectory(directoryURL),
          let pairing = folder.read(ChatGPTFocusWire.pairingFile) else {
        fatalError("isolated private focus pairing must be available")
    }
    let pair = try JSONDecoder().decode(ChatGPTFocusWire.Pairing.self, from: pairing)
    let key = SymmetricKey(data: pair.key)
    check(bridge.enabled && pair.key.count == 32, "focus pairing uses a per-lease key")

    func packet(_ id: UUID, _ op: String, minutes: Int? = nil, label: String? = nil,
                round: UUID? = nil, note: String? = nil, issued: Date = base) throws -> Data {
        let request = ChatGPTFocusWire.Request(
            version: ChatGPTFocusWire.version, request_id: id.uuidString.lowercased(),
            issued_at: ChatGPTFocusWire.epoch(issued), op: op, minutes: minutes, label: label,
            round_id: round?.uuidString.lowercased(), note: note
        )
        return try ChatGPTFocusWire.pack(request, for: .request, key: key)
    }
    var lastResponse = Data()
    func deliver(_ id: UUID, _ request: Data, at when: Date = base) throws -> ChatGPTFocusWire.Receipt? {
        let stem = id.uuidString.lowercased()
        let receiptName = "receipt-\(stem).json"
        check(folder.publish(request, as: "request-\(stem).json"), "write synthetic focus request")
        bridge.poll(at: when)
        guard let result = folder.read(receiptName) else { return nil }
        folder.remove(receiptName)
        lastResponse = result
        guard let body = ChatGPTFocusWire.unpack(result, for: .response, key: key) else {
            fatalError("focus receipt must authenticate")
        }
        return try JSONDecoder().decode(ChatGPTFocusWire.Receipt.self, from: body)
    }

    // Simulate a second native instance committing through a separate store object.
    let nativePeer = TBTimer(store: FocusStore(url: focusStore.url))
    nativePeer.addTodo("Synthetic native edit")
    let peerTodo = nativePeer.state.todos.last!
    let nativeBytes = try Data(contentsOf: focusStore.url)
    let conflictedID = UUID()
    let conflictedStart = try packet(conflictedID, "start_focus", minutes: 1, label: "Stale synthetic start")
    let refusedStart = try deliver(conflictedID, conflictedStart)
    let afterRefusal = try Data(contentsOf: focusStore.url)
    check(refusedStart?.status == .storageUnavailable && afterRefusal == nativeBytes &&
          localTimer.state.phase == .idle && !localTimer.hasUnsavedChanges &&
          localTimer.storageRetryTitle == "重新读取",
          "stale signed start cannot overwrite the native edit or create a dirty countdown")
    localTimer.retryStorage()
    check(localTimer.storageError == nil && localTimer.state.todos.contains(where: { $0.id == peerTodo.id }),
          "clean conflict reloads the current native snapshot")
    let repeatedRefusal = try deliver(conflictedID, conflictedStart)
    let afterRefusedRetry = try Data(contentsOf: focusStore.url)
    check(repeatedRefusal?.status == .storageUnavailable && afterRefusedRetry == nativeBytes &&
          localTimer.state.phase == .idle,
          "same signed request ID returns its original refusal, without starting or rewriting")

    let id = UUID()
    let start = try packet(id, "start_focus", minutes: 1, label: todo.title)
    let started = try deliver(id, start)
    let onDisk = try focusStore.load()
    check(started?.status == .started && started?.remaining_seconds == 60 &&
          onDisk.phase == .work && onDisk.activeAssistantFocusID == id &&
          onDisk.activeTodoID == nil && onDisk.currentTodoID == todo.id &&
          onDisk.todos.contains(where: { $0.id == peerTodo.id }) &&
          onDisk.planned == 60 && onDisk.activeTags.isEmpty && onDisk.timingMode == .fixed,
          "fresh signed start uses the current native snapshot without attaching or modifying tasks")

    let activeBytes = try Data(contentsOf: focusStore.url)
    nativePeer.pauseForLifecycle()
    let afterStaleIdlePause = try Data(contentsOf: focusStore.url)
    check(nativePeer.state.phase == .idle && nativePeer.storageError == nil &&
          activeBytes == afterStaleIdlePause,
          "stale idle instance lifecycle pause neither writes over signed start nor invents a storage error")

    let replay = try deliver(id, start)
    check(replay?.status == .started && localTimer.state.activeAssistantFocusID == id &&
          localTimer.state.startedAt == onDisk.startedAt,
          "duplicate delivery returns the same receipt without restarting")

    let second = UUID()
    let busy = try deliver(second, packet(second, "start_focus", minutes: 1, label: "Second task"))
    check(busy?.status == .busy && busy?.round_id == nil && busy?.remaining_seconds == nil,
          "busy current session is preserved and not disclosed in rejection")
    let query = UUID()
    let active = try deliver(query, packet(query, "focus_status", round: id))
    check(active?.status == .running && active?.round_id == id.uuidString.lowercased(),
          "focus status reads the authorized round")

    let premature = UUID()
    let refused = try deliver(premature, packet(premature, "record_progress", round: id, note: "Synthetic note"))
    check(refused?.status == .notCompleted && localTimer.state.reflections.isEmpty,
          "progress is not recorded before the actual countdown completes")

    localTimer.pause()
    let pausedID = UUID()
    let paused = try deliver(pausedID, packet(pausedID, "focus_status", round: id))
    check(paused?.status == .paused, "status follows the real user-paused timer")
    localTimer.cancel()
    let cancelled = UUID()
    let absent = try deliver(cancelled, packet(cancelled, "focus_status", round: id))
    check(absent?.status == .outcomeUnavailable && localTimer.state.records.isEmpty &&
          localTimer.state.todos.first?.isCompleted == false,
          "cancel leaves no progress or completion to invent")

    // Query arrives before the clock-change notification. Use the existing private
    // pairing and real signed response, keeping the lease clock independent.
    let longID = UUID()
    let longStart = try deliver(longID, packet(longID, "start_focus", minutes: 120, label: "QA max"))
    check(longStart?.remaining_seconds == 7200, "maximum duration fits the signed wire")
    focusClock.wall.addTimeInterval(-300)
    let queryID = UUID()
    let statusPacket = try packet(queryID, "focus_status", round: longID)
    let frozen = try deliver(queryID, statusPacket)
    check(frozen?.status == .paused && frozen?.remaining_seconds == 7200 &&
          localTimer.timeLeft == "120:00" && localTimer.state.records.isEmpty, "signed query detects rollback first")
    let frozenReplay = try deliver(queryID, statusPacket)
    check(frozenReplay?.status == .paused && frozenReplay?.remaining_seconds == 7200,
          "replay returns the same frozen receipt")
    let freshID = UUID()
    let frozenAgain = try deliver(freshID, packet(freshID, "focus_status", round: longID))
    check(frozenAgain?.status == .paused && frozenAgain?.remaining_seconds == 7200 &&
          !localTimer.isTickerRunning, "new status requests never resume")
    let parser = Process()
    parser.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    parser.arguments = ["-B", "Tests/MCPReview/check_clock_receipt.py",
                        freshID.uuidString.lowercased(), longID.uuidString.lowercased()]
    let input = Pipe()
    parser.standardInput = input
    try parser.run()
    input.fileHandleForWriting.write(try JSONEncoder().encode([pair.key, lastResponse]))
    input.fileHandleForWriting.closeFile()
    parser.waitUntilExit()
    check(parser.terminationStatus == 0, "Python validates Swift response, rejects tampering and overflow")
    localTimer.togglePause()
    focusClock.uptime += 7200
    focusClock.wall.addTimeInterval(7200)
    localTimer.systemClockDidChange()
    check(localTimer.assistantFocusStatus(id: longID).0 == .completed && localTimer.state.records.count == 1 &&
          localTimer.state.records.first?.seconds == 7200, "maximum countdown completes once after explicit resume")
    localTimer.stop()

    let delayed = UUID()
    let expired = try deliver(delayed, packet(delayed, "start_focus", minutes: 1, label: "Expired",
                                              issued: base.addingTimeInterval(-20)))
    check(expired?.status == .expired && localTimer.state.phase == .idle,
          "stale delivery cannot wake an idle timer")
    let tooLong = UUID()
    let invalid = try deliver(tooLong, packet(tooLong, "start_focus", minutes: 121, label: "Too long"))
    check(invalid?.status == .invalid && localTimer.state.phase == .idle, "focus duration is bounded")

    bridge.poll(at: base.addingTimeInterval(20))
    let reused = try deliver(id, packet(id, "start_focus", minutes: 1, label: todo.title,
                                       issued: base.addingTimeInterval(20)), at: base.addingTimeInterval(20))
    check(reused?.status == .invalid && localTimer.state.phase == .idle,
          "previous request identifiers cannot start a second round in the same lease")

    let continuing = UUID()
    let next = try deliver(continuing, packet(continuing, "start_focus", minutes: 1, label: "Continues locally"))
    check(next?.status == .started, "fresh explicit request starts an idle timer")
    bridge.disable()
    check(!bridge.enabled && folder.read(ChatGPTFocusWire.pairingFile) == nil &&
          localTimer.state.phase == .work && localTimer.state.activeAssistantFocusID == continuing,
          "revocation removes capability without stopping an existing round")
    let disabledID = UUID()
    let disabled = try deliver(disabledID, packet(disabledID, "focus_status", round: continuing))
    check(disabled == nil, "revoked bridge does not acknowledge old-channel requests")
    localTimer.cancel()
}

do {
    let store = FocusStore(url: scratch.appendingPathComponent("chatgpt-finished/sessions.json"))
    var seed = FocusState()
    let focusID = UUID()
    seed.startWork(name: "Synthetic private focus", seconds: 60, tags: [],
                   assistantFocusID: focusID, at: now)
    seed.tick(at: now.addingTimeInterval(60))
    try store.save(seed)
    let completed = TBTimer(store: store)
    check(completed.assistantFocusStatus(id: focusID).0 == .completed &&
          completed.state.records.first?.seconds == 60 &&
          completed.state.records.first?.excludeFromMuseExport == true &&
          completed.state.reflections.isEmpty,
          "normal Timer state completion saves private countdown, no invented progress")
    check(completed.recordAssistantProgress(id: focusID, note: "Synthetic stated progress") == .recorded,
          "a completed round can accept one stated progress note")
    let disk = try store.load()
    check(disk.reflections.count == 1 && disk.reflections.first?.source == .chatgpt &&
          disk.reflections.first?.recordID == focusID && disk.reflections.first?.shareWithMuse == false &&
          completed.recordAssistantProgress(id: focusID, note: "Another") == .alreadyRecorded,
          "progress is local, associated with this record and not duplicated")
    let muse = BridgeContract.buildRecentSessionsExport(state: disk, referenceDate: now,
        authorizedScopes: ["daily_study_plan"], exportedAt: now)
    check(muse.sessions.isEmpty, "ChatGPT-started completed countdown is not part of Muse exports")
    check(completed.deleteRecord(id: focusID) == nil &&
          completed.assistantFocusStatus(id: focusID).0 == .outcomeUnavailable,
          "deleted progress history does not become a claim the countdown failed")
}

// A running native instance may have a completion that another instance has not seen.
// Preserve the completion separately; never save its stale history over the primary.
do {
    let recoveryDirectory = scratch.appendingPathComponent("native-writer-conflict", isDirectory: true)
    let url = recoveryDirectory.appendingPathComponent("sessions.json")
    var elapsed: TimeInterval = 0
    let active = TBTimer(store: FocusStore(url: url), clock: { (now.addingTimeInterval(elapsed), elapsed) })
    active.startWork()
    guard let deadline = active.state.deadline else { fatalError("synthetic native timer did not start") }
    let peer = TBTimer(store: FocusStore(url: url))
    peer.addTodo("Synthetic newer native task")
    let newerTask = peer.state.todos.last!.id
    let newerBytes = try Data(contentsOf: url)

    elapsed = deadline.timeIntervalSince(now)
    active.systemClockDidChange(at: deadline)
    guard let pending = active.state.records.first else { fatalError("synthetic completion was not retained") }
    let bytesAfterConflict = try Data(contentsOf: url)
    check(pending.completed && active.state.phase == .workFinished && active.hasUnsavedChanges &&
          active.storageError != nil && bytesAfterConflict == newerBytes,
          "dirty completion is retained in memory while the competing native snapshot stays byte-identical")

    active.retryStorage()
    let copies = try FileManager.default.contentsOfDirectory(at: recoveryDirectory,
        includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("storage-recovery-") }
    guard copies.count == 1, let recoveryCopy = copies.first else {
        fatalError("dirty completion must be saved to one separate recovery directory")
    }
    let directoryMode = try FileManager.default.attributesOfItem(atPath: recoveryCopy.path)[.posixPermissions] as? NSNumber
    let recoveryData = try Data(contentsOf: recoveryCopy.appendingPathComponent("sessions.json"))
    let recoveredState = try JSONDecoder().decode(FocusState.self, from: recoveryData)
    let bytesAfterBackup = try Data(contentsOf: url)
    check(directoryMode?.intValue == 0o700 && recoveredState.records.map(\.id) == [pending.id] &&
          recoveredState.records.first?.completed == true && bytesAfterBackup == newerBytes,
          "dirty retry saves the completion in a private recovery snapshot without overwriting newer data")

    active.retryStorage()
    let bytesAfterReload = try Data(contentsOf: url)
    check(active.storageError == nil && !active.hasUnsavedChanges &&
          active.state.todos.contains(where: { $0.id == newerTask }) &&
          !active.state.records.contains(where: { $0.id == pending.id }) &&
          FileManager.default.fileExists(atPath: recoveryCopy.path) && bytesAfterReload == newerBytes,
          "explicit reload adopts newer primary state only after the local completion is recoverable")
}

// Regular task forms must preserve their input on a rejected write, without
// prematurely publishing it to the model or mistaking a reload for a resubmission.
do {
    typealias ApplyForm = (TBTimer, UUID, UUID, String) -> String?
    typealias IsCommitted = (FocusState, UUID, UUID, String) -> Bool
    let cases: [(String, ApplyForm, IsCommitted)] = [
        ("add-todo", { $0.addTodo($3, projectID: $2) }, { state, _, projectID, name in
            state.todos.contains { $0.title == name && $0.projectID == projectID }
        }),
        ("rename-todo", { $0.renameTodo(id: $1, title: $3) }, { state, todoID, _, name in
            state.todos.contains { $0.id == todoID && $0.title == name }
        }),
        ("add-project", { timer, _, _, name in timer.addProject(name: name) }, { state, _, _, name in
            state.projects.contains { $0.name == name }
        }),
        ("update-project", { $0.updateProject(id: $2, name: $3) }, { state, _, projectID, name in
            state.projects.contains { $0.id == projectID && $0.name == name }
        })
    ]

    for (name, submit, isCommitted) in cases {
        let url = scratch.appendingPathComponent("atomic-form-\(name)/sessions.json")
        let store = FocusStore(url: url)
        let stale = TBTimer(store: store)
        guard stale.addProject(name: "Original synthetic project") == nil, let project = stale.state.projects.first,
              stale.addTodo("Original synthetic todo", projectID: project.id) == nil, let todo = stale.state.todos.first else {
            fatalError("failed to seed synthetic regular form: \(name)")
        }
        stale.selectCurrentTodo(todo.id)
        let displayedName = stale.eventName
        let original = stale.state

        let peer = TBTimer(store: FocusStore(url: url))
        guard peer.renameTodo(id: todo.id, title: "Canonical synthetic todo") == nil,
              peer.updateProject(id: project.id, name: "Canonical synthetic project") == nil else {
            fatalError("failed to advance synthetic regular form: \(name)")
        }
        let canonical = try store.load()
        let canonicalBytes = try Data(contentsOf: url)
        let rejectedDraft = "Rejected \(name)"
        let rejection = submit(stale, todo.id, project.id, rejectedDraft)
        let bytesAfterRejection = try Data(contentsOf: url)
        check(rejection != nil && stale.storageError != nil && !stale.hasUnsavedChanges &&
              stale.storageRetryTitle == "重新读取" && bytesAfterRejection == canonicalBytes &&
              stale.state.todos == original.todos && stale.state.projects == original.projects &&
              stale.eventName == displayedName && !isCommitted(stale.state, todo.id, project.id, rejectedDraft),
              "\(name) storage conflict preserves the canonical file and does not publish draft")

        stale.retryStorage()
        let bytesAfterReload = try Data(contentsOf: url)
        check(stale.storageError == nil && stale.state.todos == canonical.todos &&
              stale.state.projects == canonical.projects && bytesAfterReload == canonicalBytes &&
              !isCommitted(stale.state, todo.id, project.id, rejectedDraft),
              "\(name) explicit read adopts peer edits and never applies rejected draft")

        let newDraft = "Explicit new \(name)"
        let success = submit(stale, todo.id, project.id, newDraft)
        let disk = try store.load()
        check(success == nil && stale.storageError == nil && stale.state.todos == disk.todos &&
              stale.state.projects == disk.projects && isCommitted(disk, todo.id, project.id, newDraft) &&
              !isCommitted(disk, todo.id, project.id, rejectedDraft),
              "\(name) only explicit post-read resubmission reaches memory and disk")
    }
}

// Consent settings are written to a synthetic file. A directory occupying its exact
// destination makes the atomic write fail deterministically without relying on privileges.
do {
    let fm = FileManager.default

    func bridgeFixture(_ name: String) throws -> (BridgeCoordinator, URL, URL) {
        let root = scratch.appendingPathComponent("consent-" + name, isDirectory: true)
        let sync = root.appendingPathComponent("synthetic-sync", isDirectory: true)
        try fm.createDirectory(at: sync, withIntermediateDirectories: true)
        let store = FocusStore(url: root.appendingPathComponent("synthetic-focus.json"))
        let metadata = root.appendingPathComponent("bridge-state.json")
        return (BridgeCoordinator(timer: TBTimer(store: store), metadataURL: metadata,
                                  testDirectoryOverrideURL: sync),
                metadata, sync.appendingPathComponent("exports", isDirectory: true))
    }

    func blockMetadataWrite(_ url: URL) throws -> URL {
        let backup = url.appendingPathExtension("fixture")
        if fm.fileExists(atPath: url.path) { try fm.moveItem(at: url, to: backup) }
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
        return backup
    }

    func restoreMetadata(_ url: URL, from backup: URL) throws {
        try fm.removeItem(at: url)
        if fm.fileExists(atPath: backup.path) { try fm.moveItem(at: backup, to: url) }
    }

    let (start, startMeta, startExports) = try bridgeFixture("initial")
    let startBackup = try blockMetadataWrite(startMeta)
    start.setBridgeEnabled(true, acknowledgeDisclosure: true)
    start.refreshExportsIfEnabled()
    check(!start.config.bridgeEnabled && !start.config.privacyDisclosureAcknowledged &&
          !fm.fileExists(atPath: startExports.path),
          "failed initial enable neither records consent nor exports")
    try restoreMetadata(startMeta, from: startBackup)
    start.setBridgeEnabled(true)
    check(!start.config.bridgeEnabled, "retry still requires acknowledgment after failed write")
    start.setBridgeEnabled(true, acknowledgeDisclosure: true)
    check(start.config.bridgeEnabled && fm.fileExists(atPath: startExports.path),
          "durably saved initial consent permits publishing")

    let (expand, expandMeta, expandExports) = try bridgeFixture("expansion")
    expand.setBridgeEnabled(true, acknowledgeDisclosure: true)
    let expandBackup = try blockMetadataWrite(expandMeta)
    expand.setAuthorizedScopes(["daily_study_plan", "unpersisted_scope"])
    expand.setExportRecentSessions(true)
    expand.refreshExportsIfEnabled()
    expand.scanInboxIfEnabled()
    check(expand.config.bridgeEnabled && expand.config.authorizedScopes == ["daily_study_plan"] &&
          !expand.config.exportRecentSessions &&
          !fm.fileExists(atPath: expandExports.appendingPathComponent("recent_sessions.json").path),
          "failed expansion retains last persisted scope and recent-session permissions during automatic refresh")
    try restoreMetadata(expandMeta, from: expandBackup)
    expand.setAuthorizedScopes(["daily_study_plan", "permitted_scope"])
    expand.setExportRecentSessions(true)
    let recentFile = expandExports.appendingPathComponent("recent_sessions.json")
    check(expand.config.authorizedScopes == ["daily_study_plan", "permitted_scope"] &&
          expand.config.exportRecentSessions && fm.fileExists(atPath: recentFile.path),
          "successfully persisted expansion makes new authorization effective")

    let narrowBackup = try blockMetadataWrite(expandMeta)
    let oldSummaryURL = expandExports.appendingPathComponent("summary.json")
    let oldSummary = try Data(contentsOf: oldSummaryURL)
    let oldRecent = try Data(contentsOf: recentFile)
    let previousScan = expand.config.lastScannedAt
    expand.setAuthorizedScopes(["daily_study_plan", "unpersisted_replacement"])
    expand.setExportRecentSessions(false)
    expand.refreshExports(now: Date().addingTimeInterval(60))
    expand.scanInbox(now: Date().addingTimeInterval(60))
    let afterSummary = try Data(contentsOf: oldSummaryURL)
    let afterRecent = try Data(contentsOf: recentFile)
    check(!expand.config.bridgeEnabled && !expand.config.exportRecentSessions &&
          expand.config.authorizedScopes == ["daily_study_plan"] &&
          expand.pendingProposals.isEmpty && expand.config.lastScannedAt == previousScan &&
          afterSummary == oldSummary && afterRecent == oldRecent,
          "failed mixed restriction never adopts new scopes and pauses export and inbox without changing existing snapshots")
    check(expand.bridgeError?.contains("重启后可能恢复旧授权") == true &&
          expand.bridgeError?.contains("旧快照仍可能残留") == true,
          "failed restriction reports restart risk and residual snapshots")
    expand.setBridgeEnabled(true)
    check(!expand.config.bridgeEnabled && expand.bridgeError?.contains("重启后可能恢复旧授权") == true,
          "failed resume cannot overwrite prior restriction failure warning")
    try restoreMetadata(expandMeta, from: narrowBackup)
    let prior = try JSONDecoder().decode(BridgeTransportConfig.self, from: Data(contentsOf: expandMeta))
    check(prior.bridgeEnabled && prior.exportRecentSessions && prior.authorizedScopes.contains("permitted_scope"),
          "failed writes left prior durable consent unchanged")
    let stopped = expand.stopAndClearLocalExports()
    let durableStop = try JSONDecoder().decode(BridgeTransportConfig.self, from: Data(contentsOf: expandMeta))
    check(stopped.isFullyClean && !durableStop.bridgeEnabled && !durableStop.exportRecentSessions &&
          durableStop.authorizedScopes == ["daily_study_plan"] &&
          expand.bridgeError?.contains("重启后可能恢复旧授权") != true,
          "retry persists the narrowed permissions and clears only owned local files and stale warning")

    let (pause, pauseMeta, pauseExports) = try bridgeFixture("manual-pause")
    pause.setBridgeEnabled(true, acknowledgeDisclosure: true)
    let pauseBackup = try blockMetadataWrite(pauseMeta)
    let lastExport = pause.config.lastExportedAt
    pause.setBridgeEnabled(false)
    pause.refreshExportsIfEnabled()
    check(!pause.config.bridgeEnabled && pause.config.lastExportedAt == lastExport &&
          fm.fileExists(atPath: pauseExports.appendingPathComponent("summary.json").path) &&
          pause.bridgeError?.contains("重启后可能恢复旧授权") == true,
          "failed manual pause stops current process publishing but reports the remaining old files and restart risk")
    try restoreMetadata(pauseMeta, from: pauseBackup)
    pause.setBridgeEnabled(false)
    let durablePause = try JSONDecoder().decode(BridgeTransportConfig.self, from: Data(contentsOf: pauseMeta))
    check(!durablePause.bridgeEnabled && pause.bridgeError?.contains("重启后可能恢复旧授权") != true,
          "successful pause retry prevents old publishing from returning after restart")
}

print("PASS: \(checks) total TBTimer bridge checks including opt-in ChatGPT focus")

do {
    let db = FocusStore(url: scratch.appendingPathComponent("planner/qa.json"))
    let local = TBTimer(store: db)
    let plan = TaskPlan(note: "Draft", priority: .medium, pinned: true, goalMinutes: 120)
    check(local.saveTask(nil, title: "Example", tags: ["A"], plan: plan, select: true) == nil,
          "create and select a planned task")
    let item = local.state.currentTodo!
    let persisted = try db.load()
    check(persisted.currentTodo == item && item.plan == plan && local.eventName == "Example",
          "selection and plan are durable")
    check(local.saveTask(item, title: "New", tags: ["B"], plan: plan) == nil && local.eventName == "New",
          "renaming selected task updates the next round")
    check(local.saveTask(item, title: "Old", tags: [], plan: plan) != nil && local.state.currentTodo?.title == "New",
          "stale editor cannot overwrite a newer name")
    let duration = local.workIntervalLength
    local.startWork(timingMode: .countUp)
    check(local.state.activeTodoID == item.id && local.state.deadline == nil && local.timeLeft == "00:00",
          "count-up begins from zero on selected task")
    local.pause()
    local.togglePause()
    check(local.state.deadline == nil && local.state.phase == .work, "count-up resumes open ended")
    local.endWork()
    check(local.state.phase == .workFinished && local.state.records.first?.todoID == item.id &&
          local.history.activity.byTask[item.id] != nil && local.workIntervalLength == duration,
          "manual finish updates activity and preserves countdown preference")
    let blockedURL = scratch.appendingPathComponent("blocked-planner")
    let blocked = TBTimer(store: FocusStore(url: blockedURL.appendingPathComponent("test.json")))
    try Data("file".utf8).write(to: blockedURL)
    check(blocked.saveTask(nil, title: "Blocked", tags: [], plan: plan, select: true) != nil &&
          blocked.state.todos.isEmpty && blocked.state.currentTodoID == nil,
          "failed atomic task create leaves no in-memory selection")
}
print("PASS: \(checks) total TBTimer bridge checks including planned tasks and count-up")

do {
    let db = FocusStore(url: scratch.appendingPathComponent("automatic/qa.json"))
    let local = TBTimer(store: db)
    let old = local.automaticRest
    defer { local.automaticRest = old }
    local.automaticRest = true
    var reminders = 0
    local.onAttention = { reminders += 1 }
    local.startWork(timingMode: .countUp)
    local.endWork()
    let saved = try db.load()
    check(saved.phase == .rest && saved.records.count == 1 && reminders == 0, "opt-in rest only after a saved round")
    local.skipRest()
    check(local.state.phase == .restFinished && reminders == 1, "automatic break never auto-starts another round")
}
print("PASS: \(checks) total TBTimer bridge checks including automatic rest")

// Reconcile the integer labels in cached history without rounding the raw chart.
do {
    let start = Date(timeIntervalSinceReferenceDate: 0)
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(secondsFromGMT: 0)!
    let history = FocusHistory()
    history.records = [FocusRecordSource.liveTimer, .manualLocal].map { source in
        let end = start.addingTimeInterval(0.5)
        return FocusRecord(id: UUID(), name: "QA", startedAt: start, endedAt: end, plannedSeconds: nil,
                           completed: false, segments: [.init(start: start, end: end)],
                           tags: [source == .liveTimer ? "B" : "A"], source: source)
    }
    let summary = history.summary(period: .day, date: start, calendar: utc)
    let stats = history.reviewStats(period: .day, date: start, calendar: utc)
    let today = history.todayTotals(at: start, calendar: utc)
    check(stats.liveSeconds == 0 && stats.backfillSeconds == 1 && today.seconds == 1 && today.count == 0,
          "local sources and today count use a common second without inventing completed rounds")
    check(summary.categories.map(\.seconds) == [0.5, 0.5] &&
          summary.categories.map(\.reportedSeconds) == [1, 0] && history.summaryBuildCount == 1,
          "review reuses the cached total; chart geometry remains unrounded")
    history.records.removeFirst()
    check(history.todayTotals(at: start, calendar: utc).seconds == 1 &&
          history.summary(period: .day, date: start, calendar: utc).seconds == 0.5,
          "half-up labels survive a cache invalidation without discarding raw precision")
}
print("PASS: \(checks) total TBTimer bridge checks including W2 reporting")

// Exercise the same monotonic validation for the new UI controls and open-ended timing.
do {
    let t = Date(timeIntervalSinceReferenceDate: 100000)
    var sample = (wall: t, uptime: 100.0)
    let store = FocusStore(url: scratch.appendingPathComponent("active-controls/qa.json"))
    let local = TBTimer(store: store, clock: { sample })
    let preset = local.workIntervalLength
    local.startWork()
    let old = local.state.planned
    let delta = old <= 10500 ? 5 : -5
    sample = (t.addingTimeInterval(10), 110)
    local.adjustWork(byMinutes: delta)
    let persisted = try store.load()
    check(persisted.planned == old + Double(delta * 60) && local.workIntervalLength == preset,
          "active changes persist without changing the default")
    sample = (t.addingTimeInterval(-290), 111)
    local.adjustWork(byMinutes: -delta)
    check(local.pausedForClock && local.state.paused && local.state.planned == persisted.planned &&
          local.state.elapsedWorkSeconds(at: sample.wall) == 10,
          "time adjustment cannot bypass a rollback freeze")
    local.cancel()
    sample = (t, 200)
    local.startWork(timingMode: .countUp)
    sample = (t.addingTimeInterval(12), 212)
    local.systemClockDidChange()
    sample = (t.addingTimeInterval(3612), 213)
    local.endWork()
    check(local.pausedForClock && local.state.paused && local.state.records.isEmpty,
          "a count-up finish cannot save a wall clock jump")
    local.endWork()
    check(local.state.records.first?.seconds == 12 && local.state.records.first?.plannedSeconds == nil,
          "confirming after a jump only saves validated count-up seconds")
}
print("PASS: \(checks) total TBTimer bridge checks including clock-safe controls")

do {
    let db = FocusStore(url: scratch.appendingPathComponent("card/qa.json"))
    let local = TBTimer(store: db)
    let preset = local.workIntervalLength
    check(local.saveTask(nil, title: "Card", tags: ["QA"], plan: TaskPlan(), select: true) == nil,
          "card selects a persisted task")
    let taskID = local.state.currentTodoID
    local.startWork(timingMode: .fixed, roundMinutes: 240)
    let saved = try db.load()
    check(saved.phase == .work && saved.planned == 14400 && saved.activeTodoID == taskID &&
          saved.activeTags == ["QA"], "four-hour launch keeps task and tags")
    check(local.workIntervalLength == preset, "ruler leaves settings intact")
    local.cancel()
    local.selectCurrentTodo(nil)
    local.startWork(timingMode: .countUp, roundMinutes: 0)
    check(local.state.activeTodoID == nil && local.state.timingMode == .countUp && local.state.deadline == nil,
          "zero launches open-ended, unassigned work")
    local.cancel()
    local.startWork(roundMinutes: 17)
    check(local.state.timingMode == .fixed && local.state.planned == 1020, "custom countdown")
    local.cancel()
    local.startWork()
    check(local.state.planned == Double(preset * 60) && local.state.timingMode == .fixed,
          "other entry points retain the ordinary preset")
    local.cancel()
}
print("PASS: \(checks) total TBTimer bridge checks including launch card")

do {
    var sample: TBTimer.ClockSample = (Date(), 120)
    let timer = TBTimer(store: FocusStore(url: scratch.appendingPathComponent("orbit/session.json")), clock: { sample })
    let preference = timer.workIntervalLength
    timer.draftMinutes = 65
    check(timer.displayClock == "1:05:00", "window preview shows hours")
    timer.takeBreak()
    timer.resumeAfterBreak = true
    timer.skipRest()
    check(timer.state.phase == .idle && timer.draftMinutes == 65 && timer.nextSessionTimingMode == .fixed,
          "back from independent break restores draft")
    check(!timer.resumeAfterBreak && timer.state.records.isEmpty, "skipping cannot auto-start")
    timer.primaryAction()
    check(timer.state.planned == 3900 && timer.state.timingMode == .fixed, "shortcut reads draft")
    check(timer.displayClock == "1:05:00", "launch retains the window clock format")
    timer.cancel()
    check(timer.draftMinutes == preference, "draft consumed once")
    timer.draftMinutes = 20
    timer.takeBreak()
    timer.resumeAfterBreak = true
    let step = timer.state.planned + 1
    sample = (sample.wall.addingTimeInterval(step), sample.uptime + step)
    timer.systemClockDidChange()
    check(timer.state.phase == .work && timer.state.planned == 1200 && !timer.resumeAfterBreak,
          "natural rest completion consumes one opt-in")
    timer.cancel()
}
print("PASS: \(checks) total TBTimer bridge checks including shared draft")

do {
    check(FocusShield.host(" Example.org ") == "example.org", "normalise shield domains")
    check(["*.org", "localhost", "https://test.invalid", "a..b", "-a.org", "a.org/path"].allSatisfy { FocusShield.host($0) == nil },
          "avoid wildcard or unrelated host access")
    let dir = scratch.appendingPathComponent("shield")
    try FocusShield.generate(sites: ["example.org"], in: dir)
    let manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("manifest.json"))) as? [String:Any]
    let entries = manifest?["content_scripts"] as? [[String:Any]]
    check(entries?.first?["matches"] as? [String] == ["*://*.example.org/*"], "only configured origins")
}
print("PASS: \(checks) total TBTimer bridge checks including local shield")
