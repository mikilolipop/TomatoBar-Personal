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
}

struct WorkspaceSidebar: View {
    let page: WorkspacePage
    let open: (WorkspacePage) -> Void
    let settings: () -> Void
    var body: some View {
        VStack(spacing: 4) {
            ForEach([WorkspacePage.today, .done, .tags, .stats, .records], id: \.self) { item in
                if item == .tags { Spacer(minLength: 16) }
                row(item.rawValue, item.icon, selected: item == page) { open(item) }
            }
            Divider().padding(.vertical, 8)
            row("设置", "gearshape", action: settings)
        }.buttonStyle(.plain).padding(.horizontal, 9).padding(.vertical, 18)
            .frame(width: 164).background(Garden.surfaceMuted)
    }

    private func row(_ title: String, _ icon: String, selected: Bool = false,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).frame(width: 19)
                Text(title); Spacer()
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
    @AppStorage("savedTaskTags") private var savedTags = ""
    @State private var discard = false
    @State private var showingRecords = false
    @State private var dateFieldTitle: String?
    private let initialPlan: TaskPlan
    private let initialTitle: String
    private let initialTags: String

    private var changed: Bool { title != initialTitle || tags != initialTags || plan != initialPlan }
    private func dismiss() { if changed { discard = true } else { close(false) } }


