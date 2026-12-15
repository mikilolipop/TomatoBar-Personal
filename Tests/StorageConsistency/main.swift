import Darwin
import Foundation

// A separate process really owns each snapshot/lock. File barriers coordinate only
// synthetic fixtures inside the parent script's disposable workspace.
let fm = FileManager.default
let instant = Date(timeIntervalSince1970: 1_800_000_000)
let focusID = UUID(uuidString: "31f0b857-748b-468f-9e4d-f14011852dbe")!

struct HarnessError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

func put(_ text: String, in file: URL) throws {
    try Data(text.utf8).write(to: file, options: .atomic)
}

func awaitCondition(_ label: String, _ condition: () -> Bool) throws {
    let deadline = DispatchTime.now().uptimeNanoseconds + 10_000_000_000
    while !condition() {
        guard DispatchTime.now().uptimeNanoseconds < deadline else {
            throw HarnessError("timed out: \(label)")
        }
        Thread.sleep(forTimeInterval: 0.005)
    }
}

func file(_ directory: URL, _ name: String) -> URL { directory.appendingPathComponent(name) }
func store(_ directory: URL) -> FocusStore { FocusStore(url: file(directory, "sessions.json")) }

func outcome(_ operation: () throws -> Void) -> String {
    do { try operation(); return "saved" }
    catch { return String(describing: error) }
}

func recoverableConflict(_ result: String) -> Bool {
    result == "staleSnapshot" || result == "writeLockBusy"
}

func saveCurrent(_ store: FocusStore, _ state: inout FocusState) throws {
#if BASELINE_STORAGE_API
    // Compile the same assertions against the pre-fix storage implementation.
    try store.save(state)
#else
    state = try store.save(state)
#endif
}

func mutate(_ action: String, _ state: inout FocusState) throws {
    switch action {
    case "append":
        guard state.addTodo(title: "independent new task", at: instant) != nil else {
            throw HarnessError("could not append fixture task")
        }
    case "edit":
        guard let id = state.todos.first?.id else { throw HarnessError("missing fixture task to rename") }
        state.renameTodo(id: id, title: "renamed fixture task")
    case "round":
        state.startWork(name: "synthetic fixed round", seconds: 60, assistantFocusID: focusID, at: instant)
        state.tick(at: instant.addingTimeInterval(60))
        guard state.records.first?.id == focusID else {
            throw HarnessError("fixture did not finish the requested round")
        }
    default:
        throw HarnessError("unrecognized fixture action")
    }
}

func runWorker(_ directory: URL, id: String, action: String, gate: String) throws {
    let localStore = store(directory)
    if action == "lock" {
        let fd = open(file(directory, "sessions.json.lock").path, O_WRONLY | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw HarnessError("fixture lock could not open") }
        defer { Darwin.close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw HarnessError("fixture lock could not acquire") }
        try put("ready", in: file(directory, "ready-" + id))
        try awaitCondition(gate) { fm.fileExists(atPath: file(directory, gate).path) }
        return
    }
    var snapshot = try localStore.load()
    try mutate(action, &snapshot)
    try put("ready", in: file(directory, "ready-" + id))
    try awaitCondition(gate) { fm.fileExists(atPath: file(directory, gate).path) }
    let won = outcome { try localStore.save(snapshot) }
    try put(won, in: file(directory, "result-" + id))
}

func spawn(_ directory: URL, id: String, action: String, gate: String) throws -> Process {
    let child = Process()
    child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
    child.arguments = ["--worker", directory.path, id, action, gate]
    try child.run()
    return child
}

func waitForWorker(_ child: Process, _ directory: URL, id: String) throws {
    let ready = file(directory, "ready-" + id)
    try awaitCondition("worker \(id) ready") { !child.isRunning || fm.fileExists(atPath: ready.path) }
    guard fm.fileExists(atPath: ready.path) else { throw HarnessError("worker \(id) exited before ready") }
}

func reap(_ child: Process, _ directory: URL, id: String) throws -> String {
    try awaitCondition("worker \(id) exited") { !child.isRunning }
    child.waitUntilExit()
    guard child.terminationReason == .exit, child.terminationStatus == 0 else {
        throw HarnessError("worker \(id) failed: \(child.terminationStatus)")
    }
    return try String(contentsOf: file(directory, "result-" + id), encoding: .utf8)
}

func terminateFixture(_ child: Process) {
    guard child.isRunning else { return }
    _ = kill(child.processIdentifier, SIGKILL)
    child.waitUntilExit()
}

func bytes(_ directory: URL) throws -> Data { try Data(contentsOf: file(directory, "sessions.json")) }

func primaryInode(_ directory: URL) throws -> ino_t {
    var info = stat()
    guard lstat(file(directory, "sessions.json").path, &info) == 0 else {
        throw HarnessError("could not inspect the synthetic primary")
    }
    return info.st_ino
}

