import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct BridgePendingBanner: View {
    @ObservedObject var bridge: BridgeCoordinator
    let isStorageLocked: Bool
    let onOpenReview: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let err = bridge.bridgeError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(Garden.red)
                    Text(err)
                        .font(.caption)
                        .foregroundColor(Garden.red)
                    Spacer()
                    Button("前往桥接设置", action: onOpenSettings)
                        .font(.caption)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Garden.red.opacity(0.08))
                .cornerRadius(Garden.cornerMedium)
            }
            if !bridge.pendingProposals.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .foregroundColor(Garden.red)
                    Text("Muse 有 \(bridge.pendingProposals.count) 项待确认更新（需您预览并确认后才会写入本地记录）")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Garden.ink)
                    Spacer()
                    Button("预览并确认", action: onOpenReview)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(isStorageLocked || !bridge.config.bridgeEnabled || bridge.isMetadataCorrupt)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Garden.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: Garden.cornerMedium)
                        .stroke(Garden.red.opacity(0.35), lineWidth: 1)
                )
                .cornerRadius(Garden.cornerMedium)
            }
        }
    }
}

struct BridgePopoverHintBar: View {
    @ObservedObject var bridge: BridgeCoordinator
    let onOpenMainWindow: () -> Void

    var body: some View {
        if !bridge.pendingProposals.isEmpty {
            Button(action: onOpenMainWindow) {
                HStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 11))
                        .foregroundColor(Garden.red)
                    Text("主窗口有 \(bridge.pendingProposals.count) 项待确认 Muse 更新")
                        .font(.caption.weight(.medium))
                        .foregroundColor(Garden.ink)
                    Spacer()
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 11))
                        .foregroundColor(Garden.muted)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Garden.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: Garden.cornerSmall)
                        .stroke(Garden.line, lineWidth: 1)
                )
                .cornerRadius(Garden.cornerSmall)
            }
            .buttonStyle(.plain)
        }
    }
}

struct BridgeProposalReviewSheet: View {
    @ObservedObject var bridge: BridgeCoordinator
    @ObservedObject var timer: TBTimer
    let onClose: () -> Void

    @State private var perItemChoices: [UUID: [String: BridgeConflictChoice]] = [:]

    private var actionsDisabled: Bool {
        timer.storageError != nil || !bridge.config.bridgeEnabled || bridge.isMetadataCorrupt
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Muse 待确认提案预览")
                    .font(.system(size: 18, weight: .semibold))
                Spacer()
                Button("刷新收件箱") { bridge.scanInbox() }
                    .font(.caption)
                    .disabled(actionsDisabled)
                Button("完成", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }

            Text("所有外部提案仅在您亲手点击「确认应用」后写入 sessions.json；纯本地任务、已完成状态与既有历史均受保护。")
                .font(.caption)
                .foregroundColor(Garden.muted)

            if bridge.pendingProposals.isEmpty {
                VStack(spacing: 8) {
                    Text("当前没有待确认的 Muse 提案")
                        .font(.system(size: 14, weight: .medium))
                    Text("可先保留本地使用，或在设置页查看同步目录与导出范围。")
                        .font(.caption)
                        .foregroundColor(Garden.muted)
                }
                .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(bridge.pendingProposals) { item in
                            proposalCard(item)
                        }
                    }
                }
                .frame(maxHeight: 380)
            }
        }
        .padding(22)
        .frame(width: 560)
        .background(Garden.paper)
        .foregroundColor(Garden.ink)
        .accentColor(Garden.redFill)
        .onChange(of: bridge.pendingProposals.map(\.id)) { activeIDs in
            let valid = Set(activeIDs)
            perItemChoices = perItemChoices.filter { valid.contains($0.key) }
        }
    }

    @ViewBuilder
    private func proposalCard(_ item: PendingBridgeItem) -> some View {
        let env = item.proposal.envelope
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(bridgeOperationTitle(env.op))
                    .font(.system(size: 14, weight: .semibold))
                Text(item.fileName)
                    .font(.caption2)
                    .foregroundColor(Garden.muted)
                Spacer()
                if let scope = item.proposal.scope {
                    Text("scope: \(scope)")
                        .font(.caption2)
                        .foregroundColor(Garden.muted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Garden.chipMutedBackground)
                        .cornerRadius(4)
                }
            }

            if let notice = item.staleRefreshNotice {
                Text(notice)
                    .font(.caption)
                    .foregroundColor(Garden.red)
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Garden.red.opacity(0.08))
                    .cornerRadius(4)
            }

            BridgeProposalDetails(
                proposal: item.proposal,
                choices: Binding(
                    get: { perItemChoices[item.id] ?? [:] },
                    set: { perItemChoices[item.id] = $0 }
                )
            )

            HStack {
                Text("sha256: \(String(item.proposal.localComputedContentHash.prefix(12)))… · localRev \(item.proposal.expectedLocalRevision)")
                    .font(.caption2.monospaced())
                    .foregroundColor(Garden.muted)
                Spacer()
                Button("拒绝此提案") {
                    bridge.rejectPendingItem(id: item.id)
                }
                .buttonStyle(.bordered)
                .disabled(actionsDisabled)

                Button("确认应用") {
                    _ = bridge.confirmPendingItem(id: item.id, userChoices: perItemChoices[item.id])
                }
                .buttonStyle(.borderedProminent)
                .disabled(actionsDisabled)
            }
        }
        .padding(12)
        .background(Garden.surface)
        .overlay(
            RoundedRectangle(cornerRadius: Garden.cornerMedium)
                .stroke(Garden.line, lineWidth: 1)
        )
        .cornerRadius(Garden.cornerMedium)
    }

}

