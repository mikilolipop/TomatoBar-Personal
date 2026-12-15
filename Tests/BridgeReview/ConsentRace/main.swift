import Darwin
import Foundation

// Two independently compiled CLI hosts share only the runner's synthetic directory.
// These test-only overloads forward real syscalls. A pipe can pause one host
// with its consent lock held. Never inject a fault in the app or its container.
let env = ProcessInfo.processInfo.environment
let qa = URL(fileURLWithPath: env["TOMATOBAR_QA_ROOT"]!, isDirectory: true)
precondition(qa.lastPathComponent.hasPrefix("muse-race-"))
precondition(Bundle.main.bundleIdentifier?.hasPrefix("com.dilyar.TomatoBarPersonal.QAW11.") == true)
let folder = qa.appendingPathComponent("shared")
let store = FocusStore(url: qa.appendingPathComponent("synthetic.json"))
if CommandLine.arguments.contains("--seed") { _ = try store.save(store.load()) }
let bridge = BridgeCoordinator(timer: TBTimer(store: store),
                               metadataURL: qa.appendingPathComponent("local/consent.json"),
                               testDirectoryOverrideURL: folder,
                               confirmationClock: { barrier("commit"); return Date() })
bridge.timer.onStateCommitted = { bridge.refreshExportsIfEnabled() }
var hold = ""
func send(_ values: [String: Any]) {
    let data = try! JSONSerialization.data(withJSONObject: values, options: [.sortedKeys])
    print(String(decoding: data, as: UTF8.self))
    fflush(stdout)
}
func barrier(_ name: String) {
    guard hold == name else { return }
    hold = ""
    send(["at": name])
    precondition(readLine() == "continue")
}
@discardableResult
func unlinkat(_ fd: Int32, _ name: String, _ flags: Int32) -> Int32 {
    if name == "summary.json" { barrier("before-delete") }
    let result = Darwin.unlinkat(fd, name, flags)
    if result == 0 && name == "summary.json" { barrier("after-delete") }
    return result
}
func renameat(_ from: Int32, _ old: String, _ to: Int32, _ new: String) -> Int32 {
    if new == "summary.json" { barrier("publish") }
    return Darwin.renameat(from, old, to, new)
}

func reply(_ result: String) {
    send(["result": result, "on": bridge.config.bridgeEnabled, "bad": bridge.isMetadataCorrupt,
          "error": bridge.bridgeError ?? "", "notice": bridge.statusNotice ?? "",
          "pending": bridge.pendingProposals.count, "ledger": bridge.timer.state.appliedRequestLedger.count,
          "pid": getpid(), "id": Bundle.main.bundleIdentifier!])
}
reply("ready")
while let command = readLine() {
    alarm(15)
    var result = "done"
    switch command {
    case "grant":
        bridge.configureDirectoryForTesting(folder)
        bridge.setBridgeEnabled(true, acknowledgeDisclosure: true)
    case "enable": bridge.setBridgeEnabled(true, acknowledgeDisclosure: true)
    case "pause": bridge.setBridgeEnabled(false)
    case "switch": bridge.configureDirectoryForTesting(qa.appendingPathComponent("other"))
    case "narrow", "peer": bridge.setAuthorizedScopes([command])
    case "recent": bridge.setExportRecentSessions(true)
    case "refresh": bridge.refreshExportsIfEnabled()
    case "manual": bridge.manualRefreshSnapshotAndScan()
    case "scan": bridge.scanInboxIfEnabled()
    case "confirm":
        guard let id = bridge.pendingProposals.first?.id else { fatalError("missing preview") }
        switch bridge.confirmPendingItem(id: id) {
        case .applied: result = "applied"
        case .authorizationInvalidated: result = "denied"
        default: result = "other"
        }
    case "reject": result = bridge.rejectPendingItem(id: bridge.pendingProposals.first!.id) ? "rejected" : "denied"
    case "stop":
        let stopped = bridge.stopAndClearLocalExports()
        result = stopped.isFullyClean ? "clean" : stopped.persistedDisabled ? "residual" : "not-saved"
    case "publish", "commit", "before-delete", "after-delete": hold = command
    default: fatalError("unknown command")
    }
    reply(result)
    alarm(0)
}
