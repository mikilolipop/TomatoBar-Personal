import CryptoKit
import Darwin
import SwiftUI

enum ChatGPTFocusOutcome: String, Codable {
    case started, running, paused, completed, busy, invalid, recorded
    case storageUnavailable = "storage_unavailable"
    case endedWithoutCompletion = "ended_without_completion"
    case unknownRound = "unknown_round"
    case outcomeUnavailable = "outcome_unavailable"
    case notCompleted = "not_completed"
    case alreadyRecorded = "already_recorded"
    case capacityReached = "capacity_reached"
    case expired
}

enum ChatGPTFocusWire {
    static let directoryName = "TomatoBar-ChatGPT-Focus"
    static let pairingFile = "pairing.json"
    static let maxFileSize = 4096
    static let leaseSeconds: TimeInterval = 8 * 60 * 60
    static let requestSeconds: Int64 = 8
    static let version = 1
    static let requestCapacity = 16_384

    struct Pairing: Codable {
        let version: Int
        let key: Data
        let expires_at: Int64
    }

    struct AuthenticatedMessage: Codable {
        let body: Data
        let mac: Data
    }

    struct Request: Codable {
        let version: Int
        let request_id: String
        let issued_at: Int64
        let op: String
        let minutes: Int?
        let label: String?
        let round_id: String?
        let note: String?
    }

    struct Receipt: Codable {
        let version: Int
        let request_id: String
        let status: ChatGPTFocusOutcome
        let round_id: String?
        let remaining_seconds: Int?
    }

    enum Direction: String { case request, response }

    static func clean(_ input: String, byteLimit: Int) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.count <= byteLimit,
              !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
        return text
    }

    static func canonicalID(_ input: String) -> UUID? {
        guard input.utf8.count == 36, let id = UUID(uuidString: input), id.uuidString.lowercased() == input else { return nil }
        return id
    }

    static func epoch(_ date: Date) -> Int64 { Int64(date.timeIntervalSince1970.rounded(.down)) }

    private static func authInput(_ body: Data, direction: Direction) -> Data {
        var input = Data("tomatobar-focus-v1:\(direction.rawValue)\n".utf8)
        input.append(body)
        return input
    }

    static func pack<T: Encodable>(_ value: T, for direction: Direction, key: SymmetricKey) throws -> Data {
        let payload = try JSONEncoder().encode(value)
        let mac = HMAC<SHA256>.authenticationCode(for: authInput(payload, direction: direction), using: key)
        return try JSONEncoder().encode(AuthenticatedMessage(body: payload, mac: Data(mac)))
    }

    static func unpack(_ data: Data, for direction: Direction, key: SymmetricKey) -> Data? {
        guard data.count <= maxFileSize,
              let msg = try? JSONDecoder().decode(AuthenticatedMessage.self, from: data), msg.mac.count == 32,
              HMAC<SHA256>.isValidAuthenticationCode(msg.mac, authenticating: authInput(msg.body, direction: direction), using: key)
        else { return nil }
        return msg.body
    }
}

/// A selected, private local exchange folder pinned by descriptor. No caller-provided
/// paths, links, nested roots, or history reads.
final class ChatGPTFocusDirectory {
    private let fd: Int32

    init?(_ url: URL) {
        let flags = try? url.resourceValues(forKeys: [.volumeIsLocalKey, .isUbiquitousItemKey])
        let pathComponents = url.resolvingSymlinksInPath().pathComponents.map { $0.lowercased() }
        guard url.isFileURL, url.lastPathComponent == ChatGPTFocusWire.directoryName,
              flags?.volumeIsLocal == true, flags?.isUbiquitousItem != true,
              !pathComponents.contains("cloudstorage"), !pathComponents.contains("mobile documents")
        else { return nil }
        let dir = Darwin.open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dir >= 0 else { return nil }
        var s = stat()
        guard fstat(dir, &s) == 0, s.st_uid == getuid(), s.st_mode & 0o777 == 0o700,
              Self.hasNoExtendedACL(dir) else {
            Darwin.close(dir)
            return nil
        }
        fd = dir
    }

    deinit { Darwin.close(fd) }

    /// macOS POSIX bits alone do not describe extended access. On APFS an absent
    /// extended ACL returns ENOENT; any ACL or other error fails closed.
    private static func hasNoExtendedACL(_ fd: Int32) -> Bool {
        errno = 0
        guard let acl = acl_get_fd_np(fd, ACL_TYPE_EXTENDED) else { return errno == ENOENT }
        _ = acl_free(UnsafeMutableRawPointer(acl))
        return false
    }

