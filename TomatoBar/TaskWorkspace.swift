import SwiftUI

enum WorkspacePage: String, CaseIterable {
    case today = "今天", upcoming = "计划", done = "完成", projects = "项目"
    case tags = "标签", stats = "统计", records = "记录"
    var icon: String {
        switch self {
        case .today: return "tray"
        case .upcoming: return "calendar"
        case .done: return "checkmark"
        case .projects: return "folder"
        case .tags: return "number"
        case .stats: return "chart.bar.fill"
        case .records: return "list.bullet.rectangle"
        }
    }
    var showsActivity: Bool { self != .records && self != .stats }
}

struct WorkspaceSidebar: View {
    let timer: TBTimer
    let page: WorkspacePage
    let open: (WorkspacePage) -> Void
    let settings: () -> Void
    let assistant: () -> Void
    @AppStorage("workspaceSidebarCompact") private var compact = false

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 4) {
                if !compact {
                    GardenArt(name: "PixelTomato", activity: timer.windowActivity).frame(width: 28, height: 28)
                    Text("TomatoBar").font(.system(size: 15, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                Button { compact.toggle() } label: { Image(systemName: "sidebar.left").frame(width: 24, height: 30) }
                    .help("开关边栏").accessibilityLabel("开关边栏")
            }.padding(.horizontal, 5).frame(height: 60)
            ForEach(WorkspacePage.allCases, id: \.self) { item in
                if item == .tags { Spacer(minLength: 16) }
                row(item.rawValue, item.icon, selected: item == page) { open(item) }
            }
            Divider().padding(.vertical, 9)
            row("助手提案", "sparkles", action: assistant)
            row("设置", "gearshape", action: settings)
        }
        .buttonStyle(.plain).padding(.horizontal, 10).padding(.bottom, 16)
        .frame(width: compact ? 62 : 178).background(Garden.surfaceMuted)
    }

    private func row(_ title: String, _ icon: String, selected: Bool = false,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).frame(width: 19)
                if !compact { Text(title); Spacer() }
            }
            .font(.system(size: 14, weight: selected ? .semibold : .regular))
            .foregroundColor(selected ? Garden.red : Garden.ink)
            .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 37)
            .background(selected ? Garden.red.opacity(0.11) : .clear)
            .cornerRadius(Garden.cornerSmall).contentShape(Rectangle())
        }.help(title).accessibilityLabel(title).accessibilityValue(selected ? "已选择" : "")
    }
}

struct TaskEditor: View {
    let timer: TBTimer
    let original: FocusTodo?
    let close: (Bool) -> Void
    @State private var title: String
    @State private var tags: String
    @State private var plan: TaskPlan
    @State private var error: String?
    @SwiftUI.FocusState private var titleFocused: Bool

