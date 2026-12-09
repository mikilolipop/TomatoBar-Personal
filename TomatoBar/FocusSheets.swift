import SwiftUI

enum ManualBackfillMode: String, CaseIterable, Identifiable {
    case durationOnly = "按分钟数"
    case exactRange = "精确起止"
    var id: String { rawValue }
}

struct ManualBackfillSheet: View {
    @ObservedObject var timer: TBTimer
    let initialDate: Date
    let initialTodoID: UUID?
    let onClose: () -> Void

    @State private var mode: ManualBackfillMode = .durationOnly
    @State private var selectedTodoID: UUID?
    @State private var name = ""
    @State private var didManuallyEditName = false
    @State private var tagsText = ""
    @State private var occurredDate: Date
    @State private var minutes = 30
    @State private var isEstimated = true
    @State private var startTime: Date
    @State private var endTime: Date
    @State private var endNextDay = false
    @State private var errorMessage: String?

    private let presetMinutes = [15, 25, 30, 45, 60, 90]

    init(timer: TBTimer, initialDate: Date = Date(), initialTodoID: UUID? = nil, onClose: @escaping () -> Void) {
        self.timer = timer
        self.initialDate = initialDate
        self.initialTodoID = initialTodoID
        self.onClose = onClose
        let initialTodo = initialTodoID.flatMap { id in timer.state.todos.first { $0.id == id } }
        let cal = Calendar.current
        let noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: initialDate) ?? initialDate
        _selectedTodoID = State(initialValue: initialTodo?.id)
        _name = State(initialValue: initialTodo?.title ?? "")
        _tagsText = State(initialValue: initialTodo?.tags.joined(separator: " ") ?? "")
        _occurredDate = State(initialValue: initialDate)
        _startTime = State(initialValue: cal.date(byAdding: .minute, value: -30, to: noon) ?? noon)
        _endTime = State(initialValue: noon)
    }

    private var occurredDayKey: String {
        FocusRecord.dayKey(for: occurredDate)
    }

    private var parsedTags: [String]? {
        let raw = tagsText
            .split { $0 == " " || $0 == "," || $0 == "，" || $0 == "#" }
            .map(String.init)
        let normalized = FocusRecord.normalizedTags(raw)
        return normalized.isEmpty ? nil : normalized
    }

    private func combinedDate(day: Date, time: Date, addDay: Bool = false) -> Date {
        let cal = Calendar.current
        var dc = cal.dateComponents([.year, .month, .day], from: day)
        let tc = cal.dateComponents([.hour, .minute], from: time)
        dc.hour = tc.hour
        dc.minute = tc.minute
        dc.second = 0
        let base = cal.date(from: dc) ?? day
        return addDay ? (cal.date(byAdding: .day, value: 1, to: base) ?? base) : base
    }

    private var computedStartDate: Date {
        combinedDate(day: occurredDate, time: startTime)
    }

    private var computedEndDate: Date {
        combinedDate(day: occurredDate, time: endTime, addDay: endNextDay)
    }

    private var exactSeconds: TimeInterval {
        computedEndDate.timeIntervalSince(computedStartDate)
    }

    private var overlaps: [FocusOverlapInfo] {
        guard mode == .exactRange, exactSeconds > 0 else { return [] }
        return timer.overlappingTimedRecords(start: computedStartDate, end: computedEndDate)
    }

    private var similarCandidates: [FocusRecord] {
        guard mode == .durationOnly else { return [] }
        return timer.similarDurationOnlyCandidates(occurredDayKey: occurredDayKey, todoID: selectedTodoID, name: name)
    }

    private var canSubmit: Bool {
        guard timer.storageError == nil else { return false }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if mode == .durationOnly {
            return (1...600).contains(minutes)
        } else {
            return exactSeconds >= 60 && exactSeconds <= 36_000
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("手动补录专注")
                    .font(.system(size: 17, weight: .semibold))
                Spacer()
                Button("取消", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }

            Picker("补录方式", selection: $mode) {
                ForEach(ManualBackfillMode.allCases) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: 6) {
                Text("关联任务")
                    .font(.caption)
                    .foregroundColor(Garden.muted)
                Picker("关联任务", selection: $selectedTodoID) {
                    Text("不关联任务（自由补录）").tag(UUID?.none)
                    ForEach(timer.state.todos) { todo in
                        let suffix = todo.isArchivedBySync ? "（已归档）" : (todo.isCompleted ? "（已完成）" : "")
                        Text("\(todo.title)\(suffix)").tag(UUID?.some(todo.id))
                    }
                }
                .labelsHidden()
                .onChange(of: selectedTodoID) { newID in
                    if let newID, let todo = timer.state.todos.first(where: { $0.id == newID }) {
                        if !didManuallyEditName || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            name = todo.title
                            didManuallyEditName = false
                        }
                        if tagsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !todo.tags.isEmpty {
                            tagsText = todo.tags.joined(separator: " ")
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("学习内容")
                    .font(.caption)
                    .foregroundColor(Garden.muted)
                TextField("例如：复习定积分换元法", text: Binding(
                    get: { name },
                    set: {
                        name = $0
                        didManuallyEditName = true
                    }
                ))
                .textFieldStyle(.roundedBorder)
                .disabled(timer.storageError != nil)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("标签（空格或逗号分隔，首标签为主分类）")
                    .font(.caption)
                    .foregroundColor(Garden.muted)
                TextField("例如：数学 期中复习", text: $tagsText)
                    .textFieldStyle(.roundedBorder)
                    .disabled(timer.storageError != nil)
            }

            if mode == .durationOnly {
                DatePicker("发生日期", selection: $occurredDate, displayedComponents: .date)
                    .disabled(timer.storageError != nil)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("投入时长（分钟）")
                            .font(.caption)
                            .foregroundColor(Garden.muted)
                        Spacer()
                        Stepper("\(minutes) 分钟", value: $minutes, in: 1...600, step: 5)
                            .disabled(timer.storageError != nil)
                    }
                    HStack(spacing: 6) {
                        ForEach(presetMinutes, id: \.self) { preset in
                            Button("\(preset)分") {
                                minutes = preset
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(timer.storageError != nil)
                        }
                    }
                }

                Toggle("标记为估计时长", isOn: $isEstimated)
                    .font(.system(size: 13))
                    .disabled(timer.storageError != nil)

                Text("不编造起止钟点，只记实际发生日期与时长，计入当日/周总计并单列于小时块下方。")
                    .font(.caption)
                    .foregroundColor(Garden.muted)

                if !similarCandidates.isEmpty {
                    Text("提示：\(occurredDayKey) 已有 \(similarCandidates.count) 条同名或同任务仅时长补录，确认并非重复录入。")
                        .font(.caption)
                        .foregroundColor(Garden.red)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Garden.red.opacity(0.08))
                        .cornerRadius(Garden.cornerSmall)
                }
            } else {
                DatePicker("发生日期", selection: $occurredDate, displayedComponents: .date)
                    .disabled(timer.storageError != nil)
                HStack(spacing: 12) {
                    DatePicker("开始", selection: $startTime, displayedComponents: .hourAndMinute)
                        .disabled(timer.storageError != nil)
                    DatePicker("结束", selection: $endTime, displayedComponents: .hourAndMinute)
                        .disabled(timer.storageError != nil)
                }
                HStack {
                    Toggle("次日结束（跨午夜）", isOn: $endNextDay)
                        .font(.caption)
                        .disabled(timer.storageError != nil)
                    Spacer()
                    if exactSeconds >= 60 {
                        Text("计算时长：\(focusDuration(exactSeconds))")
                            .font(.caption.weight(.medium))
                            .foregroundColor(Garden.ink)
                    } else {
                        Text("结束需晚于开始至少 1 分钟")
                            .font(.caption)
                            .foregroundColor(Garden.red)
                    }
                }

                if !overlaps.isEmpty {
                    let overlapNames = overlaps.map { "\($0.recordName)（重叠 \(max(1, Int($0.overlapSeconds / 60))) 分）" }.joined(separator: "、")
                    Text("时段重叠提醒：与已有计时「\(overlapNames)」重叠，确认后仍可写入。")
                        .font(.caption)
                        .foregroundColor(Garden.red)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Garden.red.opacity(0.08))
                        .cornerRadius(Garden.cornerSmall)
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundColor(Garden.red)
            }

            HStack(spacing: 10) {
                Button("取消", action: onClose)
                    .buttonStyle(GardenSecondaryButtonStyle())
                Button("确认补录") {
                    submit()
                }
                .buttonStyle(GardenPrimaryButtonStyle())
                .disabled(!canSubmit)
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(Garden.paper)
        .foregroundColor(Garden.ink)
        .accentColor(Garden.redFill)
    }

    private func submit() {
        let error: String?
        if mode == .durationOnly {
            error = timer.addDurationOnlyBackfill(
                name: name,
                occurredDayKey: occurredDayKey,
                minutes: minutes,
                tags: parsedTags,
                todoID: selectedTodoID,
                isEstimated: isEstimated
            )
        } else {
            error = timer.addTimedBackfill(
                name: name,
                startedAt: computedStartDate,
                endedAt: computedEndDate,
                tags: parsedTags,
                todoID: selectedTodoID,
                isEstimated: false
            )
        }
        if let error {
            errorMessage = error
        } else {
            onClose()
        }
    }
}

struct ReflectionEditorSheet: View {
    @ObservedObject var timer: TBTimer
    let dayKey: String
    let todoID: UUID?
    let todoTitle: String?
    let existing: FocusReflection?
    let onClose: () -> Void

    @State private var takeaway: String
    @State private var blocker: String
    @State private var moodTag: String
    /// Decision 4 / B4: local-only by default (false); explicit opt-in required to share.
    @State private var shareWithMuse: Bool
    @State private var errorMessage: String?

    private let moodPresets = ["投入顺畅", "渐入佳境", "有点吃力", "状态一般"]

    init(
        timer: TBTimer,
        dayKey: String,
        todoID: UUID? = nil,
        todoTitle: String? = nil,
        existing: FocusReflection? = nil,
        onClose: @escaping () -> Void
    ) {
        self.timer = timer
        self.dayKey = dayKey
        self.todoID = todoID ?? existing?.todoID
        self.todoTitle = todoTitle
        self.existing = existing
        self.onClose = onClose
        _takeaway = State(initialValue: existing?.takeaway ?? "")
        _blocker = State(initialValue: existing?.blocker ?? "")
        _moodTag = State(initialValue: existing?.moodTag ?? "")
        _shareWithMuse = State(initialValue: existing?.shareWithMuse ?? false)
    }

    private var canSubmit: Bool {
        timer.storageError == nil && !takeaway.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(existing == nil ? "记一句学习成果" : "编辑学习成果")
                    .font(.system(size: 17, weight: .semibold))
                Spacer()
                Button("取消", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 8) {
                Text("日期：\(dayKey)")
                    .font(.caption)
                    .foregroundColor(Garden.muted)
                if let todoTitle, !todoTitle.isEmpty {
                    Text("· 任务：\(todoTitle)")
                        .font(.caption)
                        .foregroundColor(Garden.muted)
                        .lineLimit(1)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("今日一句话收获 / 进展")
                    .font(.caption)
                    .foregroundColor(Garden.muted)
                TextField("例如：理清了二级页表缺页中断顺序", text: $takeaway)
                    .textFieldStyle(.roundedBorder)
                    .disabled(timer.storageError != nil)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("卡点或待续（可选）")
                    .font(.caption)
                    .foregroundColor(Garden.muted)
                TextField("例如：TLB 刷新测试还没补全", text: $blocker)
                    .textFieldStyle(.roundedBorder)
                    .disabled(timer.storageError != nil)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("状态标签（可选）")
                    .font(.caption)
                    .foregroundColor(Garden.muted)
                HStack(spacing: 6) {
                    ForEach(moodPresets, id: \.self) { mood in
                        Button(mood) {
                            moodTag = (moodTag == mood) ? "" : mood
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(moodTag == mood ? Garden.redFill : nil)
                        .disabled(timer.storageError != nil)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                if existing?.source.isManualAssistantOnly == true {
                    Text("手动助手提案仅保存在本机，不进入 Muse 导出。")
                        .font(.caption2)
                        .foregroundColor(Garden.muted)
                } else {
                    Toggle("允许导出给 Muse 复盘", isOn: $shareWithMuse)
                        .font(.system(size: 13, weight: .medium))
                        .disabled(timer.storageError != nil)
                    Text("默认 🔒 仅保存在本机，未勾选时绝不进入 Muse 桥接导出。一旦共享并被读取即进入您的 Meta 云端上下文。")
                        .font(.caption2)
                        .foregroundColor(Garden.muted)
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundColor(Garden.red)
            }

            HStack(spacing: 10) {
                Button("跳过", action: onClose)
                    .buttonStyle(GardenSecondaryButtonStyle())
                Button("保存笔记") {
                    submit()
                }
                .buttonStyle(GardenPrimaryButtonStyle())
                .disabled(!canSubmit)
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(Garden.paper)
        .foregroundColor(Garden.ink)
        .accentColor(Garden.redFill)
    }

    private func submit() {
        let error: String?
        if let existing {
            error = timer.updateReflection(
                id: existing.id,
                takeaway: takeaway,
                blocker: blocker,
                moodTag: moodTag,
                shareWithMuse: existing.source.isManualAssistantOnly ? false : shareWithMuse
            )
        } else {
            error = timer.addReflection(
                dayKey: dayKey,
                todoID: todoID,
                takeaway: takeaway,
                blocker: blocker.isEmpty ? nil : blocker,
                moodTag: moodTag.isEmpty ? nil : moodTag,
                shareWithMuse: shareWithMuse
            )
        }
        if let error {
            errorMessage = error
        } else {
            onClose()
        }
    }
}

struct CompletionReflectionToastBar: View {
    let todoTitle: String
    let isDisabled: Bool
    let onWrite: () -> Void
    let onSkip: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(Garden.red)
            Text("已完成「\(todoTitle)」· 顺手记一句成果？")
                .font(.system(size: 12.5, weight: .medium))
                .lineLimit(1)
            Spacer()
            Button("记一句", action: onWrite)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isDisabled)
            Button("跳过", action: onSkip)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Garden.surface)
        .overlay(
            RoundedRectangle(cornerRadius: Garden.cornerMedium)
                .stroke(Garden.line, lineWidth: 1)
        )
        .cornerRadius(Garden.cornerMedium)
    }
}