    init(timer: TBTimer, original: FocusTodo?, initialTitle: String, initialTag: String? = nil, upcoming: Bool, close: @escaping (Bool) -> Void) {
        self.timer = timer
        self.original = original
        self.close = close
        let parsed = FocusTodo.parseInput(initialTitle)
        _title = State(initialValue: original?.title ?? parsed.title)
        _tags = State(initialValue: (original?.tags ?? initialTag.map { [$0] } ?? parsed.tags).joined(separator: "，"))
        var plan = original?.plan ?? TaskPlan()
        if original == nil, upcoming {
            plan.start = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))
        }
        _plan = State(initialValue: plan)
        initialPlan = plan
        self.initialTitle = original?.title ?? parsed.title
        initialTags = (original?.tags ?? initialTag.map { [$0] } ?? parsed.tags).joined(separator: "，")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Button(action: dismiss) { Image(systemName: "xmark.circle").font(.title) }
                    .keyboardShortcut(.cancelAction).accessibilityLabel("关闭任务")
                Spacer()
                Text(original == nil ? "新建任务" : "任务详情").font(.headline)
                Spacer()
                Button { save() } label: {
                    Image(systemName: "checkmark.circle.fill").font(.title)
                        .foregroundColor(empty || !changed ? Garden.muted.opacity(0.4) : Garden.red)
                }.keyboardShortcut(.defaultAction).disabled(empty || !changed).accessibilityLabel("保存任务")
            }.buttonStyle(.plain)
            VStack(spacing: 10) {
                HStack {
                    TextField("新任务", text: $title).font(.headline).focused($titleFocused)
                    Button { plan.pinned.toggle() } label: {
                        Image(systemName: plan.pinned ? "pin.fill" : "pin")
                    }.buttonStyle(.plain).help("置顶")
                }
                Divider()
                TextField("备注", text: $plan.note)
            }.padding(13).background(Garden.surface).cornerRadius(10)
            VStack(spacing: 12) {
            HStack {
                Text("时长")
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
            }.padding(13).background(Garden.surface).cornerRadius(10)
            VStack(spacing: 10) {
            dateField("开始日期", $plan.start, $plan.startHasTime)
            Divider()
            dateField("截止日期", $plan.due, $plan.dueHasTime)
            }.padding(13).background(Garden.surface).cornerRadius(10)
            if (original?.source ?? .local) == .local && original?.isCompleted != true {
                Picker("完成后重复", selection: $plan.rule) {
                    ForEach(TaskPlan.RepeatRule.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
            HStack {
                TextField("标签，用逗号分隔，首个为统计分类", text: $tags)
                Menu("已有标签") {
                    ForEach(FocusRecord.normalizedTags(timer.state.knownTags + savedTags.components(separatedBy: "\n")), id: \.self) { tag in
                        Button(tag) { tags = FocusRecord.togglingTag(tag, in: tagList).joined(separator: "，") }
                    }
                }.frame(width: 105).disabled(timer.state.knownTags.isEmpty && savedTags.isEmpty)
            }
            .padding(12).background(Garden.surface).cornerRadius(10)
            if let error { Text(error).font(.caption).foregroundColor(Garden.red) }
            if let original {
                Button("时间记录…") { showingRecords = true }.buttonStyle(.plain)
                    .frame(maxWidth: .infinity).foregroundColor(Garden.muted)
                    .sheet(isPresented: $showingRecords) {
                        VStack {
                            HStack {
                                Text("时间记录").font(.headline)
                                Spacer()
                                Button("完成") { showingRecords = false }
                            }
                            let rows = timer.state.records.filter { $0.todoID == original.id }.sorted { $0.sortTimestamp > $1.sortTimestamp }
                            if rows.isEmpty { Text("暂无专注记录").foregroundColor(Garden.muted) }
                            List(rows) { record in
                                HStack {
                                    Text(record.sortTimestamp, style: .date)
                                    if let start = record.startedAt { Text(start, style: .time) }
                                    Spacer()
                                    Text(focusDuration(record.seconds.rounded())).foregroundColor(Garden.red)
                                }
                            }
                        }.frame(width: 320,height: 290).padding()
                    }
            }
        }.textFieldStyle(.plain).padding(22).frame(width: 440)
            .background(Garden.paper).foregroundColor(Garden.ink).accentColor(Garden.redFill)
            .interactiveDismissDisabled(changed)
            .alert("放弃更改？", isPresented: $discard) {
                Button("取消", role: .cancel) {}
                Button("放弃更改", role: .destructive) { close(false) }
            }
            .onAppear { titleFocused = original == nil }
    }

    private var empty: Bool { title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var tagList: [String] {
        tags.components(separatedBy: CharacterSet(charactersIn: ",，")).map {
            $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        }
    }
    private func dateField(_ label: String, _ field: Binding<Date?>, _ hasTime: Binding<Bool?>) -> some View {
        Button { dateFieldTitle = label } label: {
            HStack {
                Label(label, systemImage: "calendar")
                Spacer()
                if let date = field.wrappedValue {
                    Text(date.formatted(date: .abbreviated, time: hasTime.wrappedValue == true ? .shortened : .omitted))
                        .foregroundColor(Garden.red)
                } else { Text("无").foregroundColor(Garden.muted) }
                Image(systemName: "chevron.right").font(.caption)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
            .sheet(isPresented: Binding(get: { dateFieldTitle == label }, set: { if !$0 { dateFieldTitle = nil } })) {
                PlanCalendar(title: label, value: field.wrappedValue, hasTime: hasTime.wrappedValue == true) { value, timed in
                    hasTime.wrappedValue = timed ? true : nil
                    field.wrappedValue = value
                    dateFieldTitle = nil
                }
            }
    }

    private func save() {
        error = timer.saveTask(original, title: title, tags: tagList, plan: plan,
                               select: original == nil && !plan.upcoming(at: Date(), calendar: .current))
        guard error == nil else { return }
        close(true)
    }
}

private struct TaskTrack: View {
    let seconds: TimeInterval
    let goal: Int?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("gentleAnimations") private var animate = true

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                if let goal, goal > 0 {
                    Capsule().fill(Garden.line)
                    Capsule().fill(LinearGradient(colors: [Garden.redFill.opacity(0.48), Garden.redFill],
                                                  startPoint: .leading, endPoint: .trailing))
                        .frame(width: width * min(1, seconds / (Double(goal) * 60)))
                } else {
                    // An open-ended task has activity, but no percentage complete.
                    Path { path in
                        path.move(to: CGPoint(x: 1, y: 2))
                        path.addLine(to: CGPoint(x: width, y: 2))
                    }.stroke(Garden.muted.opacity(0.28), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.1, 5]))
                    if seconds > 0 {
                        Capsule().fill(LinearGradient(colors: [Garden.redFill.opacity(0.12), Garden.redFill],
                                                      startPoint: .leading, endPoint: .trailing))
                            .frame(width: min(width, 24))
                    }
                }
            }.animation(reduced || !animate ? nil : .easeOut(duration: 0.28), value: seconds)
        }.frame(height: 4).accessibilityHidden(true)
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
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 5) {
                        if todo.plan.pinned { Image(systemName: "pin.fill").font(.caption).foregroundColor(Garden.red) }
                        if todo.plan.priority != .none {
                            HStack(spacing: -3) {
                                ForEach(0..<todo.plan.priority.rawValue, id: \.self) { _ in
                                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                                }
                            }.foregroundColor(Garden.red).accessibilityElement(children: .ignore)
                                .accessibilityLabel(todo.plan.priority.label + "优先级")
                        }
                        Text(todo.title).font(.system(size: 16, weight: .semibold)).strikethrough(todo.isCompleted).lineLimit(1)
                        if !todo.plan.note.isEmpty { Image(systemName: "note.text").font(.caption).help(todo.plan.note) }
                        Spacer(minLength: 2)
                        Text(todo.isCompleted ? (todo.completedAt ?? todo.createdAt).formatted(.dateTime.month().day()) :
                             focusDuration(seconds.rounded()) + " / " + (todo.plan.goalMinutes.map { focusDuration(Double($0) * 60) } ?? "∞"))
                            .font(.caption.monospacedDigit()).foregroundColor(Garden.red).fixedSize()
                    }
                    if !detail.isEmpty && !todo.isCompleted { Text(detail).font(.caption).foregroundColor(Garden.muted).lineLimit(1) }
                    if !todo.isCompleted { TaskTrack(seconds: seconds, goal: todo.plan.goalMinutes) }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.help("打开任务详情")
            Menu {
                if let start {
                    Button("选为本轮任务", action: select)
                    Button("立即专注", action: start)
                }
                Button("编辑任务", action: edit)
                Button(todo.plan.pinned ? "取消置顶" : "置顶", action: pin)
                Divider()
                Button("删除任务", role: .destructive, action: remove)
            } label: { Image(systemName: "ellipsis").frame(width: 20, height: 20) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 22)
                .accessibilityLabel("任务操作").opacity(hovered ? 1 : 0.35)
        }.buttonStyle(.plain).padding(.horizontal, 10).padding(.vertical, 9)
            .background(selected ? Garden.red.opacity(0.08) : hovered ? Garden.rowHover : .clear)
            .cornerRadius(Garden.cornerSmall).onHover { hovered = $0 }
            .contextMenu {
                if let start {
                    Button("选为本轮任务", action: select)
                    Button("立即专注", action: start)
                }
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
    private let weeks = 26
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
            HStack(alignment: .bottom, spacing: 2) {
                VStack(spacing: 2) {
                    ForEach(0..<7, id: \.self) { row in
                        Text(["", "二", "", "四", "", "六", "日"][row])
                            .font(.system(size: 9)).foregroundColor(Garden.muted).frame(width: 12, height: 10)
                    }
                }.accessibilityHidden(true)
                ForEach(0..<weeks, id: \.self) { week in
                    VStack(spacing: 2) {
                        let start = day(week, 0)
                        let show = calendar.component(.day, from: start) <= 7 && week < weeks - 1
                        Text(show ? "\(calendar.component(.month, from: start))月" : " ")
                            .font(.system(size: 10)).foregroundColor(Garden.muted).fixedSize()
                            .frame(width: 10, alignment: .leading)
                        ForEach(0..<7, id: \.self) { weekday in
                            square(day(week, weekday)).frame(width: 10, height: 10)
                        }
                    }
                }
            }
            .padding(.horizontal, 3)
        }
    }
    private func number(_ value: Int, _ label: String) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 3) {
                Text("\(value)").font(.system(size: 22, weight: .semibold, design: .rounded))
                if label == "连续天数" && value > 0 {
                    Image(systemName: "flame.fill").foregroundColor(Garden.red).accessibilityHidden(true)
                }
            }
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
            RoundedRectangle(cornerRadius: 2).fill(day > today ? Color.clear : color)
                .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(calendar.isDate(day, inSameDayAs: date) ? Garden.ink : .clear, lineWidth: 1))
        }.buttonStyle(.plain).disabled(day > today).help(title).accessibilityLabel(title)
    }
}