private struct BridgeProposalDetails: View {
    let proposal: BridgePendingProposal
    @Binding var choices: [String: BridgeConflictChoice]

    private func formatTags(_ tags: [String]) -> String {
        tags.isEmpty ? "无标签" : tags.map { "#\($0)" }.joined(separator: " ")
    }

    var body: some View {
        switch proposal.envelope.payload {
        case let .syncTasks(_, version, _, _):
            if let diff = proposal.syncDiff {
                VStack(alignment: .leading, spacing: 6) {
                    Text("快照版本 v\(version) · 新增 \(diff.added.count) 项 · 变更 \(diff.updated.count) 项 · 非破坏性归档 \(diff.archived.count) 项 · 本机纯本地任务 \(diff.localUntouchedCount) 项原样保留")
                        .font(.caption)
                        .foregroundColor(Garden.muted)

                    ForEach(diff.added, id: \.externalID) { added in
                        Text("+ 新增：\(added.title) \(added.tags.map { "#\($0)" }.joined(separator: " "))")
                            .font(.caption)
                    }
                    ForEach(diff.updated, id: \.todoID) { upd in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("↻ 原：\(upd.oldTitle) · \(formatTags(upd.oldTags))")
                                    .font(.caption2)
                                    .foregroundColor(Garden.muted)
                                Text("   新：\(upd.newItem.title) · \(formatTags(upd.newItem.tags))")
                                    .font(.caption)
                                if upd.wasArchivedBySync {
                                    Text("   状态：已从计划归档 → 采用建议将恢复至待办（保留本地则维持已归档）")
                                        .font(.caption2)
                                        .foregroundColor(Garden.red)
                                }
                            }
                            Spacer()
                            Picker("", selection: Binding(
                                get: { choices[upd.newItem.externalID] ?? .applyIncoming },
                                set: { choices[upd.newItem.externalID] = $0 }
                            )) {
                                Text("采用建议").tag(BridgeConflictChoice.applyIncoming)
                                Text("保留本地").tag(BridgeConflictChoice.keepLocal)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 150)
                        }
                    }
                    ForEach(diff.archived, id: \.todoID) { arch in
                        Text("⊟ 移出待办（保留历史时长与完成状态）：\(arch.title)")
                            .font(.caption)
                            .foregroundColor(Garden.muted)
                    }
                }
            }

        case let .upsertTask(_, task):
            if let existing = proposal.affectedFieldSnapshots.first {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("↻ 原：\(existing.title) · \(formatTags(existing.tags))")
                            .font(.caption2)
                            .foregroundColor(Garden.muted)
                        Text("   新：\(task.title) · \(formatTags(task.tags)) (\(task.externalID))")
                            .font(.caption)
                        if existing.isArchivedBySync {
                            Text("   状态：已从计划归档 → 采用建议将恢复至待办（保留本地则维持已归档）")
                                .font(.caption2)
                                .foregroundColor(Garden.red)
                        }
                    }
                    Spacer()
                    Picker("", selection: Binding(
                        get: { choices[task.externalID] ?? .applyIncoming },
                        set: { choices[task.externalID] = $0 }
                    )) {
                        Text("采用建议").tag(BridgeConflictChoice.applyIncoming)
                        Text("保留本地").tag(BridgeConflictChoice.keepLocal)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 150)
                }
            } else {
                Text("+ 新增任务「\(task.title)」 \(formatTags(task.tags)) (\(task.externalID))")
                    .font(.caption)
            }

        case let .archiveTask(_, externalID):
            if let existing = proposal.affectedFieldSnapshots.first {
                Text("非破坏性归档任务「\(existing.title)」(\(externalID))，历史记录保持原样")
                    .font(.caption)
            } else {
                Text("非破坏性归档任务 (\(externalID))，历史记录保持原样")
                    .font(.caption)
            }

        case let .proposeManualSession(title, dayKey, tz, minutes, isEstimated, tags, _, todoExternalID):
            VStack(alignment: .leading, spacing: 2) {
                Text("补录「\(title)」· \(dayKey) · \(minutes) 分钟\(isEstimated ? "（估计）" : "")")
                    .font(.caption.weight(.medium))
                if !tags.isEmpty {
                    Text("标签：\(formatTags(tags))")
                        .font(.caption2)
                        .foregroundColor(Garden.muted)
                }
                if let linked = proposal.affectedFieldSnapshots.first {
                    Text("关联任务：\(linked.title)")
                        .font(.caption2)
                        .foregroundColor(Garden.muted)
                } else if let todoExternalID {
                    Text("关联任务：当前本地未找到唯一匹配项（\(todoExternalID)），确认后将以无关联任务落库")
                        .font(.caption2)
                        .foregroundColor(Garden.red)
                }
                Text("仅按分钟数入账（不编造起止钟点，时区 \(tz)）")
                    .font(.caption2)
                    .foregroundColor(Garden.muted)
            }

        case let .proposeReflection(dayKey, takeaway, blocker, moodTag, _, todoExternalID):
            VStack(alignment: .leading, spacing: 2) {
                Text("笔记「\(takeaway)」(\(dayKey))")
                    .font(.caption.weight(.medium))
                if let linked = proposal.affectedFieldSnapshots.first {
                    Text("关联任务：\(linked.title)")
                        .font(.caption2)
                        .foregroundColor(Garden.muted)
                } else if let todoExternalID {
                    Text("关联任务：当前本地未找到唯一匹配项（\(todoExternalID)），确认后将以无关联任务落库")
                        .font(.caption2)
                        .foregroundColor(Garden.red)
                }
                if let blocker {
                    Text("卡点：\(blocker)")
                        .font(.caption2)
                        .foregroundColor(Garden.muted)
                }
                if let moodTag {
                    Text("状态：\(moodTag)")
                        .font(.caption2)
                        .foregroundColor(Garden.muted)
                }
                Text("确认后默认存为 🔒 仅本地，不会自动回传给助手。")
                    .font(.caption2)
                    .foregroundColor(Garden.muted)
            }
        }
    }

}