    init(timer: TBTimer, original: FocusTodo?, initialTitle: String, upcoming: Bool, close: @escaping (Bool) -> Void) {
        self.timer = timer
        self.original = original
        self.close = close
        let parsed = FocusTodo.parseInput(initialTitle)
        _title = State(initialValue: original?.title ?? parsed.title)
        _tags = State(initialValue: (original?.tags ?? parsed.tags).joined(separator: "，"))
        var plan = original?.plan ?? TaskPlan()
        if original == nil, upcoming {
            plan.start = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))
        }
        _plan = State(initialValue: plan)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Text(original == nil ? "新建任务" : "任务详情").font(.title2.bold())
                Spacer()
                Toggle("置顶", isOn: $plan.pinned)
            }
            TextField("任务标题", text: $title).font(.title3).focused($titleFocused)
            TextField("备注", text: $plan.note)
            HStack {
                Text("累计目标")
                Spacer()
                Toggle("不限", isOn: Binding(get: { plan.goalMinutes == nil },
                                           set: { plan.goalMinutes = $0 ? nil : 60 }))
                if plan.goalMinutes != nil {
                    let goal = Binding(get: { plan.goalMinutes ?? 60 }, set: { plan.goalMinutes = $0 })
                    TextField("分钟", value: goal, format: .number.grouping(.never)).frame(width: 75)
                    Stepper("分钟", value: goal, in: 1...525600, step: 5)
                }
            }
            HStack {
                Text("优先级")
                Spacer()
                Picker("优先级", selection: $plan.priority) {
                    ForEach(TaskPlan.Priority.allCases, id: \.self) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 200)
            }
            Divider()
            dateField("开始日期", $plan.start)
            dateField("截止日期", $plan.due)
            if (original?.source ?? .local) == .local && original?.isCompleted != true {
                Picker("完成后重复", selection: $plan.rule) {
                    ForEach(TaskPlan.RepeatRule.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
            HStack {
                TextField("标签，用逗号分隔，首个为统计分类", text: $tags)
                Menu("已有标签") {
                    ForEach(timer.state.knownTags, id: \.self) { tag in
                        Button(tag) { tags = FocusRecord.togglingTag(tag, in: tagList).joined(separator: "，") }
                    }
                }.frame(width: 105).disabled(timer.state.knownTags.isEmpty)
            }
            if let error { Text(error).font(.caption).foregroundColor(Garden.red) }
            HStack {
                Button("取消") { close(false) }.keyboardShortcut(.cancelAction)
                Spacer()
                if original == nil {
                    Button("保存并继续添加") { save(again: true) }.disabled(empty)
                }
                Button("保存") { save(again: false) }.keyboardShortcut(.defaultAction).disabled(empty)
            }
        }.textFieldStyle(.roundedBorder).padding(25).frame(width: 470)
            .background(Garden.paper).foregroundColor(Garden.ink).accentColor(Garden.redFill)
            .onAppear { titleFocused = true }
    }

    private var empty: Bool { title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var tagList: [String] {
        tags.components(separatedBy: CharacterSet(charactersIn: ",，")).map {
            $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        }
    }
    private func dateField(_ label: String, _ field: Binding<Date?>) -> some View {
        HStack {
            Toggle(label, isOn: Binding(get: { field.wrappedValue != nil }, set: {
                field.wrappedValue = $0 ? Calendar.current.startOfDay(for: Date()) : nil
            }))
            Spacer()
            if field.wrappedValue != nil {
                DatePicker(label, selection: Binding(get: { field.wrappedValue ?? Date() }, set: {
                    field.wrappedValue = Calendar.current.startOfDay(for: $0)
                }), displayedComponents: .date).labelsHidden()
            }
        }
    }

    private func save(again: Bool) {
        error = timer.saveTask(original, title: title, tags: tagList, plan: plan,
                               select: original == nil && !again && !plan.upcoming(at: Date(), calendar: .current))
        guard error == nil else { return }
        if again {
            title = ""
            plan = TaskPlan()
            tags = ""
            titleFocused = true
        } else { close(true) }
    }
}

struct PlanRow: View {
    let todo: FocusTodo
    let seconds: TimeInterval
    let project: String?
    let selected: Bool
    let today: Date
    let toggle: () -> Void
    let start: (() -> Void)?
    let select: () -> Void
    let edit: () -> Void
    let pin: () -> Void
    let remove: () -> Void
    @State private var hovered = false

    private var detail: String {
        var parts = [String]()
        if let project { parts.append(project) }
        if todo.isCompleted, let day = todo.completedAt {
            parts.append(day.formatted(.dateTime.month().day()) + " 完成")
        } else {
            if let start = todo.plan.start, start > today { parts.append(start.formatted(.dateTime.month().day()) + " 开始") }
            if let due = todo.plan.due {
                parts.append((due < today ? "已逾期 " : "截止 ") + due.formatted(.dateTime.month().day()))
            }
            if todo.plan.rule != .never { parts.append(todo.plan.rule.rawValue) }
        }
        if !todo.tags.isEmpty { parts.append(todo.tags.map { "#" + $0 }.joined(separator: " ")) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button(action: toggle) {
                Image(systemName: todo.isCompleted ? "checkmark.square.fill" : "square")
                    .font(.system(size: 17)).foregroundColor(todo.isCompleted ? Garden.red : Garden.muted)
            }.accessibilityLabel(todo.isCompleted ? "重新打开" : "完成任务").padding(.top, 2)
            Button(action: todo.isCompleted ? edit : select) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 5) {
                        if todo.plan.pinned { Image(systemName: "pin.fill").font(.caption).foregroundColor(Garden.red) }
                        if todo.plan.priority != .none {
                            Text(String(repeating: "!", count: todo.plan.priority.rawValue))
                                .font(.headline).foregroundColor(Garden.red).accessibilityLabel(todo.plan.priority.label + "优先级")
                        }
                        Text(todo.title).font(.system(size: 16, weight: .semibold)).strikethrough(todo.isCompleted).lineLimit(1)
                        if !todo.plan.note.isEmpty { Image(systemName: "note.text").font(.caption).help(todo.plan.note) }
                        Spacer(minLength: 2)
                        Text(focusDuration(seconds.rounded()) + " / " + (todo.plan.goalMinutes.map { focusDuration(Double($0) * 60) } ?? "∞"))
                            .font(.caption.monospacedDigit()).foregroundColor(Garden.red).fixedSize()
                    }
                    if !detail.isEmpty { Text(detail).font(.caption).foregroundColor(Garden.muted).lineLimit(1) }
                    if let goal = todo.plan.goalMinutes, goal > 0 {
                        GeometryReader { geo in
                            let ratio = min(1, seconds / (Double(goal) * 60))
                            Rectangle().fill(Garden.line).overlay(alignment: .leading) {
                                Rectangle().fill(Garden.redFill).frame(width: geo.size.width * ratio)
                            }
                        }.frame(height: 4)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.help(todo.isCompleted ? "查看任务" : "选择任务")
            Menu {
                if let start { Button("立即专注", action: start) }
                Button("编辑任务", action: edit)
                Button(todo.plan.pinned ? "取消置顶" : "置顶", action: pin)
                Divider()
                Button("删除任务", role: .destructive, action: remove)
            } label: { Image(systemName: "ellipsis").frame(width: 20, height: 20) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 22)
                .accessibilityLabel("任务操作")
        }.buttonStyle(.plain).padding(12)
            .background(selected ? Garden.red.opacity(0.08) : hovered ? Garden.rowHover : .clear)
            .cornerRadius(Garden.cornerSmall).onHover { hovered = $0 }
            .contextMenu {
                if let start { Button("立即专注", action: start) }
                Button("编辑任务", action: edit)
                Button(todo.plan.pinned ? "取消置顶" : "置顶", action: pin)
                Button("删除任务", role: .destructive, action: remove)
            }
    }
}

struct PixelActivity: View {
    let activity: FocusActivity
    let today: Date
    let date: Date
    let pick: (Date) -> Void
    private let calendar = Calendar.current
    private let weeks = 21
    private var monday: Date { FocusPeriod.week.interval(containing: today).start }

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 0) {
                number(activity.count, "专注次数")
                Divider().frame(height: 28)
                number(activity.days.count, "专注天数")
                Divider().frame(height: 28)
                number(activity.streak(through: today), "连续天数")
            }
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<weeks, id: \.self) { week in
                    VStack(spacing: 3) {
                        let start = day(week, 0)
                        let show = calendar.component(.day, from: start) <= 7 && week < weeks - 1
                        Text(show ? "\(calendar.component(.month, from: start))月" : " ")
                            .font(.system(size: 10)).foregroundColor(Garden.muted).fixedSize()
                            .frame(width: 10, alignment: .leading)
                        ForEach(0..<7, id: \.self) { weekday in
                            square(day(week, weekday))
                        }
                    }
                }
            }
            .padding(.horizontal, 6)
        }
    }
    private func number(_ value: Int, _ label: String) -> some View {
        VStack(spacing: 5) {
            Text("\(value)").font(.system(size: 22, weight: .semibold, design: .rounded))
            Text(label).font(.caption).foregroundColor(Garden.muted)
        }.frame(maxWidth: .infinity)
    }
    private func day(_ week: Int, _ weekday: Int) -> Date {
        calendar.date(byAdding: .day, value: 7 * (week - weeks + 1) + weekday, to: monday) ?? monday
    }
    private func square(_ day: Date) -> some View {
        let seconds = activity.days[day, default: 0]
        let color = seconds > 0 ? Garden.redFill.opacity(min(1, 0.27 + seconds / 14400)) : Garden.heatmapEmpty
        let title = day.formatted(.dateTime.year().month().day()) + " · " + focusDuration(seconds.rounded())
        return Button { pick(day) } label: {
            Rectangle().fill(day > today ? Color.clear : color)
                .aspectRatio(1, contentMode: .fit)
                .overlay(Rectangle().stroke(calendar.isDate(day, inSameDayAs: date) ? Garden.ink : .clear, lineWidth: 1))
        }.buttonStyle(.plain).disabled(day > today).help(title).accessibilityLabel(title)
    }
}