private struct DialTomy: View {
    let phase: FocusPhase
    let paused: Bool
    @AppStorage("gentleAnimations") private var animate = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var row: TomyAtlasRow {
        if paused { return .paused }
        switch phase {
        case .idle: return .idle
        case .work: return .work
        case .rest: return .rest
        case .workFinished, .restFinished: return .celebrate
        }
    }
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.16, paused: !animate || reduceMotion)) { context in
            let step = Int(context.date.timeIntervalSinceReferenceDate / 0.16)
            let col = !animate || reduceMotion ? row.staticFrame : step % row.frameCount
            if let image = TomySpriteAtlas.shared.cellImage(row: row, col: col) {
                Image(decorative: image, scale: 1).resizable().interpolation(.none).scaledToFit()
            } else {
                Image("PixelTomato").resizable().interpolation(.none).scaledToFit()
            }
        }.accessibilityHidden(true)
    }
}

// One small timeline for the decorative layer. No timer state or sound is
// driven by these frames, and the two windows use the same animation clock.
private struct DialAccents: View {
    let resting: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let cycle = resting ? 3.6 : 2.8
            let phase = time.truncatingRemainder(dividingBy: cycle) / cycle
            GeometryReader { box in
                let side = box.size.width
                if !resting {
                    Circle().stroke(lineWidth: 1).scaleEffect(0.42 + phase * 0.58)
                        .opacity(0.6 * (1 - phase))
                }
                ForEach(0..<3, id: \.self) { i in
                    let step = (phase + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                    let sign = i == 1 ? 1.0 : -1.0
                    Image(systemName: resting ? "circle" : (i == 2 ? "sparkle" : "music.note"))
                        .font(.system(size: side * (resting ? 0.032 : 0.06), weight: .medium))
                        .opacity(sin(.pi * step) * 0.84)
                        .position(x: side * (0.5 + sign * (0.17 + 0.07 * sin(step * .pi))),
                                  y: side * (0.44 - 0.31 * step))
                }
            }
        }.padding(14).allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct PixelDial: View {
    @ObservedObject var timer: TBTimer
    let size: CGFloat
    let toggle: () -> Void
    @State private var dragging = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("gentleAnimations") private var animate = true
    private var idle: Bool { timer.state.phase == .idle }
    private var mode: FocusTimingMode { idle ? timer.nextSessionTimingMode : timer.state.timingMode }
    private var progress: CGFloat {
        if idle { return CGFloat(timer.draftMinutes) / 60 }
        if mode == .countUp {
            return timer.state.elapsedWorkSeconds(at: timer.now).truncatingRemainder(dividingBy: 60) / 60
        }
        return timer.state.isTiming ? min(1, timer.state.timeLeft(at: timer.now) / max(1,timer.state.planned)) : 0
    }
    private var ringGesture: some Gesture {
        DragGesture(minimumDistance: 0).onChanged { gesture in
            guard idle, mode != .countUp, timer.storageError == nil else { return }
            let dx = gesture.location.x - size / 2
            let dy = gesture.location.y - size / 2
            guard hypot(dx, dy) > size * 0.25 else { return }
            dragging = true
            let minutes = RoundDial.minutes(turn: atan2(dx, -dy) / (2 * .pi), near: timer.draftMinutes)
            if minutes != timer.draftMinutes { timer.draftMinutes = minutes }
        }.onEnded { _ in dragging = false }
    }

    var body: some View {
        let radius = size / 2 - 14
        let angle = progress * 2 * .pi
        ZStack {
            if timer.state.phase == .rest {
                Circle().stroke(style: StrokeStyle(lineWidth: 1.3, lineCap: .round, dash: [1, 5])).padding(14)
            } else if timer.state.needsAttention {
                Circle().stroke(lineWidth: 1.2).padding(14)
            } else {
                Circle().stroke(Color.white.opacity(idle ? 0.19 : 0.045), lineWidth: 1).padding(14)
                Circle().trim(from: 0, to: min(1, progress)).stroke(style: StrokeStyle(lineWidth: idle ? 2 : 1.4, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(14)
                if idle && progress > 1 {
                    // Leave the thumb on the same radius even on the fourth turn.
                    ForEach(1..<4, id: \.self) { lap in
                        Circle().trim(from: 0, to: max(0, min(1, progress - CGFloat(lap))))
                            .stroke(.white.opacity(0.78), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90)).padding(14 - CGFloat(lap) * 3.5)
                    }
                }
                if !idle {
                    Circle().stroke(lineWidth: 1.4).frame(width: 6, height: 6)
                        .offset(x: radius * sin(angle), y: -radius * cos(angle))
                } else {
                    Canvas { context, bounds in
                        context.translateBy(x: bounds.width / 2, y: bounds.height / 2)
                        for tick in 0..<60 {
                            let major = tick % 5 == 0
                            let rect = CGRect(x: -1, y: -radius + 6, width: major ? 3 : 1.5, height: major ? 7 : 3)
                            context.fill(Path(rect), with: .color(.white.opacity(major ? 0.74 : 0.32)))
                            context.rotate(by: .degrees(6))
                        }
                    }
                }
            }
            if animate && !reduced && !timer.state.paused &&
                (timer.state.phase == .rest || timer.state.phase == .workFinished) {
                DialAccents(resting: timer.state.phase == .rest)
            }
            if idle && mode != .countUp {
                Circle().fill(Color.white).frame(width: 18, height: 18)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.12), lineWidth: 1))
                    .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
                    .scaleEffect(dragging ? 1.2 : 1)
                    .animation(reduced || !animate ? nil : .spring(response: 0.24, dampingFraction: 0.72), value: dragging)
                    .offset(x: radius * sin(angle), y: -radius * cos(angle))
                    .shadow(color: .white.opacity(dragging ? 0.65 : 0.25), radius: dragging ? 8 : 4)
                Color.clear.contentShape(Circle()).gesture(ringGesture)
                    .accessibilityElement().accessibilityLabel("转动时间盘")
                    .accessibilityValue(FocusRuler.label(timer.draftMinutes))
                    .accessibilityAdjustableAction { direction in
                        timer.draftMinutes = max(1, timer.draftMinutes + (direction == .increment ? 1 : -1))
                    }
            }
            VStack(spacing: 5) {
                DialTomy(phase: timer.state.phase, paused: timer.state.paused)
                    .frame(width: size * 0.36, height: size * 0.36)
                    .opacity(timer.state.paused ? 0.75 : 1)
                    .contentShape(Rectangle())
                    .onTapGesture { if timer.state.isTiming { toggle() } }
                    .accessibilityElement(children: .ignore).accessibilityLabel("切换极简模式")
                    .accessibilityAction { toggle() }.accessibilityHidden(!timer.state.isTiming)
                if idle {
                    Menu {
                        Button("倒计时") { timer.nextSessionTimingMode = .fixed }
                        Button("正计时") { timer.nextSessionTimingMode = .countUp }
                        Divider()
                        Button("恢复默认时长") { timer.resetDraftDuration() }
                    } label: {
                        Text(mode == .countUp ? "正计时" : "倒计时")
                            .foregroundColor(.white)
                    }.menuStyle(.borderlessButton).fixedSize().padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Color.white.opacity(0.16), in: Capsule())
                        .disabled(timer.storageError != nil)
                } else if timer.showingCompletion {
                    Text(timer.displayClock).font(.headline.monospacedDigit())
                } else if timer.state.paused || timer.state.phase == .restFinished {
                    Text(timer.phaseLabel).font(.callout).multilineTextAlignment(.center)
                        .frame(maxWidth: size * 0.56)
                }
            }
        }.frame(width: size, height: size)
    }
}