private func bridgeOperationTitle(_ op: BridgeOperation) -> String {
    switch op {
    case .syncTasks: return "计划任务完整同步"
    case .upsertTask: return "单条任务更新"
    case .archiveTask: return "单条任务归档"
    case .proposeManualSession: return "忘开计时补录提案"
    case .proposeReflection: return "成果笔记提案"
    }
}

/// Opt-in manual transport for native chat clients without local MCP support.
struct ManualAssistantBridgeSheet: View {
    @StateObject private var review: ManualBridgeReview
    @State private var showingFilePicker = false
    @State private var choices: [String: BridgeConflictChoice] = [:]
    @State private var sharePreview: String?
    @State private var copiedMessage: String?
    let onClose: () -> Void

    init(timer: TBTimer, onClose: @escaping () -> Void) {
        _review = StateObject(wrappedValue: ManualBridgeReview(timer: timer))
        self.onClose = onClose
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("助手提案 · 手动交接").font(.title2)
                Spacer()
                Button("完成", action: onClose).keyboardShortcut(.cancelAction)
            }
            Picker("提案来源", selection: Binding(
                get: { review.provider },
                set: { next in
                    review.selectProvider(next)
                    sharePreview = nil
                    copiedMessage = nil
                }
            )) {
                ForEach(ManualBridgeProvider.allCases) { provider in
                    Text(provider.title).tag(provider)
                }
            }
            .pickerStyle(.segmented)
            Text("从聊天里复制一条 JSON 或选取一个文件，先看预览，再确认。所选来源只是本机归属标签，不证明 JSON 由该服务生成。TomatoBar 不会读取你的聊天或自动发送任何数据。")
                .font(.caption)
                .foregroundColor(Garden.muted)