struct FocusDurationRail: View {
    @ObservedObject var timer: TBTimer
    var body: some View {
        HStack(spacing: 9) {
            Button { timer.workIntervalLength = max(1, timer.workIntervalLength - 5) } label: {
                Image(systemName: "minus.circle")
            }.disabled(timer.workIntervalLength <= 1).accessibilityLabel("减少五分钟")
            Slider(value: Binding(get: { Double(timer.workIntervalLength) },
                                  set: { timer.workIntervalLength = Int($0.rounded()) }),
                   in: 1...180, step: 1) { Text("本轮时长") }.labelsHidden()
            Button { timer.workIntervalLength = min(180, timer.workIntervalLength + 5) } label: {
                Image(systemName: "plus.circle")
            }.disabled(timer.workIntervalLength >= 180).accessibilityLabel("增加五分钟")
            Menu("\(timer.workIntervalLength) 分钟") {
                ForEach([5, 10, 15, 20, 25, 30, 45, 60, 90, 120, 150, 180], id: \.self) { value in
                    Button("\(value) 分钟") { timer.workIntervalLength = value }
                }
            }.frame(width: 86)
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let end = context.date.addingTimeInterval(Double(timer.workIntervalLength) * 60)
                Label(end.formatted(date: .omitted, time: .shortened), systemImage: "flag")
                    .monospacedDigit().foregroundColor(Garden.muted).help("预计到点时间")
            }
        }.buttonStyle(.plain).font(.caption).disabled(timer.storageError != nil)
    }
}