private struct BreakToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                configuration.label
            }.padding(.horizontal, 10).frame(minHeight: 26).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityValue(configuration.isOn ? "已开启" : "已关闭")
    }
}

struct FocusStage<Trailing: View>: View {
    @ObservedObject var timer: TBTimer
    let compact: Bool
    let pick: () -> Void
    @Binding var confirming: Bool
    @State private var offersEarlyFinish = false
    @ViewBuilder let trailing: () -> Trailing
    @AppStorage("focus24HourClock") private var use24 = true
    @AppStorage("gentleAnimations") private var animate = true
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var idle: Bool { timer.state.phase == .idle }
    private var rest: Bool { timer.state.phase == .rest }
    private var work: Bool { timer.state.phase == .work }
    private var finished: Bool { timer.state.phase == .workFinished }
    private var quiet: Bool {
        timer.quietFocus && timer.state.isTiming && !timer.state.paused && timer.storageError == nil
    }
    private var motion: Animation? { reduced || !animate ? nil : .easeInOut(duration: 0.22) }
    private var countUp: Bool { (idle ? timer.nextSessionTimingMode : timer.state.timingMode) == .countUp }
    private var title: String {
        if rest { return "休息中，放轻松" }
        if timer.state.phase == .restFinished { return "休息结束" }
        let name = idle ? timer.eventName : timer.state.name
        return name.isEmpty || name == "未命名专注" ? "专注" : name
    }
    private var ink: Color { work ? Color(red: 1, green: 0.55, blue: 0.43) : .white }
    private var paint: Color {
        switch timer.state.phase {
        case .work: return Color(red: 0.075, green: 0.051, blue: 0.052)
        case .rest, .restFinished: return Color(red: 0.16, green: 0.39, blue: 0.30)
        case .workFinished: return Color(red: 0.70, green: 0.23, blue: 0.16)
        case .idle: return Color(red: 0.54, green: 0.18, blue: 0.145)
        }
    }
    private func adjust(_ sign: Int) -> some View {
        let delta = sign * (rest ? 1 : 5)
        let allowed = idle ? (sign < 0 ? timer.draftMinutes > 1 : timer.draftMinutes < FocusRuler.maximum)
            : finished ? sign > 0 && timer.canExtend
            : rest ? (sign < 0 && timer.canFinishBreak) || timer.state.canAdjustBreak(byMinutes: delta, at: timer.now)
            : timer.state.canAdjustWork(byMinutes: delta, at: timer.now)
        return Button {
            if idle { timer.draftMinutes = max(1, timer.draftMinutes + delta) }
            else if finished { timer.extendRound() }
            else if rest && sign < 0 && timer.canFinishBreak { timer.endBreakNow(startNext: timer.resumeAfterBreak) }
            else if rest { timer.adjustBreak(byMinutes: delta) }
            else { timer.adjustWork(byMinutes: delta) }
        } label: {
            Image(systemName: sign < 0 ? "minus.circle.fill" : "plus.circle.fill")
                .font(.title2).frame(width: 32, height: 32).contentShape(Rectangle())
        }.accessibilityLabel(finished && sign > 0 ? "继续本轮" : rest && sign < 0 && timer.canFinishBreak
            ? "结束休息" : (sign < 0 ? "减少" : "增加") + String(abs(delta)) + " 分钟")
            .disabled(!allowed || timer.storageError != nil).opacity(allowed ? 1 : 0.28)
    }

