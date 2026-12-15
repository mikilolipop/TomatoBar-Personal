import Foundation

// Normal consent lifecycle only. Each transaction uses an ephemeral directory,
// a synthetic FocusStore and the real coordinator. Never launch the installed App.
let fm = FileManager.default
guard let path = ProcessInfo.processInfo.environment["TOMATOBAR_QA_ROOT"] else {
    fatalError("Run scripts/test-bridge.sh --consent")
}
let root = URL(fileURLWithPath: path, isDirectory: true)
let repeats = 20

func makeBridge(_ base: URL, _ folder: URL) -> BridgeCoordinator {
    let store = FocusStore(url: base.appendingPathComponent("synthetic.json"))
    return BridgeCoordinator(timer: TBTimer(store: store),
                             metadataURL: base.appendingPathComponent("consent.json"),
                             testDirectoryOverrideURL: folder)
}

func run(_ index: Int, verifyRestart: Bool) throws {
    let base = root.appendingPathComponent("run-\(index)")
    let source = base.appendingPathComponent("source")
    let target = base.appendingPathComponent("target")
    let original = source.appendingPathComponent("exports/summary.json")
    let summary = target.appendingPathComponent("exports/summary.json")
    let marker = target.appendingPathComponent("exports/user.txt")

    if verifyRestart {
        let next = makeBridge(base, target)
        precondition(!next.isMetadataCorrupt && !next.config.bridgeEnabled)
        let bytes = try Data(contentsOf: next.metadataURL)
        next.refreshExportsIfEnabled()
        next.scanInboxIfEnabled()
        next.manualRefreshSnapshotAndScan()
        precondition(next.confirmPendingItem(id: UUID()) == .missingItem)
        precondition(!next.rejectPendingItem(id: UUID()) && next.pendingProposals.isEmpty)
        let after = try Data(contentsOf: next.metadataURL)
        precondition(after == bytes && !fm.fileExists(atPath: summary.path))
        precondition(fm.fileExists(atPath: marker.path) && next.timer.state.appliedRequestLedger.isEmpty)
        return
    }

    try fm.createDirectory(at: source, withIntermediateDirectories: true)
    try fm.createDirectory(at: target, withIntermediateDirectories: true)
    let coordinator = makeBridge(base, source)
    coordinator.configureDirectoryForTesting(source)
    let initial = coordinator.config
    coordinator.setBridgeEnabled(true, acknowledgeDisclosure: true)
    let granted = coordinator.config
    precondition(granted.authorizationID == initial.authorizationID && granted.generation != initial.generation)
    precondition(granted.bridgeEnabled && coordinator.bridgeError == nil)
    let bytes = try Data(contentsOf: coordinator.metadataURL)
    let fields = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
    precondition(fields["bridgeEnabled"] == nil && fields["enabledInCurrentGeneration"] as? Bool == true)
    coordinator.manualRefreshSnapshotAndScan()
    let refreshed = try Data(contentsOf: coordinator.metadataURL)
    precondition(bytes == refreshed && coordinator.config.lastScannedAt != nil &&
                 coordinator.config.lastExportedAt != nil)
    coordinator.setAuthorizedScopes(["demo", "daily_study_plan"])
    coordinator.setAuthorizedScopes(["daily_study_plan"])
    precondition(coordinator.config.authorizedScopes == ["daily_study_plan"] &&
                 coordinator.config.generation != granted.generation)
    let recent = source.appendingPathComponent("exports/recent_sessions.json")
    coordinator.setExportRecentSessions(true)
    precondition(fm.fileExists(atPath: recent.path))
    coordinator.setExportRecentSessions(false)
    precondition(!fm.fileExists(atPath: recent.path))
    let previous = try Data(contentsOf: original)
    coordinator.configureDirectoryForTesting(target)
    precondition(coordinator.config.directoryIdentity != granted.directoryIdentity)
    coordinator.manualRefreshSnapshotAndScan()
    let unchanged = try Data(contentsOf: original)
    precondition(unchanged == previous && fm.fileExists(atPath: summary.path))
    try Data("fixture".utf8).write(to: marker)

    // A temporary write failure must not be reported as a completed pause.
    let parent = coordinator.metadataURL.deletingLastPathComponent()
    try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: parent.path)
    coordinator.setBridgeEnabled(false)
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: parent.path)
    precondition(!coordinator.config.bridgeEnabled && coordinator.bridgeError != nil &&
                 coordinator.statusNotice == nil)
    coordinator.setBridgeEnabled(false)
    precondition(!coordinator.config.bridgeEnabled && coordinator.bridgeError == nil)
    coordinator.setBridgeEnabled(true)
    precondition(coordinator.config.bridgeEnabled)

    // A non-file in the export slot is not an app-owned regular file.
    try fm.removeItem(at: summary)
    try fm.createDirectory(at: summary, withIntermediateDirectories: false)
    let partial = coordinator.stopAndClearLocalExports()
    let stopped = try JSONDecoder().decode(BridgeTransportConfig.self,
                                            from: Data(contentsOf: coordinator.metadataURL))
    precondition(!stopped.bridgeEnabled && partial.persistedDisabled && !partial.isFullyClean &&
                 partial.failedFiles.contains("summary.json") && coordinator.statusNotice == nil)
    try fm.removeItem(at: summary)
    let complete = coordinator.stopAndClearLocalExports()
    precondition(complete.isFullyClean && coordinator.stopClearError == nil)
    precondition(!coordinator.config.bridgeEnabled && fm.fileExists(atPath: marker.path))
}