func runSuite(_ root: URL) throws {
    var passed = 0
    var failed = 0
    func check(_ label: String, _ satisfied: Bool, detail: String = "") {
        if satisfied {
            passed += 1
            print("PASS \(label)")
        } else {
            failed += 1
            print("FAIL \(label)\(detail.isEmpty ? "" : ": " + detail)")
        }
    }
    func fixture(_ label: String, withTask: Bool = true) throws -> URL {
        let directory = file(root, label)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false)
        var initial = FocusState()
        if withTask { _ = initial.addTodo(title: "initial fixture task", at: instant) }
        try store(directory).save(initial)
        return directory
    }

    // Both independent running processes have already loaded exactly the same
    // on-disk snapshot before the parent lets either commit.
    let ordered = try fixture("ordered")
    let first = try spawn(ordered, id: "A", action: "edit", gate: "first")
    defer { terminateFixture(first) }
    let second = try spawn(ordered, id: "B", action: "append", gate: "second")
    defer { terminateFixture(second) }
    try waitForWorker(first, ordered, id: "A")
    try waitForWorker(second, ordered, id: "B")
    try put("proceed", in: file(ordered, "first"))
    let firstResult = try reap(first, ordered, id: "A")
    let afterFirst = try bytes(ordered)
    try put("proceed", in: file(ordered, "second"))
    let secondResult = try reap(second, ordered, id: "B")
    let afterSecond = try bytes(ordered)
    check("ordered two snapshots: first commit succeeds", firstResult == "saved", detail: firstResult)
    check("ordered two snapshots: stale commit is rejected explicitly", secondResult == "staleSnapshot", detail: secondResult)
    check("stale commit changes zero bytes", afterFirst == afterSecond)
    let afterConflict = try store(ordered).load()
    check("winner's edit remains durable", afterConflict.todos.map(\.title) == ["renamed fixture task"])
    let retryStore = store(ordered)
    var retried = try retryStore.load()
    if !retried.todos.contains(where: { $0.title == "independent new task" }) { try mutate("append", &retried) }
    try retryStore.save(retried)
    let afterRetry = try store(ordered).load()
    check("fresh load/reapply preserves both independent operations",
          afterRetry.todos.map(\.title) == ["renamed fixture task", "independent new task"])

    // Both contenders run behind a shared gate, so their write attempts may overlap
    // or serialize naturally. Either way only one old snapshot may commit.
    let raced = try fixture("race")
    let edit = try spawn(raced, id: "edit", action: "edit", gate: "release")
    defer { terminateFixture(edit) }
    let append = try spawn(raced, id: "append", action: "append", gate: "release")
    defer { terminateFixture(append) }
    try waitForWorker(edit, raced, id: "edit")
    try waitForWorker(append, raced, id: "append")
    try put("proceed", in: file(raced, "release"))
    let raceResults = [try reap(edit, raced, id: "edit"), try reap(append, raced, id: "append")]
    let winner = try store(raced).load()
    let titles = winner.todos.map(\.title)
    check("common-gate edit/append admits exactly one original snapshot",
          raceResults.filter { $0 == "saved" }.count == 1 &&
            raceResults.filter(recoverableConflict).count == 1, detail: raceResults.joined(separator: "/"))
    check("common-gate state is the actual winner, never a partial merge",
          (raceResults[0] == "saved" && titles == ["renamed fixture task"]) ||
            (raceResults[1] == "saved" && titles == ["initial fixture task", "independent new task"]),
          detail: raceResults.joined(separator: "/"))
    let freshRaceStore = store(raced)
    var freshRace = try freshRaceStore.load()
    if !freshRace.todos.contains(where: { $0.title == "independent new task" }) { try mutate("append", &freshRace) }
    try mutate("edit", &freshRace)
    try freshRaceStore.save(freshRace)
    let raceRetried = try store(raced).load()
    check("serialized retry keeps original task identity and newly appended task",
          raceRetried.todos.map(\.title) == ["renamed fixture task", "independent new task"] &&
            raceRetried.todos.first?.id == winner.todos.first?.id)

    let stranded = try fixture("lock-crash")
    let holder = try spawn(stranded, id: "holder", action: "lock", gate: "normal-exit")
    defer { terminateFixture(holder) }
    try waitForWorker(holder, stranded, id: "holder")
    let contentionStore = store(stranded)
    var contender = try contentionStore.load()
    check("locking serialization leaves current-schema loads readable",
          contender.todos.map(\.title) == ["initial fixture task"])
    try mutate("edit", &contender)
    let lockedOriginal = try bytes(stranded)
    let contention = outcome { try contentionStore.save(contender) }
    let lockedAfter = try bytes(stranded)
    check("separate process owns kernel lock; competing save reports writeLockBusy", contention == "writeLockBusy", detail: contention)
    check("lock pressure changes zero bytes", lockedAfter == lockedOriginal)
    terminateFixture(holder)
    check("only synthetic lock holder exited by signal",
          holder.terminationReason == .uncaughtSignal && holder.terminationStatus == SIGKILL)
    check("kernel lock is released even though sidecar still exists",
          fm.fileExists(atPath: file(stranded, "sessions.json.lock").path))
    let afterCrashResult = outcome { try saveCurrent(contentionStore, &contender) }
    let crashTitles = try store(stranded).load().todos.map(\.title)
    check("busy writer retries its unchanged proposal after holder crash", afterCrashResult == "saved" &&
          crashTitles == ["renamed fixture task"], detail: afterCrashResult)

    let initialRace = file(root, "empty-initial-race")
    try fm.createDirectory(at: initialRace, withIntermediateDirectories: false)
    let seedA = try spawn(initialRace, id: "a", action: "append", gate: "create")
    defer { terminateFixture(seedA) }
    let seedB = try spawn(initialRace, id: "b", action: "append", gate: "create")
    defer { terminateFixture(seedB) }
    try waitForWorker(seedA, initialRace, id: "a")
    try waitForWorker(seedB, initialRace, id: "b")
    try put("proceed", in: file(initialRace, "create"))
    let createResults = [try reap(seedA, initialRace, id: "a"), try reap(seedB, initialRace, id: "b")]
    let createdTodos = try store(initialRace).load().todos
    check("first creation from two absent snapshots allows exactly one initial state",
          createResults.filter { $0 == "saved" }.count == 1 &&
            createResults.filter(recoverableConflict).count == 1 && createdTodos.count == 1,
          detail: createResults.joined(separator: "/"))

    let repeatDir = try fixture("repeat", withTask: false)
    let repeatedStore = store(repeatDir)
    var sameRound = try repeatedStore.load()
    try mutate("round", &sameRound)
    let initialResult = outcome { try saveCurrent(repeatedStore, &sameRound) }
    let firstBytes = try bytes(repeatDir)
    let firstInode = try primaryInode(repeatDir)
    let repeatResult = outcome { try saveCurrent(repeatedStore, &sameRound) }
    let repeatedBytes = try bytes(repeatDir)
    let repeatedInode = try primaryInode(repeatDir)
    let roundIDs = try store(repeatDir).load().records.map(\.id)
    check("repeating unchanged save reports success without changing payload", initialResult == "saved" &&
          repeatResult == "saved" && firstBytes == repeatedBytes, detail: "\(initialResult)/\(repeatResult)")
    check("identical save does not replace the primary inode", firstInode == repeatedInode)
    check("persisted assistant round identity is unchanged and unique", roundIDs == [focusID])

    let forked = try fixture("forked-writer")
    let sameStore = store(forked)
    var latest = try sameStore.load()
    var staleCopy = latest
    try mutate("edit", &latest)
    try saveCurrent(sameStore, &latest)
    try mutate("append", &staleCopy)
    let protected = try bytes(forked)
    let staleFromSameStore = outcome { try sameStore.save(staleCopy) }
    let afterStaleFromSameStore = try bytes(forked)
    check("snapshot version belongs to the value, not a mutable store cache",
          staleFromSameStore == "staleSnapshot" && afterStaleFromSameStore == protected,
          detail: staleFromSameStore)
    let blind = outcome { try sameStore.save(FocusState()) }
    let afterBlind = try bytes(forked)
    check("unversioned save cannot replace an existing primary",
          blind == "staleSnapshot" && afterBlind == protected, detail: blind)

    let sharedID = try fixture("shared-round", withTask: false)
    let a = try spawn(sharedID, id: "a", action: "round", gate: "go")
    defer { terminateFixture(a) }
    let b = try spawn(sharedID, id: "b", action: "round", gate: "go")
    defer { terminateFixture(b) }
    try waitForWorker(a, sharedID, id: "a")
    try waitForWorker(b, sharedID, id: "b")
    try put("proceed", in: file(sharedID, "go"))
    let duplicateResults = [try reap(a, sharedID, id: "a"), try reap(b, sharedID, id: "b")]
    let storedIDs = try store(sharedID).load().records.map(\.id)
    // Identical serialized input may be accepted as a no-op or refused as stale/busy;
    // either way the valid stored identity must represent one round only.
    check("simultaneous same-ID round keeps one persisted identity",
          duplicateResults.contains("saved") &&
              duplicateResults.allSatisfy { $0 == "saved" || recoverableConflict($0) } && storedIDs == [focusID],
          detail: duplicateResults.joined(separator: "/"))

    print("STORAGE CONSISTENCY: \(passed) passed, \(failed) failed (actual isolated processes; synthetic data)")
    if failed > 0 { exit(1) }
}

do {
    let args = CommandLine.arguments
    if args.count == 6 && args[1] == "--worker" {
        try runWorker(URL(fileURLWithPath: args[2], isDirectory: true), id: args[3], action: args[4], gate: args[5])
    } else if args.count == 2 {
        try runSuite(URL(fileURLWithPath: args[1], isDirectory: true))
    } else {
        throw HarnessError("unexpected argument count")
    }
} catch {
    fputs("Storage consistency harness error: \(error)\n", stderr)
    exit(2)
}