    private var header: some View {
        HStack {
            if work || rest {
                let label = timer.state.paused ? "继续" : "暂停"
                Button { timer.togglePause() } label: {
                    Image(systemName: timer.state.paused ? "play.circle.fill" : "pause.circle")
                        .font(.title2).frame(width: 32, height: 32).contentShape(Rectangle())
                }.help(label).accessibilityLabel(label)
            } else {
                Button { timer.takeBreak() } label: {
                    Image(systemName: "cup.and.saucer").font(.title3).frame(width: 32,height: 32)
                }.disabled(!idle).opacity(idle ? 1 : 0)
                    .help("现在休息").accessibilityLabel("现在休息")
            }
            Spacer(minLength: 4)
            if timer.canPickTask {
                if let id = work ? timer.state.activeTodoID : timer.state.currentTodoID,
                   let todo = timer.state.todos.first(where: { $0.id == id }) {
                    Button { timer.toggleTodo(id: id) } label: {
                        Image(systemName: todo.isCompleted ? "checkmark.square.fill" : "square")
                    }.accessibilityLabel(todo.isCompleted ? "重新打开任务" : "标记任务完成")
                }
                Button(action: pick) {
                    HStack(spacing: 6) {
                        Text(title).lineLimit(1).truncationMode(.middle)
                        Image(systemName: "play.fill").font(.caption2)
                    }.font(.headline)
                }
            } else { Text(title).lineLimit(1).font(.headline) }
            Spacer(minLength: 4)
            trailing().frame(width: 32,height: 32)
        }.padding(.horizontal, 12)
    }