struct FocusPicker: View {
    @ObservedObject var timer: TBTimer
    var add: (() -> Void)?
    var body: some View {
        Menu {
            Button("自由专注") { timer.selectCurrentTodo(nil) }
            if let add { Button("新建任务…", action: add) }
            Divider()
            FocusTaskMenuContent(timer: timer, showsPrompt: false)
        } label: {
            HStack {
                Text(timer.state.currentTodo.map { timer.state.displayName(for: $0) } ?? "自由专注")
                    .font(.headline).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.down").font(.caption)
            }.foregroundColor(Garden.red)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).disabled(timer.storageError != nil)
    }
}

struct PixelDial: View {
    @ObservedObject var timer: TBTimer
    private var fraction: Double {
        if timer.state.timingMode == .countUp {
            return timer.state.elapsedWorkSeconds(at: timer.now).truncatingRemainder(dividingBy: 60) / 60
        }
        if timer.state.isTiming {
            return min(1, timer.state.timeLeft(at: timer.now) / max(1, timer.state.planned))
        }
        return timer.state.needsAttention || timer.nextSessionTimingMode == .countUp ? 0 : min(1, Double(timer.workIntervalLength) / 60)
    }

    var body: some View {
        ZStack {
            Canvas { context, size in
                context.translateBy(x: size.width / 2, y: size.height / 2)
                for i in 0..<60 {
                    let height: CGFloat = i % 5 == 0 ? 11 : 5
                    let rect = CGRect(x: -1.5, y: -size.height / 2, width: 3, height: height)
                    context.fill(Path(rect), with: .color(Double(i) < fraction * 60 ? Garden.redFill : Garden.line))
                    context.rotate(by: .degrees(6))
                }
            }
            GardenArt(name: "PixelTomato", activity: timer.windowActivity).frame(width: 90, height: 90)
        }.frame(width: 158, height: 158)
    }
}