    var isStillPrivate: Bool {
        var s = stat()
        return fstat(fd, &s) == 0 && s.st_uid == getuid() && s.st_mode & 0o777 == 0o700 &&
            Self.hasNoExtendedACL(fd)
    }

    private func privateFile(_ s: stat) -> Bool {
        s.st_mode & S_IFMT == S_IFREG && s.st_uid == getuid()
            && s.st_mode & 0o777 == 0o600 && s.st_nlink == 1
    }

    func read(_ name: String) -> Data? {
        let entry = openat(fd, name, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard entry >= 0 else { return nil }
        defer { Darwin.close(entry) }
        var s = stat()
        let ceiling = ChatGPTFocusWire.maxFileSize + 1
        guard fstat(entry, &s) == 0, privateFile(s), Self.hasNoExtendedACL(entry),
              s.st_size > 0, s.st_size < ceiling else { return nil }
        var bytes = [UInt8](repeating: 0, count: ceiling)
        var count = 0
        while count < ceiling {
            let n = bytes.withUnsafeMutableBytes {
                Darwin.read(entry, $0.baseAddress!.advanced(by: count), ceiling - count)
            }
            if n == 0 { break }
            if n < 0 {
                if errno == EINTR { continue }
                return nil
            }
            count += n
        }
        return count == s.st_size ? Data(bytes.prefix(count)) : nil
    }

    func publish(_ data: Data, as filename: String) -> Bool {
        guard !data.isEmpty, data.count <= ChatGPTFocusWire.maxFileSize else { return false }
        let temp = ".app-\(UUID().uuidString.lowercased()).tmp"
        let output = openat(fd, temp, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard output >= 0 else { return false }
        defer {
            Darwin.close(output)
            unlinkat(fd, temp, 0)
        }
        guard fchmod(output, 0o600) == 0, Self.hasNoExtendedACL(output) else { return false }
        let written = data.withUnsafeBytes { raw -> Bool in
            var offset = 0
            while offset < raw.count {
                let n = Darwin.write(output, raw.baseAddress!.advanced(by: offset), raw.count - offset)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { return false }
                offset += n
            }
            return true
        }
        return written && renameat(fd, temp, fd, filename) == 0
    }

    func remove(_ name: String) { unlinkat(fd, name, 0) }

    func claim(_ requestName: String, body: (Data) -> Void) {
        var before = stat()
        guard fstatat(fd, requestName, &before, AT_SYMLINK_NOFOLLOW) == 0, privateFile(before) else { return }
        let claimed = ".app-\(UUID().uuidString.lowercased()).claim"
        guard renameat(fd, requestName, fd, claimed) == 0 else { return }
        var after = stat()
        guard fstatat(fd, claimed, &after, AT_SYMLINK_NOFOLLOW) == 0, privateFile(after),
              before.st_ino == after.st_ino, before.st_dev == after.st_dev else { return }
        defer { remove(claimed) }
        if let data = read(claimed) { body(data) }
    }

    func requestNames() -> [(name: String, id: UUID)] {
        let iterator = openat(fd, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard iterator >= 0 else { return [] }
        guard let entries = fdopendir(iterator) else { Darwin.close(iterator); return [] }
        defer { closedir(entries) }
        var requests = [(String, UUID)]()
        for _ in 0..<512 {
            guard let entry = readdir(entries) else { break }
            let capacity = Int(entry.pointee.d_namlen) + 1
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: capacity) { String(validatingUTF8: $0) }
            }
            guard let name, name.hasPrefix("request-"), name.hasSuffix(".json"),
                  let id = ChatGPTFocusWire.canonicalID(String(name.dropFirst(8).dropLast(5))) else { continue }
            requests.append((name, id))
            if requests.count == 12 { break }
        }
        return requests
    }
}

final class ChatGPTFocusBridge: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var notice: String?
    private let timer: TBTimer
    private var directory: ChatGPTFocusDirectory?
    private var scopedURL: URL?
    private var key: SymmetricKey?
    private var leaseExpiresAt: Int64 = 0
    private var leaseEndsUptime: TimeInterval = 0
    private var poller: Foundation.Timer?
    private var rounds = Set<UUID>()
    private var roundsWithProgress = Set<UUID>()
    // Never evict an accepted request while this key is active, even across time changes.
    private var handledRequests: [UUID: (digest: SHA256Digest, receipt: ChatGPTFocusWire.Receipt)] = [:]