    private func action(_ icon: String, _ name: String, primary: Bool = false,
                        perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: icon).font(.system(size: primary ? 22 : 23, weight: .regular))
                .frame(width: primary ? 54 : 40, height: primary ? 54 : 40)
                .background(Circle().fill(primary && !work && !idle ? Color.white : .clear))
                .foregroundColor(primary && !work && !idle ? paint : ink)
                .overlay(Circle().stroke(lineWidth: primary ? 1.8 : 0)).contentShape(Circle())
        }.accessibilityLabel(name).help(name)
    }

    private var soundMenu: some View {
        let label = timer.soundFailed ? "无法播放，请重试" : timer.sound.rawValue
        return Menu {
            Picker("背景音", selection: Binding(get: { timer.sound }, set: timer.selectSound)) {
                ForEach(FocusSound.allCases, id: \.self) { sound in
                    Text(sound.rawValue).tag(sound)
                }
            }.pickerStyle(.inline)
        } label: {
            Image(systemName: "headphones")
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 40, height: 40)
            .overlay {
                // AppKit extracts the native menu image and drops any decoration
                // inside the label. Draw the audio state on the control instead.
                ZStack {
                    paint
                    Image(systemName: timer.soundFailed ? "exclamationmark.triangle" : "headphones")
                        .font(.system(size: 23)).foregroundColor(ink)
                    if timer.sound == .off && !timer.soundFailed {
                        Capsule().fill(ink).frame(width: 30, height: 2).rotationEffect(.degrees(45))
                    }
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
            .disabled(timer.storageError != nil)
            .accessibilityLabel("背景音").accessibilityValue(label).help("背景音 · " + label)
    }

    private var controls: some View {
        HStack(spacing: 30) {
            if work {
                action("checkmark", "结束并记录") { timer.endWork() }.disabled(timer.storageError != nil)
                action("stop.fill", "停止专注", primary: true) {
                    // Freeze the layout so the cancel target never moves under the pointer.
                    offersEarlyFinish = timer.state.offersEarlyFinish(at: timer.now)
                    confirming = true
                }
                soundMenu
            } else if finished {
                action("arrow.uturn.backward", "跳过休息") { timer.skipRest() }
                action("cup.and.saucer.fill", "开始休息", primary: true) { timer.startRest() }
                action("rectangle.portrait.and.arrow.right", "结束本组") { timer.stop() }
            } else if rest {
                action("arrow.uturn.backward", "返回") { timer.returnFromBreak() }
                action("play.fill", "开始下一轮", primary: true) { timer.endBreakNow(startNext: true) }
                action("rectangle.portrait.and.arrow.right", "结束本组") { timer.stop() }
            } else {
                if !idle { Color.clear.frame(width: 40, height: 40) }
                action("play.fill", idle ? "开始" : "开始下一轮", primary: true) { timer.startWork() }
                if !idle { action("rectangle.portrait.and.arrow.right", "结束本组") { timer.stop() } }
            }
        }.disabled(timer.storageError != nil && !work)
    }

    private var today: some View {
        Label("今天 · " + (timer.todaySeconds < 1 ? "0分钟" : focusDuration(timer.todaySeconds.rounded())), systemImage: "chart.bar.fill")
            .font(.caption).padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color.white.opacity(0.12), in: Capsule())
    }
    private var timeRange: some View {
        TimelineView(.everyMinute) { context in
            if idle && !countUp {
                Label(finishTime(context.date.addingTimeInterval(Double(timer.draftMinutes * 60)), use24: use24), systemImage: "flag")
            } else if work || finished {
                let start = timer.state.startedAt ?? timer.state.roundRecord?.startedAt
                let end = finished ? timer.state.roundRecord?.endedAt : timer.state.deadline
                if let start {
                    Text(finishTime(start, use24: use24) + (end.map { " – " + finishTime($0, use24: use24) } ?? ""))
                }
            }
        }.font(.callout.monospacedDigit()).opacity(0.8)
    }

    @ViewBuilder private var digits: some View {
        let clock = Text(timer.displayClock)
            .font(.system(size: quiet ? (compact ? 64 : 82) : (compact ? 46 : 60),
                          weight: .light, design: .rounded))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.56)
        if #available(macOS 14, *), motion != nil {
            let value = idle ? Double(timer.draftMinutes * 60) :
                (countUp ? floor(timer.state.elapsedWorkSeconds(at: timer.now)) : ceil(timer.state.timeLeft(at: timer.now)))
            clock.contentTransition(.numericText(value: value))
                .animation(.easeOut(duration: idle ? 0.11 : 0.18), value: value)
        } else { clock }
    }

    private var details: some View {
        VStack(spacing: 6) {
            if !quiet && !rest { timeRange.frame(height: 18) }
            HStack(spacing: 10) {
                let editable = !quiet && !countUp && (idle || rest || (work && timer.state.activeAssistantFocusID == nil) || timer.showingCompletion)
                if editable { adjust(-1) }
                if finished {
                    VStack(spacing: 4) {
                        Text(focusDuration(timer.state.roundRecord?.seconds ?? timer.state.planned)).font(.title2.bold())
                        Text("这一轮完成了！").font(.headline)
                    }.frame(minWidth: 140)
                } else if timer.state.phase == .restFinished {
                    Text("准备好下一轮了吗？").font(.title2)
                } else { digits }
                if editable { adjust(1) }
            }
            if !quiet {
                if rest {
                    Toggle("休息后自动专注", isOn: $timer.resumeAfterBreak).toggleStyle(BreakToggleStyle())
                } else if work {
                    Label(countUp ? "正计时" : FocusRuler.label(Int(timer.state.planned / 60)), systemImage: "hourglass")
                        .font(.callout).opacity(0.85)
                } else { today }
            }
        }.frame(minHeight: compact ? 116 : 136)
    }

    private var stopPrompt: some View {
        ZStack {
            Color.black.opacity(0.48).onTapGesture { confirming = false }
            VStack(spacing: 9) {
                Text("停止专注？").font(.headline)
                Divider()
                Button(timer.state.roundRecordID == nil ? "放弃当前进度" : "仅放弃续时部分") {
                    confirming = false
                    timer.discardFromDial()
                }.foregroundColor(Garden.red)
                Divider()
                if offersEarlyFinish {
                    Button("提前完成") {
                        confirming = false
                        timer.endWork()
                    }.disabled(timer.storageError != nil)
                    Divider()
                }
                Button("取消") { confirming = false }.keyboardShortcut(.cancelAction)
            }.frame(width: compact ? 240 : 255).padding(.vertical, 14).padding(.horizontal, 16)
                .foregroundColor(Garden.ink).background(Garden.paper, in: RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(.plain)
    }

    var body: some View {
        VStack(spacing: compact ? 12 : 18) {
            header.offset(y: quiet ? -10 : 0).opacity(quiet ? 0 : 1).disabled(quiet || timer.storageError != nil).accessibilityHidden(quiet)
            if !compact { Spacer(minLength: 0) }
            PixelDial(timer: timer, size: compact ? 212 : 272) {
                guard timer.state.isTiming && !timer.state.paused && timer.storageError == nil else { return }
                timer.quietFocus.toggle()
            }.help(idle ? "拖动表盘调整时长" : "点番茄切换极简模式")
            details.offset(y: quiet ? -8 : 0)
            if !compact { Spacer(minLength: 0) }
            controls.frame(height: 54).offset(y: quiet ? 12 : 0).opacity(quiet ? 0 : 1).disabled(quiet).accessibilityHidden(quiet)
            if let error = timer.storageError {
                Text(error).font(.caption).multilineTextAlignment(.center)
                Button(timer.storageRetryTitle) { timer.retryStorage() }.buttonStyle(.bordered)
            }
        }.padding(.top, 10).padding(.bottom, compact ? 20 : 30)
            .frame(maxWidth: .infinity).background(paint)
            .foregroundColor(ink).buttonStyle(.plain)
            .disabled(confirming).accessibilityHidden(confirming)
            .overlay { if confirming && work { stopPrompt } }
            .animation(motion, value: timer.state.phase)
            .animation(motion, value: quiet)
            .animation(motion, value: confirming)
            .onChange(of: timer.state.phase) { _ in confirming = false }
            .onChange(of: timer.storageError) { _ in confirming = false }
    }
}

// MARK: - Main window focus launcher

struct FocusLaunchCard: View {
    @ObservedObject var timer: TBTimer
    let pick: () -> Void
    let didStart: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var hovered = false
    @State private var precise = false

    private var taskName: String {
        if let todo = timer.state.currentTodo { return timer.state.displayName(for: todo) }
        let draft = timer.eventName.trimmingCharacters(in: .whitespacesAndNewlines)
        return draft.isEmpty ? "专注于…" : draft
    }

    private var minutes: Int { timer.draftMinutes }

    private func adjust(_ delta: Int) -> some View {
        Button { timer.draftMinutes = max(1, minutes + delta) } label: {
            Image(systemName: delta < 0 ? "minus.circle.fill" : "plus.circle.fill")
                .font(.system(size: 15)).foregroundColor(Garden.red)
                .background(Circle().fill(Garden.surface)).frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(delta < 0 ? "减少 5 分钟" : "增加 5 分钟")
            .disabled(delta < 0 ? minutes <= 1 : minutes == FocusRuler.maximum)
    }

    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 16) {
                Button(action: pick) {
                    HStack(spacing: 6) {
                        Text(taskName).lineLimit(1).truncationMode(.middle)
                        Image(systemName: "play.fill").font(.system(size: 10))
                    }.font(.system(size: 16, weight: .medium)).foregroundColor(Garden.red)
                        .frame(height: 34).contentShape(Rectangle())
                }.buttonStyle(.plain).help("选择任务").accessibilityLabel("选择任务，" + taskName)
                Spacer(minLength: 0)
                Button {
                    guard timer.state.phase == .idle, timer.storageError == nil else { return }
                    timer.startWork()
                    didStart()
                } label: {
                    Text("开始").font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Garden.onAccent).frame(width: 76, height: 33)
                        .background(Capsule().fill(Garden.redFill)).contentShape(Capsule())
                }.buttonStyle(.plain).fixedSize().accessibilityLabel("开始专注")
                    .help("开始并打开专注视图")
            }.padding(.horizontal, 24)
            CardTimeScale(minutes: $timer.draftMinutes)
                .overlay {
                    if hovered {
                        HStack(spacing: 30) { adjust(-5); adjust(5) }.transition(.opacity)
                    }
                }
                .contextMenu {
                    Button("精确设置…") { precise = true }
                    Button("正计时") { timer.nextSessionTimingMode = .countUp }
                    Button("恢复默认时长") { timer.resetDraftDuration() }
                }
                .popover(isPresented: $precise) {
                    GardenNumberInputRow(title: "本轮", value: $timer.draftMinutes,
                                         range: 1...FocusRuler.maximum, unit: "分钟").padding().frame(width: 260)
                }
        }.padding(.top, 16).padding(.bottom, 11)
            .contentShape(Rectangle()).onHover { value in withAnimation(reduced ? nil : .easeOut(duration: 0.13)) { hovered = value } }
            .disabled(timer.storageError != nil).opacity(timer.storageError == nil ? 1 : 0.55)
    }
}