// MARK: - Main window focus launcher

struct FocusLaunchCard: View {
    @ObservedObject var timer: TBTimer
    let add: () -> Void
    let didStart: () -> Void
    @State private var chooseTask = false
    @State private var chooseTime = false
    @State private var overrideMinutes: Int?
    @State private var gentle: Bool?

    private var taskName: String {
        if let todo = timer.state.currentTodo { return timer.state.displayName(for: todo) }
        let draft = timer.eventName.trimmingCharacters(in: .whitespacesAndNewlines)
        return draft.isEmpty ? "专注于…" : draft
    }

    private var minutes: Int {
        overrideMinutes ?? (timer.nextSessionTimingMode == .countUp ? 0 : timer.workIntervalLength)
    }

    private var flexible: Bool { gentle ?? (timer.nextSessionTimingMode == .gentle) }

    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 16) {
                Button { chooseTask = true } label: {
                    HStack(spacing: 6) {
                        Text(taskName).lineLimit(1).truncationMode(.middle)
                        Image(systemName: "play.fill").font(.system(size: 10))
                    }.font(.system(size: 16, weight: .medium)).foregroundColor(Garden.red)
                        .frame(height: 34).contentShape(Rectangle())
                }.buttonStyle(.plain).help("选择任务").accessibilityLabel("选择任务，" + taskName)
                    .popover(isPresented: $chooseTask, arrowEdge: .top) {
                        CardTaskPicker(timer: timer, dismiss: { chooseTask = false }, create: {
                            chooseTask = false
                            DispatchQueue.main.async { add() }
                        })
                    }
                Spacer(minLength: 0)
                Button {
                    guard timer.state.phase == .idle, timer.storageError == nil else { return }
                    let mode: FocusTimingMode = minutes == 0 ? .countUp : (flexible ? .gentle : .fixed)
                    timer.startWork(timingMode: mode, roundMinutes: minutes)
                    didStart()
                } label: {
                    Text("开始").font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Garden.onAccent).frame(width: 76, height: 33)
                        .background(Capsule().fill(Garden.redFill)).contentShape(Capsule())
                }.buttonStyle(.plain).fixedSize().accessibilityLabel("开始专注")
                    .help("开始并打开专注视图")
            }.padding(.horizontal, 24)
            CardTimeScale(minutes: Binding(get: { minutes }, set: { overrideMinutes = $0 }),
                          flexible: flexible, open: { chooseTime = true })
                .popover(isPresented: $chooseTime, arrowEdge: .top) {
                    timeOptions
                }
        }.padding(.top, 16).padding(.bottom, 11)
            .disabled(timer.storageError != nil).opacity(timer.storageError == nil ? 1 : 0.55)
            .onChange(of: timer.workIntervalLength) { _ in overrideMinutes = nil }
            .onChange(of: timer.nextSessionTimingMode) { _ in overrideMinutes = nil; gentle = nil }
    }

    private var timeOptions: some View {
        VStack(spacing: 14) {
            HStack {
                Text("本轮时长").font(.headline)
                Spacer()
                Button("完成") { chooseTime = false }.keyboardShortcut(.defaultAction)
            }
            Stepper(FocusRuler.label(minutes),
                    value: Binding(get: { minutes }, set: { overrideMinutes = $0 }),
                    in: 0...FocusRuler.maximum).monospacedDigit()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4)) {
                ForEach([0, 5, 15, 25, 30, 45, 60, 90, 120, 150, 180, 240], id: \.self) { value in
                    Button {
                        overrideMinutes = value
                        chooseTime = false
                    } label: {
                        Text(value == 0 ? "正计时" : "\(value) 分")
                            .frame(maxWidth: .infinity, minHeight: 26)
                            .foregroundColor(minutes == value ? Garden.onAccent : Garden.ink)
                            .background(minutes == value ? Garden.redFill : Garden.surface)
                            .cornerRadius(6)
                    }.buttonStyle(.plain)
                }
            }
            HStack {
                Toggle("到点后柔性顺延", isOn: Binding(get: { minutes > 0 && flexible }, set: { gentle = $0 }))
                    .disabled(minutes == 0)
                Spacer()
                Button("恢复默认") { overrideMinutes = timer.workIntervalLength; gentle = false }
            }
        }.padding(16).frame(width: 310).background(Garden.paper).foregroundColor(Garden.ink)
    }
}