if CommandLine.arguments.dropFirst().first == "--verify-restart" {
    for i in 0..<repeats {
        try run(i, verifyRestart: true)
        let base = root.appendingPathComponent("preferences-\(i)")
        let peer = makeBridge(base, base.appendingPathComponent("sync"))
        peer.setAuthorizedScopes(["demo"])
        precondition(!peer.config.bridgeEnabled && peer.bridgeError == nil)
    }
    print("PASS: \(repeats) persisted stops in a fresh process; no publication, ledger mutation or cleanup of user files")
} else {
    for i in 0..<repeats { try run(i, verifyRestart: false) }
    // Two ordinary preferences editors under a permanently OFF grant. Only
    // the first save may advance a given revision, including across processes.
    let editors = try (0..<repeats).map { i -> BridgeCoordinator in
        let base = root.appendingPathComponent("preferences-\(i)")
        let sync = base.appendingPathComponent("sync")
        try fm.createDirectory(at: sync, withIntermediateDirectories: true)
        let editor = makeBridge(base, sync)
        editor.configureDirectoryForTesting(sync)
        precondition(!editor.config.bridgeEnabled && editor.bridgeError == nil)
        return editor
    }
    let child = Process()
    child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    child.arguments = ["--verify-restart"]
    try child.run()
    child.waitUntilExit()
    precondition(child.terminationReason == .exit && child.terminationStatus == 0)
    for editor in editors {
        let before = try Data(contentsOf: editor.metadataURL)
        editor.setAuthorizedScopes(["other"])
        let after = try Data(contentsOf: editor.metadataURL)
        let disk = try JSONDecoder().decode(BridgeTransportConfig.self, from: after)
        precondition(before == after && !disk.bridgeEnabled && disk.authorizedScopes == ["demo"] &&
                     editor.bridgeError != nil && !editor.config.bridgeEnabled)
    }
    print("PASS: \(repeats) independent OFF settings handoffs; obsolete edits declined, peer settings retained")
    print("PASS: \(repeats) grant / refresh / narrow / switch / pause failure / retry / partial cleanup / stop cycles")

    // A legacy record cannot silently start a session for the new version.
    let legacy = makeBridge(root, root.appendingPathComponent("legacy"))
    let legacyData = Data(#"{"bridgeEnabled":true,"exportRecentSessions":false,"authorizedScopes":["daily_study_plan"],"privacyDisclosureAcknowledged":true}"#.utf8)
    try legacyData.write(to: legacy.metadataURL)
    let loaded = makeBridge(root, root.appendingPathComponent("legacy"))
    let retained = try Data(contentsOf: loaded.metadataURL)
    precondition(!loaded.config.bridgeEnabled && loaded.isMetadataCorrupt &&
                 loaded.bridgeError != nil && retained == legacyData)
    print("PASS: incompatible consent is retained and requires explicit user reauthorization")
}