    init(timer: TBTimer) { self.timer = timer }

    deinit {
        poller?.invalidate()
        scopedURL?.stopAccessingSecurityScopedResource()
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "授权 ChatGPT 本机计时"
        panel.message = "只选择专用本机私有文件夹 TomatoBar-ChatGPT-Focus。启用后 ChatGPT 可直接启动专注，直到你停用、应用退出或 8 小时到期。"
        panel.prompt = "授权并启用"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.activate(url)
        }
    }

    /// The non-scoped mode is only passed by the dependency-injected synthetic harness.
    func activate(_ url: URL, at date: Date = Date(), requireSecurityScope: Bool = true, schedulePolling: Bool = true) {
        guard !enabled else { return }
        let didAccess = requireSecurityScope && url.startAccessingSecurityScopedResource()
        guard (!requireSecurityScope || didAccess), let target = ChatGPTFocusDirectory(url) else {
            if didAccess { url.stopAccessingSecurityScopedResource() }
            notice = "请选择名为 TomatoBar-ChatGPT-Focus、仅本人可访问（0700、无附加 ACL）的本机专用目录。"
            return
        }
        let newKey = SymmetricKey(size: .bits256)
        let expires = ChatGPTFocusWire.epoch(date.addingTimeInterval(ChatGPTFocusWire.leaseSeconds))
        let pairing = ChatGPTFocusWire.Pairing(version: ChatGPTFocusWire.version,
            key: newKey.withUnsafeBytes { Data($0) }, expires_at: expires)
        guard let bytes = try? JSONEncoder().encode(pairing), target.publish(bytes, as: ChatGPTFocusWire.pairingFile) else {
            if didAccess { url.stopAccessingSecurityScopedResource() }
            notice = "无法写入本机配对，计时权限未开启。"
            return
        }
        directory = target
        scopedURL = didAccess ? url : nil
        key = newKey
        leaseExpiresAt = expires
        leaseEndsUptime = ProcessInfo.processInfo.systemUptime + ChatGPTFocusWire.leaseSeconds
        enabled = true
        notice = "ChatGPT 本机计时已开启，最多 8 小时。不会共享任务或历史。"
        if schedulePolling {
            let wakeup = Foundation.Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.poll() }
            wakeup.tolerance = 0.15
            RunLoop.main.add(wakeup, forMode: .common)
            poller = wakeup
        }
    }

    func disable(timedOut: Bool = false) {
        poller?.invalidate()
        poller = nil
        // Revoke in memory first. Failure to remove the capability leaves a dead credential.
        let oldKey = key
        key = nil
        if let directory, let oldKey, let data = directory.read(ChatGPTFocusWire.pairingFile),
           let pairing = try? JSONDecoder().decode(ChatGPTFocusWire.Pairing.self, from: data),
           oldKey.withUnsafeBytes({ Data($0) }) == pairing.key {
            directory.remove(ChatGPTFocusWire.pairingFile)
        }
        directory = nil
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = nil
        rounds.removeAll()
        roundsWithProgress.removeAll()
        handledRequests.removeAll()
        enabled = false
        notice = timedOut ? "本机计时授权已到期。已启动的专注不会停止。" : "已停用 ChatGPT 本机计时；已启动的专注不会停止。"
    }

    private func mayProcess(_ directory: ChatGPTFocusDirectory, at wallTime: Int64) -> Bool {
        enabled && directory.isStillPrivate && wallTime < leaseExpiresAt &&
            ProcessInfo.processInfo.systemUptime < leaseEndsUptime
    }

    func poll(at injectedTime: Date? = nil) {
        guard enabled, let directory, let key else { return }
        guard mayProcess(directory, at: ChatGPTFocusWire.epoch(injectedTime ?? Date())) else {
            disable(timedOut: true)
            return
        }
        for entry in directory.requestNames() {
            var pairingInvalidated = false
            directory.claim(entry.name) { data in
                guard let payload = ChatGPTFocusWire.unpack(data, for: .request, key: key),
                      let request = try? JSONDecoder().decode(ChatGPTFocusWire.Request.self, from: payload),
                      request.version == ChatGPTFocusWire.version,
                      ChatGPTFocusWire.canonicalID(request.request_id) == entry.id
                else { return }
                let digest = SHA256.hash(data: payload)
                // Fresh wall + uptime checks per request, after file I/O and authentication.
                let now = ChatGPTFocusWire.epoch(injectedTime ?? Date())
                guard mayProcess(directory, at: now) else { pairingInvalidated = true; return }
                let result: ChatGPTFocusWire.Receipt
                if request.issued_at < now - ChatGPTFocusWire.requestSeconds || request.issued_at > now + 1 {
                    result = receipt(request, outcome: .expired)
                } else {
                    if let old = handledRequests[entry.id] {
                        result = old.digest == digest ? old.receipt : receipt(request, outcome: .invalid)
                    } else if handledRequests.count >= ChatGPTFocusWire.requestCapacity {
                        result = receipt(request, outcome: .capacityReached)
                    } else {
                        result = perform(request)
                        handledRequests[entry.id] = (digest, result)
                    }
                }
                guard let encoded = try? ChatGPTFocusWire.pack(result, for: .response, key: key) else { return }
                _ = directory.publish(encoded, as: "receipt-\(request.request_id).json")
            }
            if pairingInvalidated { disable(timedOut: true); return }
        }
    }

    private func receipt(_ request: ChatGPTFocusWire.Request, outcome: ChatGPTFocusOutcome,
                         round: UUID? = nil, remaining: Int? = nil) -> ChatGPTFocusWire.Receipt {
        .init(version: ChatGPTFocusWire.version, request_id: request.request_id, status: outcome,
              round_id: round?.uuidString.lowercased(), remaining_seconds: remaining)
    }

    private func perform(_ request: ChatGPTFocusWire.Request) -> ChatGPTFocusWire.Receipt {
        switch request.op {
        case "start_focus":
            guard request.round_id == nil, request.note == nil, let minutes = request.minutes, let label = request.label,
                  let id = ChatGPTFocusWire.canonicalID(request.request_id) else { return receipt(request, outcome: .invalid) }
            let result = timer.startAssistantFocus(id: id, minutes: minutes, label: label)
            if result == .started {
                rounds.insert(id)
                return receipt(request, outcome: result, round: id, remaining: minutes * 60)
            }
            return receipt(request, outcome: result)
        case "focus_status", "record_progress":
            guard request.minutes == nil, request.label == nil, let idText = request.round_id,
                  let id = ChatGPTFocusWire.canonicalID(idText) else { return receipt(request, outcome: .invalid) }
            guard rounds.contains(id) else { return receipt(request, outcome: .unknownRound) }
            if request.op == "focus_status" {
                guard request.note == nil else { return receipt(request, outcome: .invalid) }
                let (outcome, remaining) = timer.assistantFocusStatus(id: id)
                return receipt(request, outcome: outcome, round: id, remaining: remaining)
            }
            guard let note = request.note else { return receipt(request, outcome: .invalid) }
            let result: ChatGPTFocusOutcome = roundsWithProgress.contains(id)
                ? .alreadyRecorded : timer.recordAssistantProgress(id: id, note: note)
            if result == .recorded || result == .alreadyRecorded { roundsWithProgress.insert(id) }
            return receipt(request, outcome: result, round: id)
        default:
            return receipt(request, outcome: .invalid)
        }
    }
}

struct ChatGPTFocusSettings: View {
    @ObservedObject var bridge: ChatGPTFocusBridge
    @State private var showConsent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ChatGPT 本机计时").font(.headline)
            Text("仅限本机插件。允许直接开始 1–120 分钟专注、查询本次配对启动的倒计时，并在正常完成后保存一条进度。不会读取其他专注或任务。")
                .font(.caption).foregroundColor(Garden.muted)
            if let notice = bridge.notice { Text(notice).font(.caption).foregroundColor(Garden.muted) }
            if bridge.enabled {
                Button("停用 ChatGPT 本机计时") { bridge.disable() }
            } else {
                Button("授权 ChatGPT 本机计时…") { showConsent = true }
                    .confirmationDialog("允许 ChatGPT 在此 Mac 直接启动 TomatoBar 专注？", isPresented: $showConsent) {
                        Button("继续并选择专用目录") { bridge.chooseFolder() }
                        Button("取消", role: .cancel) {}
                    } message: {
                        Text("开启后不再逐次弹窗。你可以随时停用；退出 TomatoBar 或满 8 小时自动失效。只授权你建立的本机私有目录，不选云盘。同一 Mac 账户内能读到配对凭证的软件也可能使用此权限。")
                    }
            }
        }
    }
}