struct CardTaskPicker: View {
    @ObservedObject var timer: TBTimer
    let dismiss: () -> Void
    let create: () -> Void
    var compact = false
    @State private var search = ""
    @State private var free = false

    var body: some View {
        let tasks = TaskOrder.manual.sorted(timer.state.pendingTodos, seconds: [:])
        let matches = tasks.filter { task in
            search.isEmpty || timer.state.displayName(for: task).localizedCaseInsensitiveContains(search)
        }
        VStack(spacing: 9) {
            HStack {
                Button("清除") {
                    timer.pickForRound(nil)
                    dismiss()
                }
                Spacer()
                Text("选择任务").font(.headline)
                Spacer()
                Button("完成", action: dismiss).keyboardShortcut(.defaultAction)
            }
            .buttonStyle(.plain).foregroundColor(Garden.red)
            Divider()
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
                            let selected = (timer.state.phase == .work ? timer.state.activeTodoID : timer.state.currentTodoID) == todo.id
                            Button {
                                timer.pickForRound(todo.id)
                                dismiss()
                            } label: {
                                HStack {
                                    if todo.plan.pinned { Image(systemName: "pin.fill").font(.caption) }
                                    Text(timer.state.displayName(for: todo)).lineLimit(1)
                                    if !todo.plan.note.isEmpty { Image(systemName: "note.text").font(.caption).help(todo.plan.note) }
                                    Spacer()
                                    let seconds = timer.history.activity.byTask[todo.id, default: 0]
                                    Text((seconds < 1 ? "0分钟" : focusDuration(seconds.rounded())) + " / " + (todo.plan.goalMinutes.map { FocusRuler.label($0) } ?? "∞"))
                                        .font(.caption.monospacedDigit()).foregroundColor(Garden.muted).fixedSize()
                                    if selected { Image(systemName: "checkmark") }
                                }.padding(.horizontal, 6).frame(height: 35)
                                    .foregroundColor(selected ? Garden.red : Garden.ink)
                                    .background(selected ? Garden.redFill.opacity(0.10) : Color.clear)
                                    .cornerRadius(7).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityValue(selected ? "已选中" : "")
                            Divider()
                        }
                    }
                }.frame(height: CGFloat(min(5, matches.count)) * 36)
            } else if !search.isEmpty { Text("没有匹配的任务").foregroundColor(Garden.muted) }
            if timer.state.phase == .work {
                Text("选择后将本轮归入该任务").font(.caption).foregroundColor(Garden.muted)
            } else if free {
                HStack {
                    TextField("自由专注名称", text: Binding(get: { timer.eventName }, set: timer.setEventName))
                        .textFieldStyle(.roundedBorder).onSubmit(dismiss)
                    Menu("标签") { FocusDraftTagMenuContent(timer: timer) }.frame(width: 85)
                }
            } else {
                Button("自由专注…") { timer.selectCurrentTodo(nil); free = true }.buttonStyle(.plain)
                    .font(.caption).foregroundColor(Garden.muted)
            }
        }.padding(compact ? 13 : 16).frame(width: compact ? 310 : 352)
            .fixedSize(horizontal: false, vertical: true).background(Garden.paper).foregroundColor(Garden.ink)
            .onExitCommand(perform: dismiss)
            .disabled(!timer.canPickTask || timer.storageError != nil)
            .onChange(of: timer.state.phase) { _ in dismiss() }
    }
}

private struct CardTimeScale: View {
    @State private var dragOffset: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("gentleAnimations") private var animate = true
    @AppStorage("focus24HourClock") private var use24 = true
    @Binding var minutes: Int

    var body: some View {
        VStack(spacing: 0) {
            TimelineView(.everyMinute) { context in
                let end = context.date.addingTimeInterval(Double(minutes * 60))
                HStack(spacing: 3) {
                    Image(systemName: "flag").font(.system(size: 10))
                    Text(finishTime(end, use24: use24)).monospacedDigit()
                }.font(.system(size: 12, weight: .medium)).fixedSize().opacity(minutes == 0 ? 0 : 1)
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
                        let rect = CGRect(x: mid + Double(offset) * FocusRuler.spacing - d/2 + dragOffset,
                                          y: y - d/2, width: d, height: d)
                        context.fill(Path(ellipseIn: rect), with: .color(Garden.muted.opacity(tick % 5 == 0 ? 0.53 : 0.26)))
                    }
                    if minutes == 0 || minutes == FocusRuler.maximum {
                        context.fill(Path(CGRect(x: minutes == 0 ? 0 : mid, y: y - 0.5, width: mid, height: 1)),
                                     with: .color(Garden.line))
                    }
                }
                LinearGradient(colors: [Garden.surface.opacity(0.9), .clear, .clear, Garden.surface.opacity(0.9)],
                               startPoint: .leading, endPoint: .trailing)
                Circle().fill(Garden.surface).frame(width: 15, height: 15)
                Circle().strokeBorder(Garden.redFill, lineWidth: 2).frame(width: 12, height: 12)
                Circle().fill(Garden.redFill).frame(width: 5, height: 5)
            }.frame(height: 15)
            Text(FocusRuler.label(minutes))
                .font(.system(size: 12, weight: .medium)).monospacedDigit().frame(height: 16)
        }.foregroundColor(Garden.red)
            .overlay(RulerInput(minutes: $minutes, dragOffset: $dragOffset, motion: animate && !reduced))
            .help("向左拖动增加时长，向右拖到零切换正计时。右键精确设置。")
            .accessibilityRepresentation {
                Slider(value: Binding(get: { Double(minutes) }, set: { minutes = Int($0) }),
                       in: 0...Double(FocusRuler.maximum), step: 1) { Text("本轮时长") }
                    .accessibilityValue(FocusRuler.label(minutes))
            }
    }
}