private struct CardTaskPicker: View {
    @ObservedObject var timer: TBTimer
    let dismiss: () -> Void
    let create: () -> Void
    @State private var search = ""

    var body: some View {
        let tasks = TaskOrder.manual.sorted(timer.state.pendingTodos, seconds: [:])
        let matches = tasks.filter { task in
            search.isEmpty || timer.state.displayName(for: task).localizedCaseInsensitiveContains(search)
        }
        VStack(spacing: 12) {
            HStack {
                Button("清除") {
                    timer.selectCurrentTodo(nil)
                    timer.setEventName("")
                    dismiss()
                }
                Spacer()
                Text("选择任务").font(.headline)
                Spacer()
                Button("完成", action: dismiss).keyboardShortcut(.defaultAction)
            }
            if tasks.count > 6 {
                TextField("搜索任务", text: $search).textFieldStyle(.roundedBorder)
            }
            Button(action: create) {
                Label("新建任务…", systemImage: "plus.circle.fill")
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundColor(Garden.red)
            if !matches.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(matches) { todo in
                            let selected = timer.state.currentTodoID == todo.id
                            Button {
                                timer.selectCurrentTodo(todo.id)
                                dismiss()
                            } label: {
                                HStack {
                                    if todo.plan.pinned { Image(systemName: "pin.fill").font(.caption) }
                                    Text(timer.state.displayName(for: todo)).lineLimit(1)
                                    Spacer()
                                    if selected { Image(systemName: "checkmark") }
                                }.padding(.horizontal, 8).frame(height: 32)
                                    .foregroundColor(selected ? Garden.red : Garden.ink)
                                    .background(selected ? Garden.redFill.opacity(0.10) : Color.clear)
                                    .cornerRadius(7).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityValue(selected ? "已选中" : "")
                        }
                    }
                }.frame(height: CGFloat(min(6, matches.count)) * 32)
            } else if !search.isEmpty { Text("没有匹配的任务").foregroundColor(Garden.muted) }
            Divider()
            if timer.state.currentTodo != nil {
                Button("自由专注") { timer.selectCurrentTodo(nil) }
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack {
                    TextField("自由专注，可选填名称", text: Binding(get: { timer.eventName }, set: timer.setEventName))
                        .textFieldStyle(.roundedBorder).onSubmit(dismiss)
                    Menu(timer.state.draftTags.isEmpty ? "标签" : timer.state.draftTags.joined(separator: " ")) {
                        FocusDraftTagMenuContent(timer: timer)
                    }.frame(maxWidth: 94)
                }
            }
        }.padding(16).frame(width: 320).background(Garden.paper).foregroundColor(Garden.ink)
    }
}

