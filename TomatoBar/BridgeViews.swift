import SwiftUI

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

    private func formatTags(_ tags: [String]) -> String {
        tags.isEmpty ? "无标签" : tags.map { "#\($0)" }.joined(separator: " ")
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
                Text(opTitle(env.op))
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

            proposalDetails(item)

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

    @ViewBuilder
    private func proposalDetails(_ item: PendingBridgeItem) -> some View {
        switch item.proposal.envelope.payload {
        case let .syncTasks(_, version, _, _):
            if let diff = item.proposal.syncDiff {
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
                                get: { perItemChoices[item.id]?[upd.newItem.externalID] ?? .applyIncoming },
                                set: { choice in
                                    var map = perItemChoices[item.id] ?? [:]
                                    map[upd.newItem.externalID] = choice
                                    perItemChoices[item.id] = map
                                }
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
            if let existing = item.proposal.affectedFieldSnapshots.first {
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
                        get: { perItemChoices[item.id]?[task.externalID] ?? .applyIncoming },
                        set: { choice in
                            var map = perItemChoices[item.id] ?? [:]
                            map[task.externalID] = choice
                            perItemChoices[item.id] = map
                        }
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
            if let existing = item.proposal.affectedFieldSnapshots.first {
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
                if let linked = item.proposal.affectedFieldSnapshots.first {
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
                if let linked = item.proposal.affectedFieldSnapshots.first {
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
                Text("确认后默认存为 🔒 仅本地，不会自动回传给 Muse。")
                    .font(.caption2)
                    .foregroundColor(Garden.muted)
            }
        }
    }

    private func opTitle(_ op: BridgeOperation) -> String {
        switch op {
        case .syncTasks: return "计划任务完整同步"
        case .upsertTask: return "单条任务更新"
        case .archiveTask: return "单条任务归档"
        case .proposeManualSession: return "忘开计时补录提案"
        case .proposeReflection: return "成果笔记提案"
        }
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

            Text("TomatoBar 仅使用您选定的同步目录；Meta Muse 持有的完全磁盘访问权限（FDA）是独立的系统级宽授权。关闭或清理本地导出可停止后续披露并删除本地文件，但无法收回此前已被 Muse 读入云端的数据。")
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