            TextEditor(text: $review.draft)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 100, maxHeight: 150)
                .accessibilityLabel("提案 JSON")
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Garden.cardBorder))
            HStack {
                Button("复制提案格式") { copy(recipe, message: "已复制格式说明（不含你的数据）。") }
                Button("选择 JSON 文件…") { showingFilePicker = true }
                Button("生成预览") { review.preview() }.buttonStyle(.bordered)
            }

            if let proposal = review.pending {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(review.provider.title) · \(bridgeOperationTitle(proposal.envelope.op))")
                            .font(.headline)
                        BridgeProposalDetails(proposal: proposal, choices: $choices)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 190)
                HStack {
                    Button("放弃预览") { review.discard() }
                    Spacer()
                    Button("确认应用") { review.confirm(id: proposal.id, choices: choices) }
                        .buttonStyle(.borderedProminent)
                }
            }
            if let message = review.message {
                Text(message).font(.caption).textSelection(.enabled)
            }
            if let receipt = review.receipt, let value = encodeJSON(receipt) {
                Button("复制处理回执") { copy(value, message: "已复制回执（不含本地标识或摘要指纹）。") }
            }

            Divider()
            Text("可选分享：只生成此来源的任务标题、外部编号和状态。不包含其他助手、专注记录、标签或笔记。粘贴到聊天会把这些字段发给该服务。")
                .font(.caption)
                .foregroundColor(Garden.muted)
            Button("预览可分享任务") {
                sharePreview = review.tasksExport().flatMap(encodeJSON)
                if sharePreview == nil { copiedMessage = "存储不可用，未生成分享预览。" }
            }
            if let sharePreview {
                ScrollView {
                    Text(sharePreview).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 95)
                Button("复制这份任务快照") { copy(sharePreview, message: "已复制你预览的这份任务快照。") }
            }
            if let copiedMessage { Text(copiedMessage).font(.caption).foregroundColor(Garden.muted) }
        }
        .padding(22)
        .frame(width: 590)
        .background(Garden.paper)
        .foregroundColor(Garden.ink)
        .accentColor(Garden.redFill)
        .fileImporter(isPresented: $showingFilePicker, allowedContentTypes: [.json]) { result in
            switch result {
            case let .success(url): review.loadSelectedFile(url)
            case .failure: copiedMessage = "未能打开所选文件。"
            }
        }
        .onChange(of: review.pending?.id) { _ in
            choices = [:]
            sharePreview = nil
        }
    }

    private var recipe: String {
        """
        请仅输出一个 JSON 对象，不要 Markdown 围栏。使用 schema_version=1、source="\(review.provider.rawValue)"、created_at（当前 UTC ISO 8601，含 Z）、唯一 idempotency_key。任务作用域为 daily_study_plan。
        - op=upsert_task：scope、external_id、title，可选 tags 字符串数组。
        - op=archive_task：scope、external_id，仅将本来源任务移出待办。
        - op=sync_tasks：scope、正整数 snapshot_version、is_complete_snapshot=true、非空 tasks（每项 external_id/title，可选 tags）。只用于你明确要求的完整替换计划。
        - op=propose_manual_session：title、occurred_day（YYYY-MM-DD）、time_zone（IANA）、recorded_minutes（1 至 600 整数）、is_estimated（布尔）；可选 tags。只有用户给出时长才提议。
        - op=propose_reflection：day_key（YYYY-MM-DD）、takeaway；可选 blocker、mood_tag。补录/笔记若关联任务，额外提供 scope 和 todo_external_id。
        只生成提案，不宣称已操作 TomatoBar。不要索要原始记录或私人日志。
        """
    }

    private func encodeJSON<T: Encodable>(_ value: T) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) }
    }

    private func copy(_ value: String, message: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        copiedMessage = pasteboard.setString(value, forType: .string) ? message : "无法写入剪贴板。"
    }
}