private struct CardTimeScale: View {
    @Binding var minutes: Int
    let flexible: Bool
    let open: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            TimelineView(.everyMinute) { context in
                let end = context.date.addingTimeInterval(Double(minutes * 60))
                HStack(spacing: 3) {
                    Image(systemName: "flag").font(.system(size: 10))
                    Text(end, style: .time).monospacedDigit()
                }.font(.system(size: 12, weight: .medium)).fixedSize()
            }.frame(height: 15)
            ZStack {
                Canvas { context, size in
                    let mid = size.width / 2
                    let half = Int(mid / FocusRuler.spacing)
                    let y = size.height / 2
                    for offset in -half...half {
                        let tick = minutes + offset
                        guard (0...FocusRuler.maximum).contains(tick) else { continue }
                        let d: CGFloat = tick % 10 == 0 ? 3.5 : tick % 5 == 0 ? 2.7 : 1.9
                        let rect = CGRect(x: mid + Double(offset) * FocusRuler.spacing - d/2,
                                          y: y - d/2, width: d, height: d)
                        context.fill(Path(ellipseIn: rect), with: .color(Garden.muted.opacity(tick % 5 == 0 ? 0.53 : 0.26)))
                    }
                    if minutes == 0 || minutes == FocusRuler.maximum {
                        context.fill(Path(CGRect(x: minutes == 0 ? 0 : mid, y: y - 0.5, width: mid, height: 1)),
                                     with: .color(Garden.line))
                    }
                }
                Circle().fill(Garden.surface).frame(width: 15, height: 15)
                Circle().strokeBorder(Garden.redFill, lineWidth: 2).frame(width: 12, height: 12)
                Circle().fill(Garden.redFill).frame(width: 5, height: 5)
            }.frame(height: 15)
            Text((flexible && minutes > 0 ? "柔性 · " : "") + FocusRuler.label(minutes))
                .font(.system(size: 12, weight: .medium)).monospacedDigit().frame(height: 16)
        }.foregroundColor(Garden.red)
            .overlay(RulerInput(minutes: $minutes, open: open))
            .help("向左拖动增加时长，向右拖到零切换正计时。点按选择预设。")
            .accessibilityRepresentation {
                Slider(value: Binding(get: { Double(minutes) }, set: { minutes = Int($0) }),
                       in: 0...Double(FocusRuler.maximum), step: 1) { Text("本轮时长") }
                    .accessibilityValue(FocusRuler.label(minutes))
                    .accessibilityAction(named: "选择时长") { open() }
            }
    }
}

/// Track the gesture in window coordinates. Only this strip receives scroll events.
private struct RulerInput: NSViewRepresentable {
    @Binding var minutes: Int
    let open: () -> Void
    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ view: Surface, context: Context) {
        view.value = $minutes
        view.open = open
        view.enabled = context.environment.isEnabled
    }

    final class Surface: NSView {
        var value: Binding<Int> = .constant(0)
        var open: () -> Void = {}
        var enabled = true
        private var anchor: (x: CGFloat, minutes: Int)?
        private var didDrag = false
        private var fractional = 0.0

        override var acceptsFirstResponder: Bool { enabled }

        override func resetCursorRects() {
            if enabled { addCursorRect(bounds, cursor: .resizeLeftRight) }
        }
        override func mouseDown(with event: NSEvent) {
            guard enabled else { return }
            window?.makeFirstResponder(self)
            anchor = (event.locationInWindow.x, value.wrappedValue)
            didDrag = false
        }
        override func mouseDragged(with event: NSEvent) {
            guard enabled, let anchor else { return }
            let dx = event.locationInWindow.x - anchor.x
            guard abs(dx) >= 3 || didDrag else { return }
            didDrag = true
            update(FocusRuler.minutes(from: anchor.minutes, translation: dx))
        }
        override func mouseUp(with event: NSEvent) {
            guard enabled, anchor != nil else { return }
            mouseDragged(with: event)
            anchor = nil
            if !didDrag { open() }
        }
        override func scrollWheel(with event: NSEvent) {
            guard enabled else { return }
            if event.phase == .began { fractional = 0 }
            let x = event.scrollingDeltaX, y = event.scrollingDeltaY
            let amount = abs(x) > abs(y) ? -x : y
            fractional += event.hasPreciseScrollingDeltas ? amount / FocusRuler.spacing : amount
            let step = Int(fractional)
            fractional -= Double(step)
            update(value.wrappedValue + step)
        }
        override func keyDown(with event: NSEvent) {
            switch event.keyCode {
            case 123, 125: update(value.wrappedValue - (event.modifierFlags.contains(.shift) ? 5 : 1))
            case 124, 126: update(value.wrappedValue + (event.modifierFlags.contains(.shift) ? 5 : 1))
            case 36, 49: open()
            default: super.keyDown(with: event)
            }
        }
        private func update(_ minutes: Int) {
            let clamped = min(FocusRuler.maximum, max(0, minutes))
            if enabled && clamped != value.wrappedValue { value.wrappedValue = clamped }
        }
    }
}