/// Track the gesture in window coordinates. Only this strip receives scroll events.
private struct RulerInput: NSViewRepresentable {
    @Binding var minutes: Int
    @Binding var dragOffset: CGFloat
    let motion: Bool
    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ view: Surface, context: Context) {
        view.value = $minutes
        view.offset = $dragOffset
        view.motion = motion
        view.enabled = context.environment.isEnabled
    }

    final class Surface: NSView {
        var value: Binding<Int> = .constant(0)
        var offset: Binding<CGFloat> = .constant(0)
        var motion = false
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
            let minute = FocusRuler.minutes(from: anchor.minutes, translation: dx)
            update(minute)
            let residual = dx + CGFloat(minute - anchor.minutes) * FocusRuler.spacing
            offset.wrappedValue = abs(residual) <= FocusRuler.spacing / 2 ? residual : 0
        }
        override func mouseUp(with event: NSEvent) {
            guard anchor != nil else { return }
            mouseDragged(with: event)
            anchor = nil
            withAnimation(motion ? .easeOut(duration: 0.12) : nil) { offset.wrappedValue = 0 }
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
            default: super.keyDown(with: event)
            }
        }
        private func update(_ minutes: Int) {
            let clamped = min(FocusRuler.maximum, max(0, minutes))
            if enabled && clamped != value.wrappedValue { value.wrappedValue = clamped }
        }
    }
}

private struct PlanCalendar: View {
    let title: String
    let commit: (Date?, Bool) -> Void
    @State private var day: Date
    @State private var month: Date
    @State private var timed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    private let calendar = Calendar.current

    init(title: String, value: Date?, hasTime: Bool, commit: @escaping (Date?, Bool) -> Void) {
        self.title = title
        self.commit = commit
        let date = value ?? Date()
        _day = State(initialValue: date)
        _month = State(initialValue: FocusPeriod.month.interval(containing: date).start)
        _timed = State(initialValue: hasTime)
    }

    private var result: Date {
        timed ? calendar.dateInterval(of: .minute, for: day)?.start ?? day : calendar.startOfDay(for: day)
    }
    private func move(_ unit: Calendar.Component, _ n: Int) {
        if let next = calendar.date(byAdding: unit, value: n, to: day) {
            day = next
            month = FocusPeriod.month.interval(containing: next).start
        }
    }

    private var grid: some View {
        let offset = (calendar.component(.weekday, from: month) + 5) % 7
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 0
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 4) {
            ForEach(["一","二","三","四","五","六","日"], id: \.self) { Text($0).foregroundColor(Garden.muted) }
            ForEach(0..<42, id: \.self) { i in
                if i >= offset, i < count + offset, let date = calendar.date(byAdding: .day, value: i-offset, to: month) {
                    let selected = calendar.isDate(date, inSameDayAs: day)
                    Button {
                        let components = calendar.dateComponents([.hour, .minute], from: day)
                        day = calendar.date(bySettingHour: components.hour ?? 0, minute: components.minute ?? 0, second: 0, of: date) ?? date
                    } label: {
                        Text(String(i-offset+1)).foregroundColor(selected ? .white : calendar.isDateInToday(date) ? Garden.red : Garden.ink)
                            .frame(width: 28,height: 28).background(selected ? Garden.redFill : Color.clear, in: Circle())
                    }.buttonStyle(.plain)
                } else { Color.clear.frame(height: 28) }
            }
        }.id(month).transition(.opacity)
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button("清除") { commit(nil, false) }.foregroundColor(Garden.red)
                Spacer()
                Text(title).font(.headline)
                Spacer()
                Button("完成") { commit(result, timed) }.keyboardShortcut(.defaultAction)
            }
            HStack {
                Text(month, format: .dateTime.year().month(.wide)).font(.headline)
                Spacer()
                ForEach([-1,1], id: \.self) { amount in
                    Button {
                        withAnimation(reduced ? nil : .easeOut(duration: 0.14)) {
                            month = calendar.date(byAdding: .month, value: amount, to: month) ?? month
                        }
                    } label: { Image(systemName: amount == 1 ? "chevron.right" : "chevron.left") }
                }
            }
            grid
            HStack {
                Toggle("时间", isOn: $timed).toggleStyle(.switch)
                Spacer()
                if timed { DatePicker("时间", selection: $day, displayedComponents: .hourAndMinute).labelsHidden() }
            }
            ForEach([1,-1], id: \.self) { sign in
                HStack {
                    Button(sign == 1 ? "今天" : "现在") {
                        timed = sign == -1
                        day = Date()
                        move(.day, 0)
                    }
                    let prefix = sign == 1 ? "+" : "−"
                    Button(prefix + "1 天") { move(.day, sign) }
                    Button(prefix + "1 周") { move(.day, 7 * sign) }
                    Button(prefix + "1 个月") { move(.month, sign) }
                }.buttonStyle(.bordered)
            }
        }.padding(18).frame(width: 342).background(Garden.paper).foregroundColor(Garden.ink)
    }
}

private func finishTime(_ date: Date, use24: Bool) -> String {
    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
    let hour = parts.hour ?? 0
    let prefix = use24 ? "" : (hour < 12 ? "上午 " : "下午 ")
    return prefix + String(format: "%02d:%02d", use24 ? hour : (hour + 11) % 12 + 1, parts.minute ?? 0)
}