struct BridgeSettingsSection: View {
    @ObservedObject var bridge: BridgeCoordinator
    @ObservedObject var timer: TBTimer

    @State private var acknowledgeDisclosure = false

    var body: some View {
        let diag = bridge.localScopeDiagnostics()
        VStack(alignment: .leading, spacing: 10) {
            Text("Muse 受控目录桥接（可选 · 默认关闭）")
                .font(.system(size: 14, weight: .semibold))

            Text("TomatoBar 仅使用您选定的同步目录；Meta Muse 持有的完全磁盘访问权限（FDA）是独立的系统级宽授权。停用只停止本版后续发布，清理仅删除当前目录的应用导出。请先退出所有旧版并核查旧目录残留；无法收回已被 Muse 读入云端的数据。")
                .font(.caption)
                .foregroundColor(Garden.muted)

            HStack(spacing: 8) {
                Text(bridge.config.displayFolderPath ?? "尚未选择目录（推荐 ~/Documents/TomatoBar-Muse-Sync/）")
                    .font(.caption)
                    .foregroundColor(bridge.config.displayFolderPath == nil ? Garden.muted : Garden.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("选择目录…") {
                    bridge.chooseSyncDirectory()
                }
                .font(.caption)
                if bridge.hasDirectoryConfigured {
                    Button("Finder") {
                        bridge.openDirectoryInFinder()
                    }
                    .font(.caption)
                }
            }

            if bridge.hasDirectoryConfigured && !bridge.config.privacyDisclosureAcknowledged {
                Toggle("我已知悉：允许导出的字段被 Muse 读取后将进入 Meta 云端上下文", isOn: $acknowledgeDisclosure)
                    .font(.caption)
            }

            Toggle("启用 Muse 受控目录桥接", isOn: Binding(
                get: { bridge.config.bridgeEnabled },
                set: { next in
                    bridge.setBridgeEnabled(next, acknowledgeDisclosure: acknowledgeDisclosure || bridge.config.privacyDisclosureAcknowledged)
                }
            ))
            .disabled(!bridge.hasDirectoryConfigured || (!bridge.config.privacyDisclosureAcknowledged && !acknowledgeDisclosure) || bridge.isMetadataCorrupt)

            Toggle("允许导出近 14 天会话摘要（recent_sessions.json，默认关闭）", isOn: Binding(
                get: { bridge.config.exportRecentSessions },
                set: { bridge.setExportRecentSessions($0) }
            ))
            .font(.system(size: 12.5))
            .disabled(!bridge.config.bridgeEnabled || bridge.isMetadataCorrupt)

            Text("本地导出范围：授权作用域 \(diag.authorizedScopes.joined(separator: ", ")) · 授权任务 \(diag.authorizedTaskCount) 项 · 纯本地任务 \(diag.excludedLocalTaskCount) 项（默认排除）· 已选共享笔记 \(diag.sharedReflectionsCount) 条")
                .font(.caption2)
                .foregroundColor(Garden.muted)

            HStack(spacing: 8) {
                Button("刷新本地快照并检查收件箱") {
                    bridge.manualRefreshSnapshotAndScan()
                }
                .font(.caption)
                .disabled(!bridge.config.bridgeEnabled || timer.storageError != nil)

                Button("停止发布并清理本地 exports/") {
                    bridge.stopAndClearLocalExports()
                }
                .font(.caption)
                .disabled(!bridge.hasDirectoryConfigured)
            }

            if let err = bridge.bridgeError {
                Text(err)
                    .font(.caption2)
                    .foregroundColor(Garden.red)
            } else if let notice = bridge.statusNotice {
                Text(notice)
                    .font(.caption2)
                    .foregroundColor(Garden.muted)
            }
        }
    }
}
