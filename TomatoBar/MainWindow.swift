import SwiftUI
import Combine
import LaunchAtLogin
import KeyboardShortcuts
import UniformTypeIdentifiers

struct MainWindowView: View {
    // Parent observes history only (P5 layering): row controls gate on
    // `history.session`, which excludes the ticking deadline, so a per-second tick
    // cannot re-evaluate this whole page.
    let timer: TBTimer
    @ObservedObject var history: FocusHistory
    var bridge: BridgeCoordinator? = nil
    var chatGPTFocus: ChatGPTFocusBridge? = nil
    @State private var period = FocusPeriod.day
    @State private var date = Date()
    @State private var selectedCategory: String?
    @State private var showAllCategories = false
    @State private var page = WorkspacePage.today
    @State private var order = TaskOrder.manual
    @State private var editingTask: FocusTodo?
    @State private var taskForm = false
    @State private var taskTag: String?
    @State private var doneQuery = ""
    @State private var editingTags = false
    @AppStorage("savedTaskTags") private var savedTags = ""
    @State private var newTagName = ""
    @AppStorage("workspaceSidebarCompact") private var compact = false
    @State private var details = false
    private var historyTab: Bool { page == .records || page == .stats }
    @State private var search = ""
    @State private var editing: FocusRecord?
    @State private var pendingDelete: FocusRecord?
    @State private var deleteError: String?
    @State private var settings = false
    @State private var expandedTimer = false
    @State private var pickingTask = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("gentleAnimations") private var animations = true
    private var motion: Animation? { reduceMotion || !animations ? nil : .easeInOut(duration: 0.24) }

    @State private var showingBridgeReview = false
    @State private var showingManualAssistantBridge = false
    @State private var showingBackfillSheet = false
    @State private var showingReflectionSheet = false
    @State private var editingReflection: FocusReflection?
    @State private var reflectionSeedTodo: FocusTodo?
    @State private var justCompletedTodo: FocusTodo?
    @AppStorage("mainArchivedSyncTodosCollapsed") private var isArchivedSyncTodosCollapsed = true
    @State private var newTodoTitle = ""
    @State private var todoDraftError: String?
    @State private var editingTodoID: UUID?
    @State private var editingTodoTitle = ""
    @State private var showingCustomTagAlert = false
    @State private var customTagTargetTodoID: UUID?
    @State private var customTagInput = ""
    @State private var showingNewProjectSheet = false
    @State private var editingProject: FocusProject?
    @State private var pendingDeleteProject: FocusProject?
    @State private var pendingDeleteTodo: FocusTodo?
    @State private var pendingClearCompletedLooseCount: Int?
    @AppStorage("mainCollapsedProjectIDs") private var collapsedProjectIDsRaw = ""
    @State private var inlineSubtaskTitles: [UUID: String] = [:]
    @SwiftUI.FocusState private var focusedSubtaskProjectID: UUID?
    @AppStorage("mainLooseTodosCollapsed") private var isLooseTodosCollapsed = false
    @AppStorage("mainLooseCompletedCollapsed") private var isLooseCompletedCollapsed = true
    @AppStorage("mainCompletedProjectsCollapsed") private var isCompletedProjectsCollapsed = true
    @State private var dropTargetProjectID: UUID?
    @State private var isDropTargetLoose = false
    private var summary: FocusSummary { history.summary(period: period, date: date) }
    private var visibleRecords: [FocusRecord] {
        let records = history.records.sorted { $0.sortTimestamp > $1.sortTimestamp }
        return records.filter { record in
            (search.isEmpty || record.name.localizedCaseInsensitiveContains(search) || record.tags.contains { $0.localizedCaseInsensitiveContains(search) })
                && (!historyTab || selectedCategory == nil || record.hasTag(selectedCategory!))
        }
    }
    var body: some View {
        ZStack {
            workspace.disabled(expandedTimer || pickingTask).accessibilityHidden(expandedTimer || pickingTask)
                .scaleEffect(expandedTimer && motion != nil ? 0.975 : 1)
            if expandedTimer {
                ExpandedTimer(timer: timer, pick: { pickingTask = true }, close: { expandedTimer = false })
                    .disabled(pickingTask).accessibilityHidden(pickingTask)
                    .transition(.scale(scale: 0.9, anchor: UnitPoint(x: 0.38, y: 0.9)).combined(with: .opacity)).zIndex(1)
            }
            if pickingTask {
                Color.black.opacity(0.24).onTapGesture { pickingTask = false }.zIndex(2)
                CardTaskPicker(timer: timer, dismiss: { pickingTask = false }, create: {
                    pickingTask = false
                    editTask(nil)
                }).clipShape(RoundedRectangle(cornerRadius: 16))
                    .shadow(color: .black.opacity(0.2), radius: 24, y: 10)
                    .transition(.scale(scale: 0.96).combined(with: .opacity)).zIndex(3)
            }
        }.clipped().animation(motion, value: expandedTimer).animation(motion, value: pickingTask)
            .background(Garden.paper).foregroundColor(Garden.ink).accentColor(Garden.redFill)
            .onReceive(NotificationCenter.default.publisher(for: .openFocusPreferences)) { _ in
                settings = true
            }
            .onChange(of: history.session.phase) { phase in
                if phase == .work && timer.state.activeAssistantFocusID == nil { expandedTimer = true }
            }
            .onAppear { if timer.state.isTiming || timer.showingCompletion { expandedTimer = true } }
            .onChange(of: history.calendarDay) { newDay in
                if page != .stats { date = newDay }
            }
            .sheet(isPresented: $taskForm) {
                TaskEditor(timer: timer, original: editingTask, initialTitle: "", initialTag: editingTask == nil ? taskTag : nil,
                           upcoming: page == .upcoming) { saved in
                    taskForm = false
                }
            }
            .sheet(item: $editing) { record in
                RecordEditor(record: record, availableCategories: timer.state.allCategories,
                    styles: timer.state.categoryStyles, onCancel: { editing = nil },
                    onSave: { name, tags, styleChanges in
                        // `record` is the sheet's snapshot at open; the expected check
                        // turns a stale draft into a refusal instead of a lost update (P26).
                        let error = timer.editRecord(id: record.id, name: name, tags: tags, styleChanges: styleChanges, expected: record)
                        if error == nil { clearStaleFilter(); editing = nil }
                        return error
                    }, onDelete: {
                        let error = timer.deleteRecord(id: record.id)
                        if error == nil { clearStaleFilter(); editing = nil }
                        return error
                    }).padding(24).frame(width: 440, height: 430).background(Garden.paper)
            }
            .sheet(isPresented: $settings) { MainSettings(timer: timer, bridge: bridge, chatGPTFocus: chatGPTFocus) { settings = false } }
            .sheet(isPresented: $showingBridgeReview) {
                if let bridge {
                    BridgeProposalReviewSheet(bridge: bridge, timer: timer) {
                        showingBridgeReview = false
                    }
                }
            }
            .sheet(isPresented: $showingManualAssistantBridge) {
                ManualAssistantBridgeSheet(timer: timer) { showingManualAssistantBridge = false }
            }
            .sheet(isPresented: $showingBackfillSheet) {
                ManualBackfillSheet(timer: timer, initialDate: date, initialTodoID: timer.state.currentTodoID) {
                    showingBackfillSheet = false
                }
            }
            .sheet(isPresented: $showingReflectionSheet) {
                ReflectionEditorSheet(
                    timer: timer,
                    dayKey: FocusRecord.dayKey(for: justCompletedTodo == nil && reflectionSeedTodo == nil ? date : Date()),
                    todoID: reflectionSeedTodo?.id,
                    todoTitle: reflectionSeedTodo?.title
                ) {
                    reflectionSeedTodo = nil
                    showingReflectionSheet = false
                }
            }
            .sheet(item: $editingReflection) { reflection in
                let linkedTitle = reflection.todoID.flatMap { tid in timer.state.todos.first { $0.id == tid }?.title }
                ReflectionEditorSheet(
                    timer: timer,
                    dayKey: reflection.dayKey,
                    todoID: reflection.todoID,
                    todoTitle: linkedTitle,
                    existing: reflection
                ) {
                    editingReflection = nil
                }
            }
            .sheet(isPresented: $showingNewProjectSheet) {
                NewProjectSheet(suggestedTags: timer.state.knownTags.isEmpty ? Garden.suggestedCategories : timer.state.knownTags,
                                timer: timer, onSave: { name, tags in
                    if let error = timer.addProject(name: name, tags: tags) { return error }
                    showingNewProjectSheet = false
                    return nil
                }, onCancel: {
                    showingNewProjectSheet = false
                })
            }
            .sheet(item: $editingProject) { project in
                EditProjectSheet(project: project,
                                 suggestedTags: timer.state.knownTags.isEmpty ? Garden.suggestedCategories : timer.state.knownTags,
                                 timer: timer, onSave: { name, tags in
                    if let error = timer.updateProject(id: project.id, name: name, tags: tags) { return error }
                    editingProject = nil
                    return nil
                }, onCancel: {
                    editingProject = nil
                })
            }
            .alert("自定义新标签", isPresented: $showingCustomTagAlert) {
                TextField("输入新标签名称", text: $customTagInput)
                Button("确定") {
                    let tag = customTagInput.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
                    if !tag.isEmpty, let id = customTagTargetTodoID {
                        timer.setTodoTags(id: id, tags: [tag])
                    }
                    customTagInput = ""
                    customTagTargetTodoID = nil
                }
                Button("取消", role: .cancel) {
                    customTagInput = ""
                    customTagTargetTodoID = nil
                }
            }
            // Row-level delete needs its own confirmation because the editor sheet is not
            // open on that path. The wording comes from RecordEditor.confirmationMessage so
            // both routes warn identically.
            .alert("删除这段专注记录？", isPresented: deleteConfirmationShown, presenting: pendingDelete) { record in
                Button("取消", role: .cancel) { pendingDelete = nil }.keyboardShortcut(.cancelAction)
                Button("删除记录", role: .destructive) { commitDelete(record) }
            } message: { record in
                Text(RecordEditor.confirmationMessage(for: record))
            }
            .alert("删除大任务？", isPresented: deleteProjectConfirmationShown, presenting: pendingDeleteProject) { project in
                Button("取消", role: .cancel) { pendingDeleteProject = nil }.keyboardShortcut(.cancelAction)
                Button("删除大任务", role: .destructive) {
                    timer.deleteProject(id: project.id)
                    pendingDeleteProject = nil
                }
            } message: { project in
                let subtaskCount = timer.state.todos.filter { $0.projectID == project.id }.count
                Text(DeleteConfirmation.projectMessage(project, subtaskCount: subtaskCount))
            }
            .alert("删除这条待办？", isPresented: deleteTodoConfirmationShown, presenting: pendingDeleteTodo) { todo in
                Button("取消", role: .cancel) { pendingDeleteTodo = nil }.keyboardShortcut(.cancelAction)
                Button("删除待办", role: .destructive) {
                    timer.deleteTodo(id: todo.id)
                    pendingDeleteTodo = nil
                }
            } message: { todo in
                Text(DeleteConfirmation.todoMessage(todo, in: timer.state))
            }
            .alert("清空已完成待办？", isPresented: clearCompletedConfirmationShown, presenting: pendingClearCompletedLooseCount) { _ in
                Button("取消", role: .cancel) { pendingClearCompletedLooseCount = nil }.keyboardShortcut(.cancelAction)
                Button("清空已完成", role: .destructive) {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        timer.clearCompletedLooseTodos()
                    }
                    pendingClearCompletedLooseCount = nil
                }
            } message: { count in
                Text(DeleteConfirmation.clearCompletedLooseMessage(count: count))
            }
            // P16: the popover is the other half of this pair — its edits and deletes can
            // empty out the category this window's filter points at. Re-check against the
            // shared list whenever it changes, not only after this view's own save.
            .onChange(of: history.records) { _ in clearStaleFilter() }
    }
    private var workspace: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                if !compact {
                    WorkspaceSidebar(page: page, open: navigate, settings: { settings = true })
                        .transition(.move(edge: .leading))
                    Divider()
                }
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 10) {
                        if let message = deleteError {
                            HStack {
                                Text(message).foregroundColor(Garden.red)
                                Spacer()
                                Button("知道了") { deleteError = nil }
                            }.font(.caption)
                        }
                        if let bridge {
                            BridgePendingBanner(bridge: bridge, isStorageLocked: history.session.storageError != nil,
                                                onOpenReview: { showingBridgeReview = true },
                                                onOpenSettings: { settings = true })
                        }
                        VStack(alignment: .leading, spacing: 12) { centralPane }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        if let completed = justCompletedTodo {
                            CompletionReflectionToastBar(
                                todoTitle: completed.title,
                                isDisabled: history.session.storageError != nil,
                                onWrite: {
                                    reflectionSeedTodo = completed
                                    justCompletedTodo = nil
                                    showingReflectionSheet = true
                                }, onSkip: { justCompletedTodo = nil })
                        }
                        if page == .today {
                            TimerCard(timer: timer, expanded: $expandedTimer, pick: { pickingTask = true })
                        } else if let error = history.session.storageError {
                            Text(error).font(.caption).foregroundColor(Garden.red)
                            Button(timer.storageRetryTitle) { timer.retryStorage() }
                        }
                    }.padding(16).environment(\.layoutDirection, .leftToRight)
                    Divider()
                    activityPane.frame(width: min(570, (geometry.size.width - (compact ? 0 : 164)) * 0.47))
                        .environment(\.layoutDirection, .leftToRight)
                }.environment(\.layoutDirection, page == .stats ? .rightToLeft : .leftToRight)
            }.animation(motion, value: compact)
        }
    }

    private var tools: some View {
        HStack(spacing: 10) {
            Button { compact.toggle() } label: { Image(systemName: "sidebar.left") }
                .accessibilityLabel("开关边栏").help("开关边栏")
            Menu {
                Button("计划") { navigate(.upcoming) }
                Button("项目") { navigate(.projects) }
                Button("助手提案") { showingManualAssistantBridge = true }
                Button("设置") { settings = true }
            } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 24).help("计划、项目与助手")
            if page == .upcoming || page == .projects { Text(page.rawValue).font(.headline) }
        }.buttonStyle(.plain)
    }

    private func navigate(_ next: WorkspacePage) {
        if !(historyTab && (next == .records || next == .stats)) {
            selectedCategory = nil
            search = ""
        }
        page = next
        taskTag = nil
    }

    private func editTask(_ task: FocusTodo?) {
        editingTask = task
        taskForm = true
    }

    @ViewBuilder private var centralPane: some View {
        switch page {
        case .records, .stats:
            HStack {
                if page == .records { tools }
                TextField("搜索记录", text: $search).textFieldStyle(.roundedBorder)
                Menu(selectedCategory ?? "标签") {
                    Button("所有标签") { selectedCategory = nil }
                    ForEach(timer.state.allTags, id: \.self) { tag in Button(tag) { selectedCategory = tag } }
                }.frame(maxWidth: 86)
                Button { showingBackfillSheet = true } label: { Image(systemName: "plus.circle").font(.title2) }
                    .buttonStyle(.plain).disabled(history.session.storageError != nil).help("补录专注")
            }
            recordList(rows: visibleRecords)
        case .projects:
            tools
            todoPanel
        default:
            taskPane
        }
    }

    private var activityPane: some View {
        ScrollView {
          VStack(spacing: 13) {
            HStack {
                if page == .stats { tools }
                Spacer()
                Button { expandedTimer = true } label: {
                    GardenArt(name: "PixelTomato", activity: timer.windowActivity).frame(width: 30, height: 30)
                }.buttonStyle(.plain).help("进入专注视图").accessibilityLabel("专注视图")
            }
            PixelActivity(activity: history.activity, today: history.calendarDay, date: date) {
                date = $0
                period = .day
            }
            HStack(spacing: 3) {
                ForEach(FocusPeriod.allCases) { choice in
                    Button { period = choice } label: {
                        Text(choice == .day ? "天" : choice.rawValue)
                            .frame(maxWidth: .infinity, minHeight: 23)
                            .background(period == choice ? Garden.surface : .clear, in: Capsule())
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(choice.rawValue + "视图").accessibilityValue(period == choice ? "已选择" : "")
                }
            }.padding(3).background(Garden.surfaceMuted, in: Capsule())
            HStack {
                Button { step(-1) } label: { Image(systemName: "chevron.left.circle.fill") }
                    .accessibilityLabel("上一" + period.rawValue)
                Spacer()
                VStack(spacing: 5) {
                    Button(dateTitle) { date = Date() }.font(.caption).foregroundColor(Garden.muted).help("回到今天")
                    Text(summary.totals.reportedSeconds == 0 ? "0分钟" : focusDuration(TimeInterval(summary.totals.reportedSeconds))).font(.system(size: 25, weight: .semibold, design: .rounded))
                }
                Spacer()
                Button { step(1) } label: { Image(systemName: "chevron.right.circle.fill") }
                    .accessibilityLabel("下一" + period.rawValue).disabled(summary.interval.end > Date())
            }.font(.title2).buttonStyle(.plain)
            ActivityPlot(summary: summary, period: period) { target in
                date = target
                period = period == .year ? .month : .day
            }.frame(height: 168)
            if !historyTab && summary.totals.reportedSeconds > 0 {
                FocusBreakdown(summary: summary, styles: timer.state.categoryStyles)
            }
            if historyTab {
                DisclosureGroup("分类与复盘", isExpanded: $details) {
                    summaryPanel
                    Button("记一句") { reflectionSeedTodo = nil; showingReflectionSheet = true }
                    let notes = history.reviewStats(period: period, date: date).reflections
                    if !notes.isEmpty { reflectionsStrip(notes) }
                }
            }
          }.padding(18)
        }.background(Garden.cardSurface)
    }

    private var tasks: [FocusTodo] {
        let today = history.calendarDay
        if page == .done {
            return timer.state.todos.filter { $0.isCompleted && !$0.isArchivedBySync && (doneQuery.isEmpty || $0.title.localizedCaseInsensitiveContains(doneQuery)) }
                .sorted { ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt) }
        }
        let filtered = timer.state.pendingTodos.filter { item in
            if page == .tags {
                guard let taskTag else { return true }
                return item.tags.contains { FocusRecord.sameTag($0, taskTag) }
            }
            return item.plan.upcoming(at: today, calendar: .current) == (page == .upcoming)
        }
        return order.sorted(filtered, seconds: history.activity.byTask)
    }

    private var taskPane: some View {
        let rows = tasks
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                tools
                if page == .done {
                    TextField("搜索已完成任务", text: $doneQuery).textFieldStyle(.roundedBorder)
                }
                Spacer(minLength: 0)
                if page == .tags && taskTag == nil {
                    Button(editingTags ? "完成" : "编辑") { editingTags.toggle() }
                } else {
                    if page != .done {
                        Menu {
                            Picker("排序方式", selection: $order) {
                                ForEach(TaskOrder.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                            }
                        } label: { Image(systemName: "arrow.up.arrow.down") }
                            .menuStyle(.borderlessButton).frame(width: 40).accessibilityLabel("排序方式")
                    }
                    Button { editTask(nil) } label: { Image(systemName: "plus.circle").font(.title2) }
                        .buttonStyle(.plain).foregroundColor(Garden.red).help("新建任务").accessibilityLabel("新建任务")
                        .disabled(history.session.storageError != nil).keyboardShortcut("n", modifiers: .command)
                }
            }.frame(height: 32)
            if page == .tags && taskTag == nil {
                tagIndex
            } else {
                if let tag = taskTag {
                    HStack {
                        Button("‹  #" + tag) { taskTag = nil }
                        Spacer()
                        Button("查看相关记录") { navigate(.records); selectedCategory = tag }
                    }
                }
                if rows.isEmpty {
                    VStack(spacing: 10) {
                        GardenArt(name: "PixelSprout", activity: timer.windowActivity).frame(width: 52, height: 48)
                        Text(emptyText).font(.callout).foregroundColor(Garden.muted)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(rows.indices, id: \.self) { index in
                                if page == .done && startsMonth(rows, index) {
                                    Text((rows[index].completedAt ?? rows[index].createdAt).formatted(.dateTime.year().month(.wide)))
                                        .font(.headline).padding(.vertical, 7)
                                }
                                planRow(rows[index]).id(rows[index].id)
                                Divider().padding(.leading, 36)
                            }
                        }
                    }
                }
            }
        }
    }

    private func startsMonth(_ rows: [FocusTodo], _ i: Int) -> Bool {
        i == 0 || !Calendar.current.isDate(rows[i].completedAt ?? rows[i].createdAt,
            equalTo: rows[i-1].completedAt ?? rows[i-1].createdAt, toGranularity: .month)
    }

    private var tagIndex: some View {
        let saved = savedTags.components(separatedBy: "\n")
        let tags = FocusRecord.normalizedTags(timer.state.knownTags + saved)
        return ScrollView {
            VStack(spacing: 12) {
                HStack {
                    TextField("添加标签", text: $newTagName).textFieldStyle(.plain).onSubmit(addTag)
                    Button(action: addTag) { Image(systemName: "plus.circle").font(.title2) }.buttonStyle(.plain)
                }.padding(10).background(Garden.surface).cornerRadius(9)
                ForEach(tags, id: \.self) { tag in
                    HStack {
                        Button { taskTag = tag } label: {
                            HStack {
                                Text("#").foregroundColor(Garden.muted)
                                Text(tag)
                                Spacer()
                                Text(String(timer.state.pendingTodos.filter { row in
                                    row.tags.contains { FocusRecord.sameTag($0, tag) }
                                }.count)).font(.caption).padding(6).background(Garden.surfaceMuted, in: Circle())
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if editingTags && !timer.state.knownTags.contains(tag) {
                            Button("移除") { savedTags = saved.filter { $0 != tag }.joined(separator: "\n") }
                        }
                    }.padding(.horizontal, 6)
                }
            }
        }
    }

    private func addTag() {
        let new = newTagName.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "#")))
        guard !new.isEmpty else { return }
        savedTags = FocusRecord.normalizedTags(savedTags.components(separatedBy: "\n") + [new]).joined(separator: "\n")
        newTagName = ""
    }

    private var emptyText: String {
        switch page {
        case .done: return "完成的任务会收在这里"
        case .upcoming: return "设置未来的开始日期，任务会在当天进入「今天」"
        case .tags: return "没有符合条件的待办"
        default: return "今天还没有待办，也可以直接自由专注"
        }
    }

    private func planRow(_ item: FocusTodo) -> some View {
        let start: (() -> Void)? = item.isCompleted || history.session.phase != .idle ? nil : {
            guard timer.state.phase == .idle, timer.state.validTodo(for: item.id) != nil else { return }
            timer.selectCurrentTodo(item.id)
            if timer.state.currentTodoID == item.id {
                timer.startWork()
                expandedTimer = timer.state.phase == .work
            }
        }
        return PlanRow(todo: item, seconds: history.activity.byTask[item.id, default: 0],
                project: timer.state.project(for: item.projectID)?.name,
                selected: timer.state.currentTodoID == item.id,
                today: history.calendarDay,
                toggle: { toggleTodoWithPrompt(item) }, start: start,
                select: { timer.selectCurrentTodo(item.id) },
                edit: { editTask(item) },
                pin: {
                    var plan = item.plan
                    plan.pinned.toggle()
                    deleteError = timer.saveTask(item, title: item.title, tags: item.tags, plan: plan)
                }, remove: { pendingDeleteTodo = item })
            .disabled(history.session.storageError != nil)
    }

    /// `.alert(presenting:)` wants a Bool binding plus the item. Deriving the Bool from
    /// pendingDelete means dismissing the alert can never leave a stale record behind.
    private var deleteConfirmationShown: Binding<Bool> {
        Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
    }
    private var deleteProjectConfirmationShown: Binding<Bool> {
        Binding(get: { pendingDeleteProject != nil }, set: { if !$0 { pendingDeleteProject = nil } })
    }
    private var deleteTodoConfirmationShown: Binding<Bool> {
        Binding(get: { pendingDeleteTodo != nil }, set: { if !$0 { pendingDeleteTodo = nil } })
    }
    private var clearCompletedConfirmationShown: Binding<Bool> {
        Binding(get: { pendingClearCompletedLooseCount != nil }, set: { if !$0 { pendingClearCompletedLooseCount = nil } })
    }
    /// Drop the active category filter when the record just edited or deleted was the last
    /// one carrying it, so the view never rests on a category that no longer exists.
    private func clearStaleFilter() {
        // Overview filters by primary category, history by any tag; the predicate lives in
        // FocusState so both semantics are covered by the domain suite.
        if let category = selectedCategory,
           !timer.state.categoryFilterStillMatches(category, primaryOnly: !historyTab) {
            selectedCategory = nil
        }
    }
    private func commitDelete(_ record: FocusRecord) {
        pendingDelete = nil
        deleteError = timer.deleteRecord(id: record.id)
        if deleteError == nil { clearStaleFilter() }
    }
    private var dateTitle: String {
        let format = DateFormatter(); format.locale = Locale(identifier: "zh_CN")
        format.dateFormat = period == .month ? "yyyy年 M月" : "M月d日"
        if period == .week { return "\(format.string(from: summary.interval.start)) — \(format.string(from: summary.interval.end.addingTimeInterval(-1)))" }
        if period == .year { format.dateFormat = "yyyy年" }
        if period == .day { format.dateFormat = "yyyy年 M月d日 EEEE" }
        return format.string(from: date)
    }
    private func step(_ value: Int) {
        if let next = Calendar.current.date(byAdding: period == .week ? .day : period.component, value: period == .week ? value * 7 : value, to: date) { date = min(Date(), next) }
    }
    /// Selection and toggle-off use the same identity as `clearStaleFilter` and the chart
    /// filter. Plain `==` missed equivalent spellings ("Straße"/"STRASSE"), leaving the
    /// row unhighlighted while the chart stayed filtered, and clicking it re-filtered
    /// instead of clearing.
    private func isSelected(_ category: String) -> Bool {
        selectedCategory.map { FocusRecord.sameTag($0, category) } ?? false
    }
    private var summaryPanel: some View {
        let stats = history.reviewStats(period: period, date: date)
        return VStack(alignment: .leading, spacing: 8) {
            Text(period == .day ? (Calendar.current.isDateInToday(date) ? "今日专注" : "当日专注") : period == .week ? "本周专注" : period == .year ? "本年专注" : "本月专注")
                .font(.system(size: 12))
                .foregroundColor(Garden.muted)
            Text(summary.totals.reportedSeconds == 0 ? "0分钟" : focusDuration(TimeInterval(summary.totals.reportedSeconds)))
                .font(.system(size: 36, weight: .semibold, design: .rounded))
                .foregroundColor(Garden.red)
                .minimumScaleFactor(0.72)
                .lineLimit(1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("计时 \(focusDuration(stats.liveSeconds))")
                    if stats.backfillSeconds > 0 {
                        Text("补录 \(focusDuration(stats.backfillSeconds))\(stats.hasEstimated ? "≈" : "")")
                    }
                }
                HStack(spacing: 8) {
                    Text("完成任务 \(stats.completedTodosCount) 项")
                    Text("·")
                    Text("成果笔记 \(stats.reflections.count) 条")
                }
            }
            .font(.system(size: 11))
            .foregroundColor(Garden.muted)
            ScrollView {
                VStack(spacing: 7) {
                    ForEach(showAllCategories ? summary.categories : Array(summary.categories.prefix(5))) { category in
                        Button { selectedCategory = isSelected(category.name) ? nil : category.name } label: {
                            HStack {
                                Rectangle().fill(Garden.color(category.name, styles: timer.state.categoryStyles)).frame(width: 10, height: 10)
                                Text(category.name).lineLimit(1)
                                Spacer()
                                Text(focusDuration(TimeInterval(category.reportedSeconds))).foregroundColor(Garden.muted)
                            }.font(.system(size: 13)).padding(.vertical, 2)
                                .background(isSelected(category.name) ? Garden.chipMutedBackground : .clear)
                        }.buttonStyle(.plain)
                            .accessibilityLabel("筛选主分类：\(category.name)，\(focusDuration(TimeInterval(category.reportedSeconds)))")
                            .accessibilityValue(isSelected(category.name) ? "已选中" : "未选中")
                    }
                    if summary.categories.count > 5 {
                        Button(showAllCategories ? "收起标签" : "展开其余 \(summary.categories.count - 5) 个标签") { showAllCategories.toggle() }
                            .buttonStyle(.plain).font(.caption).foregroundColor(Garden.muted).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if summary.categories.isEmpty { Text("专注之后，再来看看时间的去向。").font(.caption).foregroundColor(Garden.muted) }
                }.padding(.trailing, 8)
            }
            HStack {
                GardenArt(name: "PixelSprout", activity: timer.windowActivity).frame(width: 30, height: 24)
                Text("每一段投入，都有迹可循").font(.caption2).foregroundColor(Garden.muted)
                Spacer()
            }
        }
    }
    private var todoPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("待办").font(.system(size: 17, weight: .semibold))
                Text("\(timer.state.pendingTodos.count) 项未完成")
                    .font(.caption).foregroundColor(Garden.muted)
                Spacer()
                Button {
                    showingNewProjectSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 11))
                        Text("新建大任务")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(Garden.red)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: Garden.cornerSmall)
                            .fill(Garden.red.opacity(0.08))
                    )
                }
                .buttonStyle(.plain)
                .help("新建大任务")
            }

            HStack(spacing: 8) {
                TextField("添加待办...", text: $newTodoTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: Garden.cornerSmall)
                            .fill(Garden.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Garden.cornerSmall)
                            .stroke(Garden.inputBorder, lineWidth: 1)
                    )
                    .onSubmit { addTodo() }
                Button { addTodo() } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .foregroundColor(Garden.onAccent)
                        .background(Circle().fill(Garden.redFill))
                }
                .buttonStyle(.plain)
                .disabled(newTodoTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("添加待办")
            }

            if let todoDraftError {
                Text(todoDraftError).font(.caption).foregroundColor(Garden.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if timer.state.todos.isEmpty && timer.state.projects.isEmpty {
                VStack(spacing: 8) {
                    GardenArt(name: "PixelSprout", activity: timer.windowActivity)
                        .frame(width: 46, height: 35)
                    Text("把下一件想做的事写在这里")
                        .font(.system(size: 14, weight: .medium))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        let activeProjects = timer.state.projects.filter { !$0.isCompleted }
                        let looseTodos = timer.state.todos.filter { $0.projectID == nil && !$0.isArchivedBySync }
                        let completedProjects = timer.state.projects.filter { $0.isCompleted }
                        let archivedSyncTodos = timer.state.todos.filter { $0.isArchivedBySync }

                        ForEach(activeProjects) { project in
                            projectCard(project)
                        }

                        if !looseTodos.isEmpty || !activeProjects.isEmpty {
                            looseTodosSection(looseTodos: looseTodos, hasProjects: !activeProjects.isEmpty)
                        }

                        if !completedProjects.isEmpty {
                            completedProjectsSection(completedProjects: completedProjects)
                        }

                        if !archivedSyncTodos.isEmpty {
                            archivedSyncTodosSection(archivedSyncTodos)
                        }
                    }
                    .padding(.trailing, 6)
                }
            }
        }
    }

    private func isProjectCollapsed(_ id: UUID) -> Bool {
        collapsedProjectIDsRaw.split(separator: ",").contains { String($0) == id.uuidString }
    }

    private func setProjectCollapsed(_ id: UUID, collapsed: Bool) {
        var ids = collapsedProjectIDsRaw.split(separator: ",").map(String.init).filter { !$0.isEmpty }
        let target = id.uuidString
        if collapsed {
            if !ids.contains(target) { ids.append(target) }
        } else {
            ids.removeAll { $0 == target }
        }
        collapsedProjectIDsRaw = ids.joined(separator: ",")
    }

    private func projectDropBinding(for id: UUID) -> Binding<Bool> {
        Binding(
            get: { dropTargetProjectID == id },
            set: { targeted in
                if targeted { dropTargetProjectID = id }
                else if dropTargetProjectID == id { dropTargetProjectID = nil }
            }
        )
    }

    private func handleTodoDrop(providers: [NSItemProvider], targetProjectID: UUID?, before targetTodoID: UUID?) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let raw = object as? NSString,
                  let sourceID = UUID(uuidString: raw as String),
                  sourceID != targetTodoID else { return }
            DispatchQueue.main.async {
                timer.relocateTodo(id: sourceID, toProject: targetProjectID, before: targetTodoID)
            }
        }
        return true
    }

    @ViewBuilder
    private func projectCard(_ project: FocusProject) -> some View {
        let isCollapsed = isProjectCollapsed(project.id)
        let subtasks = timer.state.todos.filter { $0.projectID == project.id && !$0.isArchivedBySync }
        let completedCount = subtasks.filter(\.isCompleted).count
        let totalCount = subtasks.count
        let projSecs = timer.state.focusSeconds(forProject: project.id)
        let isDropTarget = dropTargetProjectID == project.id

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        setProjectCollapsed(project.id, collapsed: !isCollapsed)
                    }
                } label: {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Garden.muted)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)

                Image(systemName: "folder.fill")
                    .font(.system(size: 13))
                    .foregroundColor(Garden.red.opacity(0.85))

                Text(project.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Garden.ink)
                    .lineLimit(1)

                if let mainTag = project.tags.first {
                    Text("#\(mainTag)")
                        .font(.caption2.weight(.medium))
                        .foregroundColor(Garden.color(mainTag, styles: timer.state.categoryStyles))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Garden.color(mainTag, styles: timer.state.categoryStyles).opacity(0.12))
                        .cornerRadius(3)
                }

                if totalCount > 0 {
                    Text("\(completedCount)/\(totalCount)")
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(Garden.muted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Garden.chipMutedBackground)
                        .cornerRadius(3)
                }

                if projSecs > 0 {
                    Text("🎯 \(focusDuration(projSecs.rounded()))")
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(Garden.red)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Garden.red.opacity(0.08))
                        .cornerRadius(3)
                }

                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        timer.toggleProjectCompleted(id: project.id)
                    }
                } label: {
                    GardenActionIcon(name: "circle", pointSize: 14, color: Garden.muted, targetSize: 22)
                }
                .buttonStyle(.plain)
                .help("完成大任务")
                .accessibilityLabel("完成大任务：\(project.name)")

                Menu {
                    Button("添加子任务") {
                        setProjectCollapsed(project.id, collapsed: false)
                        if inlineSubtaskTitles[project.id] == nil {
                            inlineSubtaskTitles[project.id] = ""
                        }
                        DispatchQueue.main.async {
                            focusedSubtaskProjectID = project.id
                        }
                    }
                    Divider()
                    Button("编辑大任务") {
                        editingProject = project
                    }
                    Button("标记完成") {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            timer.toggleProjectCompleted(id: project.id)
                        }
                    }
                    Divider()
                    Button("删除大任务", role: .destructive) {
                        pendingDeleteProject = project
                    }
                } label: {
                    GardenActionIcon(name: "ellipsis", pointSize: 12, color: Garden.muted)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 20, height: 20)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Garden.projectHeaderSurface)
            .cornerRadius(Garden.cornerSmall)

            if !isCollapsed {
                VStack(alignment: .leading, spacing: 3) {
                    if subtasks.isEmpty {
                        Text("暂无子任务")
                            .font(.caption)
                            .foregroundColor(Garden.muted)
                            .padding(.leading, 28)
                            .padding(.vertical, 4)
                    } else {
                        ForEach(subtasks) { subtask in
                            todoRow(subtask, isSubtask: true)
                                .onDrag {
                                    NSItemProvider(object: subtask.id.uuidString as NSString)
                                }
                                .onDrop(of: [UTType.text], isTargeted: nil) { providers in
                                    handleTodoDrop(providers: providers, targetProjectID: project.id, before: subtask.id)
                                }
                        }
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(Garden.muted)
                            .frame(width: 14)
                        TextField("添加子任务...", text: Binding(
                            get: { inlineSubtaskTitles[project.id] ?? "" },
                            set: { inlineSubtaskTitles[project.id] = $0 }
                        ))
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .focused($focusedSubtaskProjectID, equals: project.id)
                        .onSubmit {
                            commitInlineSubtask(for: project.id)
                        }
                        if !(inlineSubtaskTitles[project.id] ?? "").isEmpty {
                            Button {
                                commitInlineSubtask(for: project.id)
                            } label: {
                                GardenActionIcon(name: "return", pointSize: 10, color: Garden.red)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.leading, 26)
                    .padding(.trailing, 8)
                    .padding(.vertical, 4)
                }
                .padding(.top, 3)
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: Garden.cornerMedium)
                .fill(Garden.projectBodySurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Garden.cornerMedium)
                .stroke(isDropTarget ? Garden.red.opacity(0.55) : Garden.projectBorder, lineWidth: isDropTarget ? 1.5 : 1)
        )
        .onDrop(of: [UTType.text], isTargeted: projectDropBinding(for: project.id)) { providers in
            handleTodoDrop(providers: providers, targetProjectID: project.id, before: nil)
        }
    }

    private func commitInlineSubtask(for projectID: UUID) {
        guard let text = inlineSubtaskTitles[projectID], !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let (title, tags) = FocusTodo.parseInput(text)
        guard !title.isEmpty else { return }
        todoDraftError = timer.addTodo(title, tags: tags, projectID: projectID)
        if todoDraftError == nil { inlineSubtaskTitles[projectID] = "" }
    }

    @ViewBuilder
    private func looseTodosSection(looseTodos: [FocusTodo], hasProjects: Bool) -> some View {
        let activeLoose = looseTodos.filter { !$0.isCompleted }
        let completedLoose = looseTodos.filter { $0.isCompleted }

        if hasProjects {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            isLooseTodosCollapsed.toggle()
                        }
                    } label: {
                        Image(systemName: isLooseTodosCollapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(Garden.muted)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)

                    Image(systemName: "tray.fill")
                        .font(.system(size: 12))
                        .foregroundColor(Garden.muted)

                    Text("独立待办")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Garden.ink)

                    Text("\(activeLoose.count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(Garden.muted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Garden.chipMutedBackground)
                        .cornerRadius(3)

                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)

                if !isLooseTodosCollapsed {
                    if activeLoose.isEmpty && completedLoose.isEmpty {
                        Text("暂无待办")
                            .font(.caption)
                            .foregroundColor(Garden.muted)
                            .padding(.leading, 28)
                            .padding(.vertical, 4)
                    } else {
                        ForEach(activeLoose) { todo in
                            todoRow(todo, isSubtask: false)
                                .onDrag {
                                    NSItemProvider(object: todo.id.uuidString as NSString)
                                }
                                .onDrop(of: [UTType.text], isTargeted: nil) { providers in
                                    handleTodoDrop(providers: providers, targetProjectID: nil, before: todo.id)
                                }
                        }
                        if !completedLoose.isEmpty {
                            completedLooseSection(completedLoose)
                        }
                    }
                }
            }
            .padding(4)
            .background(
                RoundedRectangle(cornerRadius: Garden.cornerMedium)
                    .fill(Garden.looseBodySurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Garden.cornerMedium)
                    .stroke(isDropTargetLoose ? Garden.red.opacity(0.55) : Garden.looseBorder, lineWidth: isDropTargetLoose ? 1.5 : 1)
            )
            .onDrop(of: [UTType.text], isTargeted: $isDropTargetLoose) { providers in
                handleTodoDrop(providers: providers, targetProjectID: nil, before: nil)
            }
        } else {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(activeLoose) { todo in
                    todoRow(todo, isSubtask: false)
                        .onDrag {
                            NSItemProvider(object: todo.id.uuidString as NSString)
                        }
                        .onDrop(of: [UTType.text], isTargeted: nil) { providers in
                            handleTodoDrop(providers: providers, targetProjectID: nil, before: todo.id)
                        }
                }
                if !completedLoose.isEmpty {
                    completedLooseSection(completedLoose)
                }
            }
        }
    }

    @ViewBuilder
    private func completedLooseSection(_ completedLoose: [FocusTodo]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        isLooseCompletedCollapsed.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isLooseCompletedCollapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("已完成 (\(completedLoose.count))")
                            .font(.caption.weight(.medium))
                    }
                    .foregroundColor(Garden.muted)
                }
                .buttonStyle(.plain)
                Spacer()
                Button("清空") {
                    pendingClearCompletedLooseCount = completedLoose.count
                }
                .font(.caption2)
                .buttonStyle(.plain)
                .foregroundColor(Garden.muted)
                .help("清空已完成的独立待办")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)

            if !isLooseCompletedCollapsed {
                ForEach(completedLoose) { todo in
                    todoRow(todo, isSubtask: false)
                }
            }
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private func completedProjectsSection(completedProjects: [FocusProject]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    isCompletedProjectsCollapsed.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isCompletedProjectsCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                    Text("已完成大任务 (\(completedProjects.count))")
                        .font(.caption.weight(.medium))
                    Spacer()
                }
                .foregroundColor(Garden.muted)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)

            if !isCompletedProjectsCollapsed {
                ForEach(completedProjects) { project in
                    let subtasks = timer.state.todos.filter { $0.projectID == project.id }
                    let completedCount = subtasks.filter(\.isCompleted).count
                    let projSecs = timer.state.focusSeconds(forProject: project.id)

                    HStack(spacing: 7) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                timer.toggleProjectCompleted(id: project.id)
                            }
                        } label: {
                            GardenActionIcon(name: "checkmark.circle.fill", pointSize: 14, color: Garden.red, targetSize: 20)
                        }
                        .buttonStyle(.plain)
                        .help("还原为未完成")
                        .accessibilityLabel("还原大任务：\(project.name)")

                        Text(project.name)
                            .font(.caption)
                            .strikethrough()
                            .lineLimit(1)

                        if !subtasks.isEmpty {
                            Text("\(completedCount)/\(subtasks.count)")
                                .font(.caption2.monospacedDigit())
                                .foregroundColor(Garden.muted)
                        }
                        if projSecs > 0 {
                            Text(focusDuration(projSecs.rounded()))
                                .font(.caption2.monospacedDigit())
                                .foregroundColor(Garden.muted)
                        }
                        Spacer()
                        Button("删除", role: .destructive) {
                            pendingDeleteProject = project
                        }
                        .font(.caption2)
                        .buttonStyle(.plain)
                        .foregroundColor(Garden.muted)
                    }
                    .foregroundColor(Garden.muted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func todoRow(_ todo: FocusTodo, isSubtask: Bool = false) -> some View {
        let isCurrent = timer.state.currentTodoID == todo.id
        let isStorageBlocked = history.session.storageError != nil
        TodoRowView(
            todo: todo,
            isSubtask: isSubtask,
            isCurrent: isCurrent,
            isBlocked: history.session.isTiming || history.session.needsAttention || isStorageBlocked,
            isStorageBlocked: isStorageBlocked,
            timer: timer,
            editingTodoID: $editingTodoID,
            editingTodoTitle: $editingTodoTitle,
            onStartCustomTag: { id in
                customTagTargetTodoID = id
                customTagInput = ""
                showingCustomTagAlert = true
            },
            onNewProject: {
                showingNewProjectSheet = true
            },
            onRequestDelete: { item in
                if DeleteConfirmation.needsTodoConfirmation(item, in: timer.state) {
                    pendingDeleteTodo = item
                } else {
                    timer.deleteTodo(id: item.id)
                }
            },
            onToggleTodo: { item in
                toggleTodoWithPrompt(item)
            }
        )
    }

    private func toggleTodoWithPrompt(_ todo: FocusTodo) {
        let wasCompleted = todo.isCompleted
        timer.toggleTodo(id: todo.id)
        if history.session.storageError == nil,
           !wasCompleted,
           let updated = timer.state.todos.first(where: { $0.id == todo.id }),
           updated.isCompleted {
            justCompletedTodo = updated
        } else if justCompletedTodo?.id == todo.id {
            justCompletedTodo = nil
        }
    }

    @ViewBuilder
    private func archivedSyncTodosSection(_ archived: [FocusTodo]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    isArchivedSyncTodosCollapsed.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isArchivedSyncTodosCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                    Text("已从计划归档 (\(archived.count))")
                        .font(.caption.weight(.medium))
                    Spacer()
                }
                .foregroundColor(Garden.muted)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)

            if !isArchivedSyncTodosCollapsed {
                ForEach(archived) { todo in
                    let todoSecs = timer.state.focusSeconds(forTodo: todo.id)
                    HStack(spacing: 7) {
                        Image(systemName: todo.isCompleted ? "checkmark.circle.fill" : "archivebox")
                            .font(.system(size: 12))
                            .foregroundColor(todo.isCompleted ? Garden.red : Garden.muted)
                        Text(todo.title)
                            .font(.caption)
                            .strikethrough(todo.isCompleted)
                            .lineLimit(1)
                        Spacer()
                        if todoSecs > 0 {
                            Text(focusDuration(todoSecs.rounded()))
                                .font(.caption2.monospacedDigit())
                                .foregroundColor(Garden.muted)
                        }
                    }
                    .foregroundColor(Garden.muted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                }
            }
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private func reflectionsStrip(_ items: [FocusReflection]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("成果与复盘笔记 (\(items.count))")
                .font(.caption.weight(.semibold))
                .foregroundColor(Garden.muted)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(items) { item in
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.takeaway)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .lineLimit(2)
                                HStack(spacing: 6) {
                                    Text(item.dayKey)
                                    if let mood = item.moodTag { Text("· \(mood)") }
                                    if let blocker = item.blocker { Text("· 卡点：\(blocker)").lineLimit(1) }
                                }
                                .font(.caption2)
                                .foregroundColor(Garden.muted)
                            }
                            Spacer(minLength: 6)
                            if item.source.isManualAssistantOnly {
                                Text("🔒 仅本地")
                                    .font(.caption2)
                                    .foregroundColor(Garden.muted)
                                    .help("手动助手笔记不会进入 Muse 导出")
                            } else {
                                Button {
                                    _ = timer.setReflectionShared(id: item.id, shared: !item.shareWithMuse)
                                } label: {
                                    Text(item.shareWithMuse ? "↗ 已共享" : "🔒 仅本地")
                                        .font(.caption2.weight(.medium))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(item.shareWithMuse ? Garden.red.opacity(0.12) : Garden.chipMutedBackground)
                                        .foregroundColor(item.shareWithMuse ? Garden.red : Garden.muted)
                                        .cornerRadius(4)
                                }
                                .buttonStyle(.plain)
                                .disabled(history.session.storageError != nil)
                                .help(item.shareWithMuse ? "当前允许 Muse 读取，点按改回仅本地" : "仅保存在本机，点按允许 Muse 复盘读取")
                            }

                            Button { editingReflection = item } label: {
                                GardenActionIcon(name: "pencil", pointSize: 11, color: Garden.muted, targetSize: 20)
                            }
                            .buttonStyle(.plain)
                            .disabled(history.session.storageError != nil)
                        }
                        .padding(7)
                        .background(Garden.surface)
                        .cornerRadius(Garden.cornerSmall)
                    }
                }
            }
            .frame(maxHeight: 110)
        }
        .padding(.top, 4)
    }

    private func addTodo() {
        let (title, tags) = FocusTodo.parseInput(newTodoTitle)
        guard !title.isEmpty else { return }
        todoDraftError = timer.addTodo(title, tags: tags, projectID: nil)
        if todoDraftError == nil { newTodoTitle = "" }
    }

    private struct RecordSection: Identifiable {
        let id: String
        let records: [FocusRecord]
    }

    private func sections(_ rows: [FocusRecord]) -> [RecordSection] {
        guard historyTab else { return [RecordSection(id: "", records: rows)] }
        // Group by local start day. Each history row occurs exactly once.
        // The charts split the same row at midnight for daily totals.
        let grouped = Dictionary(grouping: rows) { row -> String in
            if row.precision == .durationOnly { return row.resolvedOccurredDayKey() ?? "未指定日期" }
            return FocusRecord.dayKey(for: row.sortTimestamp)
        }
        return grouped.keys.sorted(by: >).map { RecordSection(id: $0, records: grouped[$0] ?? []) }
    }

    private func recordList(rows: [FocusRecord]) -> some View {
        ZStack(alignment: .bottomTrailing) {
            if rows.isEmpty {
                VStack(spacing: 10) {
                    Text(historyTab ? "没有匹配的记录" : "暂无专注记录").font(.headline)
                    if historyTab && (selectedCategory != nil || !search.isEmpty) {
                        Text("试试其他关键词，或清除标签筛选。")
                            .font(.caption).foregroundColor(Garden.muted)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(sections(rows)) { group in
                            if historyTab {
                                HStack {
                                    Text(group.id).font(.headline)
                                    Spacer()
                                    Text("共 " + focusDuration(TimeInterval(FocusTotals(records: group.records) { $0.seconds }.reportedSeconds)))
                                        .font(.caption.monospacedDigit()).foregroundColor(Garden.muted)
                                }.padding(.vertical, 10).help("按开始日期分组，显示组内记录的完整时长")
                            }
                            ForEach(group.records) { record in
                                RecordRowView(
                                    record: record,
                                    historyTab: historyTab,
                                    period: period,
                                    summaryInterval: summary.interval,
                                    categoryStyles: timer.state.categoryStyles,
                                    onEdit: { editing = record },
                                    onDelete: { pendingDelete = record }
                                )
                                Rectangle().fill(Garden.line.opacity(0.55)).frame(height: 1)
                            }
                        }
                    }.padding(.trailing, 12)
                }
            }
        }.frame(maxHeight: .infinity)
    }
}

private struct RecordRowView: View {
    let record: FocusRecord
    let historyTab: Bool
    let period: FocusPeriod
    let summaryInterval: DateInterval
    let categoryStyles: [String: String]
    let onEdit: () -> Void
    let onDelete: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(Garden.color(record.category, styles: categoryStyles)).frame(width: 8, height: 8)
            Button(action: onEdit) { recordInformation.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain)
            Text(focusDuration((historyTab ? record.seconds : record.seconds(in: summaryInterval)).rounded()))
                .font(.system(size: 13).monospacedDigit()).foregroundColor(Garden.red).fixedSize()
            Button(action: onDelete) {
                GardenActionIcon(name: "trash", color: Garden.red)
            }.buttonStyle(.plain)
                .opacity(isHovered ? 1 : 0)
                .allowsHitTesting(isHovered)
                .help("删除记录").accessibilityLabel("删除记录：\(record.name)")
            Menu {
                Button("编辑记录", action: onEdit)
                Button("删除记录", role: .destructive, action: onDelete)
            } label: {
                Color.clear.frame(width: 24, height: 24).contentShape(Rectangle())
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 24, height: 24)
                .overlay(GardenActionIcon(name: "ellipsis.circle").allowsHitTesting(false))
                .help("编辑或删除").accessibilityLabel("更多操作：\(record.name)")
        }.padding(.vertical, 10)
        .onHover { isHovered = $0 }
    }

    @ViewBuilder
    private var recordInformation: some View {
        Group {
            // Give the name the full flexible column; metadata no longer competes with
            // it in one line at the minimum window width.
            VStack(alignment: .leading, spacing: 5) {
                Text(record.name).font(.system(size: 14, weight: .medium)).lineLimit(1).help(record.name)
                HStack(spacing: 8) {
                    recordTimestamp.fixedSize()
                    recordTags
                    recordBadge.fixedSize()
                }
            }
        }
    }

    @ViewBuilder
    private var recordBadge: some View {
        if record.source == .liveTimer && !record.completed {
            Text("提前结束").font(.caption2).foregroundColor(Garden.muted)
        } else if record.source != .liveTimer {
            Text(record.source.backfillLabel + (record.isEstimated ? "·估计" : ""))
                .font(.caption2)
                .foregroundColor(Garden.muted)
        }
    }

    private var recordTags: some View {
        Text(record.tags.isEmpty ? "未分类" : record.tags.joined(separator: " · "))
            .font(.caption).foregroundColor(Garden.color(record.category, styles: categoryStyles))
            .lineLimit(1).help(record.tags.isEmpty ? "未分类" : record.tags.joined(separator: " · "))
    }

    private var recordTimestamp: some View {
        Group {
            if let start = record.startedAt, let end = record.endedAt {
                if historyTab && Calendar.current.isDate(start, inSameDayAs: end) {
                    Text("\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))")
                } else if historyTab || period != .day {
                    Text(start, format: .dateTime.month().day().hour().minute())
                } else {
                    Text("\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))")
                }
            } else {
                Text("\(record.occurredDayKey ?? "仅时长") · 未指定时段")
            }
        }.font(.system(size: historyTab ? 12 : 11).monospacedDigit()).foregroundColor(Garden.muted)
            .help(record.startedAt != nil && record.endedAt != nil
                  ? "\(record.startedAt!.formatted()) — \(record.endedAt!.formatted())；暂停不计入专注时长"
                  : "按分钟数补录（无精确起止时段）")
    }
}

private struct FocusBreakdown: View {
    let summary: FocusSummary
    let styles: [String: String]

    var body: some View {
        ZStack {
            Canvas { context, size in
                let total = summary.seconds
                guard total > 0 else { return }
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                var angle = -90.0
                for category in summary.categories where category.seconds > 0 {
                    let end = angle + category.seconds / total * 360
                    var arc = Path()
                    arc.addArc(center: center, radius: min(center.x, center.y) - 10,
                               startAngle: .degrees(angle), endAngle: .degrees(end), clockwise: false)
                    context.stroke(arc, with: .color(Garden.color(category.name, styles: styles)), lineWidth: 15)
                    angle = end
                }
            }
            VStack(spacing: 6) {
                Text("总计").font(.caption).foregroundColor(Garden.muted)
                Text(focusDuration(TimeInterval(summary.totals.reportedSeconds))).font(.title3.bold())
                    .lineLimit(1).minimumScaleFactor(0.6).frame(width: 138)
            }
        }.frame(height: 184).padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        ForEach(summary.categories) { category in
            HStack(spacing: 7) {
                Circle().fill(Garden.color(category.name, styles: styles)).frame(width: 8, height: 8)
                Text(category.name).lineLimit(1)
                Spacer()
                Text(focusDuration(TimeInterval(category.reportedSeconds))).monospacedDigit().foregroundColor(Garden.muted)
            }.font(.callout).padding(.horizontal, 8).accessibilityElement(children: .combine)
        }
    }
}

struct TimerCard: View {
    @ObservedObject var timer: TBTimer
    @Binding var expanded: Bool
    let pick: () -> Void
    static func isPrimaryActionDisabled(phase: FocusPhase, storageError: String?) -> Bool {
        storageError != nil && phase == .idle
    }

    var body: some View {
        VStack(spacing: 10) {
            if timer.state.phase == .idle {
                FocusLaunchCard(timer: timer, pick: pick) {
                    if timer.state.phase == .work { expanded = true }
                }
            } else {
                activeControls
            }
            if let error = timer.storageError {
                HStack {
                    Text(error).font(.caption).foregroundColor(Garden.red)
                    Button(timer.storageRetryTitle) { timer.retryStorage() }
                    Button("打开记录文件夹") { timer.openRecordsFolder() }
                }.padding([.horizontal, .bottom], 12)
            }
        }
        .background(Garden.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Garden.cardBorder))
    }

    private var activeControls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(timer.state.name.isEmpty ? timer.phaseLabel : timer.state.name).lineLimit(1)
                    Text(timer.phaseLabel).font(.caption).foregroundColor(Garden.muted)
                }
                Spacer(minLength: 0)
                if timer.state.isTiming || timer.showingCompletion {
                    Text(timer.displayClock).font(.system(size: 25, weight: .semibold, design: .rounded).monospacedDigit())
                }
                Button(timer.state.isTiming ? (timer.state.paused ? "继续" : "暂停") : "查看本轮") {
                    if timer.state.isTiming { timer.primaryAction() } else { expanded = true }
                }.buttonStyle(GardenPrimaryButtonStyle()).frame(width: 92)
                    .disabled(Self.isPrimaryActionDisabled(phase: timer.state.phase, storageError: timer.storageError))
                Button { expanded = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    .buttonStyle(.plain).accessibilityLabel("展开专注").help("展开专注")
            }
            if timer.state.isTiming {
                HStack {
                    if timer.state.timingMode == .countUp {
                        Text("本轮不限时").foregroundColor(Garden.muted)
                        Spacer()
                    } else {
                        ProgressView(value: max(0, min(1, 1 - timer.state.timeLeft(at: timer.now) / max(timer.state.planned, 1))))
                    }
                    if timer.state.phase == .rest {
                        Button("跳过休息") { timer.skipRest() }.disabled(timer.storageError != nil)
                    } else {
                        Button(timer.state.timingMode == .countUp ? "完成专注" : "提前保存") { timer.endWork() }.disabled(timer.storageError != nil)
                    }
                }
            }
        }.padding(15)
    }
}

struct ExpandedTimer: View {
    @ObservedObject var timer: TBTimer
    let pick: () -> Void
    let close: () -> Void
    @State private var confirm = false
    var body: some View {
        FocusStage(timer: timer, compact: false, pick: pick, confirming: $confirm) {
            Button(action: close) { Image(systemName: "xmark").font(.title3) }
                .accessibilityLabel("收起专注视图")
        }
        .onExitCommand { if confirm { confirm = false } else { close() } }
    }
}

struct MainSettings: View {
    @ObservedObject var timer: TBTimer
    var bridge: BridgeCoordinator? = nil
    var chatGPTFocus: ChatGPTFocusBridge? = nil
    let close: () -> Void
    @AppStorage("gentleAnimations") private var animations = true
    @AppStorage(AppAppearance.defaultsKey) private var appAppearanceRaw = AppAppearance.system.rawValue
    @AppStorage(TomyPetController.showKey) private var showDesktopPet = true
    @AppStorage(TomyPetController.sizeKey) private var tomyPetSize = TomyPetSize.medium.rawValue
    @AppStorage(TomyPetController.lockedKey) private var tomyPetLocked = false
    @State private var section: Section?
    @AppStorage("focus24HourClock") private var use24 = true
    @AppStorage("raiseReminder") private var raiseReminder = true
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var exportMessage = ""
    @State private var importing = false

    private enum Section: String, CaseIterable {
        case look = "外观", time = "日期与时间", focus = "专注计时器", reminders = "提醒"
        case shield = "干扰拦截", pet = "桌面伴侣", data = "数据管理", system = "系统与快捷键"
        case assistant = "助手与授权", about = "关于"
        var symbol: String {
            switch self {
            case .look: return "paintbrush"
            case .time: return "calendar"
            case .focus: return "timer"
            case .reminders: return "bell"
            case .shield: return "shield"
            case .pet: return "leaf"
            case .data: return "externaldrive"
            case .system: return "keyboard"
            case .assistant: return "sparkles"
            case .about: return "info.circle"
            }
        }
    }

    @State private var easterEggTapCount = 0
    @State private var lastEasterEggTap = Date.distantPast
    @State private var easterEggNotice: String?

    private func registerEasterEggTap() {
        let now = Date()
        if now.timeIntervalSince(lastEasterEggTap) > 2 { easterEggTapCount = 0 }
        lastEasterEggTap = now
        easterEggTapCount += 1
        guard easterEggTapCount >= 7 else { return }
        easterEggTapCount = 0
        let enabled = timer.toggleSmokeBreakEasterEgg()
        easterEggNotice = enabled ? "🚬 休息彩蛋已开启" : "休息彩蛋已关闭"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { easterEggNotice = nil }
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Button { section = nil } label: { Image(systemName: "chevron.left") }
                    .opacity(section == nil ? 0 : 1).disabled(section == nil)
                Spacer()
                Text(section?.rawValue ?? "设置").font(.headline)
                Spacer()
                Button(action: close) { Image(systemName: "xmark.circle").font(.title2) }.accessibilityLabel("关闭设置")
            }.buttonStyle(.plain)
            ScrollView {
                if let section {
                    VStack(alignment: .leading, spacing: 16) { content(section) }
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Garden.surface).cornerRadius(14)
                        .transition(.move(edge: .trailing))
                } else {
                    VStack(spacing: 14) {
                        HStack(spacing: 14) {
                            GardenArt(name: "PixelTomato", activity: timer.windowActivity).frame(width: 48, height: 48)
                            Text("TomatoBar").font(.system(size: 23, weight: .bold, design: .rounded))
                            Spacer()
                        }.padding(15).background(Garden.surface).cornerRadius(14)
                        group([.look, .time, .focus, .reminders, .shield])
                        group([.pet, .data, .system, .assistant])
                        group([.about])
                    }
                }
            }
        }.padding(20).frame(width: 464,height: 545).background(Garden.paper)
            .foregroundColor(Garden.ink).accentColor(Garden.redFill)
            .animation(reduced || !animations ? nil : .easeOut(duration: 0.17), value: section)
            .onExitCommand { if section != nil { section = nil } else { close() } }
            .sheet(isPresented: $importing) { ManualAssistantBridgeSheet(timer: timer) { importing = false } }
    }

    private func group(_ items: [Section]) -> some View {
        VStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                Button { section = item } label: {
                    HStack {
                        Image(systemName: item.symbol).frame(width: 22).foregroundColor(Garden.red)
                        Text(item.rawValue)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundColor(Garden.muted)
                    }.padding(.horizontal, 14).frame(height: 42).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if item != items.last { Divider().padding(.leading, 42) }
            }
        }.background(Garden.surface).cornerRadius(14)
    }

    private func exportRecords() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "TomatoBar-records.json"
        guard panel.runModal() == .OK, let target = panel.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(timer.state.records).write(to: target, options: .withoutOverwriting)
            exportMessage = "记录已导出"
        } catch { exportMessage = error.localizedDescription }
    }

    @ViewBuilder private func content(_ item: Section) -> some View {
        switch item {
        case .focus:
            GardenNumberInputRow(title: "专注", value: $timer.workIntervalLength, range: 1...180, unit: "分钟")
            GardenNumberInputRow(title: "短休息", value: $timer.shortRestIntervalLength, range: 1...60, unit: "分钟")
            GardenNumberInputRow(title: "长休息", value: $timer.longRestIntervalLength, range: 1...60, unit: "分钟")
            GardenNumberInputRow(title: "每组", value: $timer.workIntervalsInSet, range: 1...10, unit: "个番茄")
            Toggle("专注完成后自动开始休息", isOn: $timer.automaticRest)
                .help("本机任务完成一轮并保存成功后自动休息。助手发起的专注仍需确认。")
        case .look:
            HStack(spacing: 10) {
                Text("外观").font(.system(size: 13))
                Spacer()
                Picker("", selection: Binding(
                    get: { AppAppearance.fromRaw(appAppearanceRaw) },
                    set: { next in
                        appAppearanceRaw = next.rawValue
                        AppAppearance.apply(next)
                    }
                )) {
                    ForEach(AppAppearance.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 220)
                .accessibilityLabel("外观")
            }
            .onChange(of: appAppearanceRaw) { raw in
                AppAppearance.apply(AppAppearance.fromRaw(raw))
            }
            Toggle("轻微像素动画", isOn: $animations)
        case .time:
            Toggle("24 小时制结束时间", isOn: $use24)
            Text("按系统时区统计，每周从星期一开始。").font(.caption)
        case .reminders:
            Toggle("到时提醒窗口置顶", isOn: $raiseReminder)
            Text("所有提醒均保持静音。").font(.caption)
        case .shield:
            ShieldPreferences()
        case .pet:
            Toggle("桌面伴侣 · 番茄仔 Tomy", isOn: $showDesktopPet)
            if showDesktopPet {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Text("伴侣尺寸").font(.system(size: 13)).foregroundColor(Garden.muted)
                        Picker("", selection: $tomyPetSize) {
                            ForEach(TomyPetSize.allCases, id: \.rawValue) { preset in
                                Text(preset.shortTitle).tag(preset.rawValue)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 168)
                        Spacer()
                        Button("贴回右下角") { TomyPetController.shared?.resetToDefaultCorner() }
                            .font(.system(size: 12))
                    }
                    Toggle("锁定位置并穿透点击", isOn: $tomyPetLocked)
                        .font(.system(size: 12.5))
                        .help("鼠标移入自动半透明避让，按住 ⌥ 临时移动")
                }
                .padding(.leading, 18)
                .padding(.vertical, 2)
            }
        case .data:
            Button("打开记录文件夹") { timer.openRecordsFolder() }
            Button("导出全部专注记录为 JSON…", action: exportRecords)
            Text("导出包含事件名称、标签和时间。请选择新文件名。").font(.caption)
            if !exportMessage.isEmpty { Text(exportMessage).foregroundColor(Garden.muted) }
            Button("导入任务与补录提案…") { importing = true }
        case .system:
            Toggle("菜单栏显示计时", isOn: $timer.showTimerInMenuBar).onChange(of: timer.showTimerInMenuBar) { _ in timer.updateStatus() }
            LaunchAtLogin.Toggle("登录时启动")
            KeyboardShortcuts.Recorder("开始 / 暂停 / 继续", name: .startStopTimer)
        case .assistant:
            Button("审阅助手提案…") { importing = true }
            if let chatGPTFocus {
                Divider()
                ChatGPTFocusSettings(bridge: chatGPTFocus)
            }
            if let bridge {
                Divider()
                BridgeSettingsSection(bridge: bridge, timer: timer)
            }
        case .about:
            HStack {
                Text("TomatoBar").font(.headline)
                Spacer()
                if let notice = easterEggNotice {
                    Text(notice).font(.caption).foregroundColor(Garden.muted).transition(.opacity)
                }
                Text("Personal · \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")")
                    .font(.caption).foregroundColor(Garden.muted)
                    .contentShape(Rectangle())
                    .onTapGesture { registerEasterEggTap() }
            }
        }
    }
}

struct TodoRowView: View {
    let todo: FocusTodo
    let isSubtask: Bool
    let isCurrent: Bool
    /// Why another task must not start right now (a running session or an unsaved
    /// storage failure). Passed in from the parent's observed history session, so the
    /// row never has to observe the ticking timer itself.
    let isBlocked: Bool
    let isStorageBlocked: Bool
    let timer: TBTimer
    @Binding var editingTodoID: UUID?
    @Binding var editingTodoTitle: String
    let onStartCustomTag: (UUID) -> Void
    let onNewProject: () -> Void
    let onRequestDelete: (FocusTodo) -> Void
    let onToggleTodo: (FocusTodo) -> Void

    @State private var isHovered = false
    @State private var renameError: String?

    var body: some View {
        HStack(spacing: 8) {
            if isSubtask {
                Spacer().frame(width: 14)
            }
            Button { onToggleTodo(todo) } label: {
                GardenActionIcon(name: todo.isCompleted ? "checkmark.circle.fill" : "circle", pointSize: 15,
                                 color: todo.isCompleted ? Garden.red : Garden.muted)
            }
            .buttonStyle(.plain)
            .help(todo.isCompleted ? "标记为未完成" : "标记完成")
            .accessibilityLabel("\(todo.isCompleted ? "标记为未完成" : "标记完成")：\(todo.title)")
            .disabled(isStorageBlocked)

            if editingTodoID == todo.id {
                TextField("待办名称", text: $editingTodoTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .onSubmit { commitTodoRename() }
                Button { commitTodoRename() } label: {
                    GardenActionIcon(name: "checkmark", pointSize: 12)
                }.buttonStyle(.plain).accessibilityLabel("保存待办名称")
                Button {
                    editingTodoID = nil
                    renameError = nil
                } label: {
                    GardenActionIcon(name: "xmark", pointSize: 12)
                }.buttonStyle(.plain).accessibilityLabel("取消重命名")
            } else {
                if todo.isCompleted {
                    todoLabelContent
                } else {
                    Button {
                        timer.selectCurrentTodo(todo.id)
                    } label: {
                        todoLabelContent
                    }
                    .buttonStyle(.plain)
                    .help("设为当前专注任务")
                    .disabled(isStorageBlocked)
                }

                let seconds = timer.state.focusSeconds(forTodo: todo.id)
                if seconds > 0 {
                    Text(focusDuration(seconds.rounded()))
                        .font(.caption2.monospacedDigit())
                        .foregroundColor(Garden.muted)
                }

                if !todo.isCompleted {
                    Button {
                        timer.selectCurrentTodo(todo.id)
                        timer.startWork()
                    } label: {
                        GardenActionIcon(name: "play.fill", pointSize: 12, color: Garden.red)
                    }
                    .buttonStyle(.plain)
                    .help("立即开始这项待办")
                    .accessibilityLabel("开始待办：\(todo.title)")
                    .disabled(isBlocked)
                    .opacity(isHovered || isCurrent ? 1.0 : 0.0)
                }

                Menu {
                    if !todo.isCompleted {
                        Button("设为当前任务") { timer.selectCurrentTodo(todo.id) }
                    }
                    Menu("设置标签") {
                        if !todo.tags.isEmpty {
                            Button("清除标签") { timer.setTodoTags(id: todo.id, tags: []) }
                            Divider()
                        }
                        Button("+ 自定义新标签...") {
                            onStartCustomTag(todo.id)
                        }
                        Divider()
                        FocusTagChoices(knownTags: timer.state.knownTags) { tag in
                            timer.setTodoTags(id: todo.id, tags: [tag])
                        }
                    }
                    if !todo.isCompleted {
                        Menu("移至大任务") {
                            if todo.projectID != nil {
                                Button("移出大任务") {
                                    timer.setTodoProject(todoID: todo.id, projectID: nil)
                                }
                                Divider()
                            }
                            ForEach(timer.state.projects.filter { !$0.isCompleted && $0.id != todo.projectID }) { proj in
                                Button(proj.name) {
                                    timer.setTodoProject(todoID: todo.id, projectID: proj.id)
                                }
                            }
                            Divider()
                            Button("+ 新建大任务...") {
                                onNewProject()
                            }
                        }
                    }
                    Button("重命名") {
                        renameError = nil
                        editingTodoID = todo.id
                        editingTodoTitle = todo.title
                    }
                    Button(todo.isCompleted ? "标记为未完成" : "标记完成") {
                        onToggleTodo(todo)
                    }
                    Divider()
                    Button("删除待办", role: .destructive) { onRequestDelete(todo) }
                } label: {
                    Color.clear.frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 24, height: 24)
                .overlay(GardenActionIcon(name: "ellipsis", pointSize: 13).allowsHitTesting(false))
                .opacity(isHovered || isCurrent ? 1.0 : 0.0)
                .disabled(isStorageBlocked)
                .accessibilityLabel("更多待办操作：\(todo.title)").help("待办操作")
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 32)
        .background(
            RoundedRectangle(cornerRadius: Garden.cornerSmall)
                .fill(isCurrent ? Garden.red.opacity(0.10) : (isHovered ? Garden.rowHover : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .opacity(todo.isCompleted ? 0.68 : 1)
        .alert("待办名称未保存", isPresented: Binding(
            get: { renameError != nil },
            set: { if !$0 { renameError = nil } }
        )) {
            Button("保留草稿", role: .cancel) { renameError = nil }
        } message: {
            Text(renameError ?? "")
        }
    }

    private var todoLabelContent: some View {
        HStack(spacing: 6) {
            if isCurrent {
                Text("🎯")
                    .font(.system(size: 11))
            }
            Text(todo.title)
                .font(.system(size: 13, weight: isCurrent ? .semibold : .regular))
                .strikethrough(todo.isCompleted)
                .foregroundColor(todo.isCompleted ? Garden.muted : Garden.ink)
                .lineLimit(1)
            if !todo.tags.isEmpty {
                Text(todo.tags.map { "#\($0)" }.joined(separator: " "))
                    .font(.caption2.weight(.medium))
                    .foregroundColor(Garden.color(todo.tags.first ?? "", styles: timer.state.categoryStyles))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func commitTodoRename() {
        let title = editingTodoTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        if let error = timer.renameTodo(id: todo.id, title: title) {
            renameError = error
            return
        }
        editingTodoID = nil
        editingTodoTitle = ""
    }
}

struct ProjectFormSheet: View {
    let title: String
    let submitTitle: String
    let suggestedTags: [String]
    @ObservedObject var timer: TBTimer
    let onSave: (String, [String]) -> String?
    let onCancel: () -> Void

    @State private var name: String
    @State private var tags: [String]
    @State private var tagInput: String = ""
    @State private var saveError: String?
    @SwiftUI.FocusState private var isFocused: Bool

    init(title: String, submitTitle: String, initialName: String = "", initialTags: [String] = [],
         suggestedTags: [String] = [], timer: TBTimer, onSave: @escaping (String, [String]) -> String?, onCancel: @escaping () -> Void) {
        self.title = title
        self.submitTitle = submitTitle
        self.suggestedTags = suggestedTags
        self.timer = timer
        self.onSave = onSave
        self.onCancel = onCancel
        _name = State(initialValue: initialName)
        _tags = State(initialValue: FocusRecord.normalizedTags(initialTags))
    }

    static func parseTagTokens(_ raw: String) -> [String] {
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",，、#"))
        let parts = raw.components(separatedBy: separators).filter { !$0.isEmpty }
        return FocusRecord.normalizedTags(parts)
    }

    static func mergedTags(_ existing: [String], pendingInput: String) -> [String] {
        FocusRecord.normalizedTags(existing + parseTagTokens(pendingInput))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("大任务名称")
                    .font(.caption)
                    .foregroundColor(Garden.muted)
                TextField("大任务名称", text: $name)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(Garden.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: Garden.cornerSmall)
                            .stroke(Garden.line, lineWidth: 1)
                    )
                    .focused($isFocused)
                    .onSubmit { commit() }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("分类标签")
                        .font(.caption)
                        .foregroundColor(Garden.muted)
                    Spacer()
                    if !tags.isEmpty || !tagInput.isEmpty {
                        Button("清除") {
                            tags = []
                            tagInput = ""
                        }
                        .font(.caption2)
                        .buttonStyle(.plain)
                        .foregroundColor(Garden.muted)
                    }
                }

                if !tags.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(tags, id: \.self) { tag in
                            HStack(spacing: 4) {
                                Text("#\(tag)")
                                    .lineLimit(1)
                                    .help(tag)
                                Spacer(minLength: 0)
                                Button {
                                    tags.removeAll { FocusRecord.sameTag($0, tag) }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("移除标签：\(tag)")
                            }
                            .font(.caption2)
                            .foregroundColor(Garden.ink)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Garden.red.opacity(0.12)))
                        }
                    }
                }

                HStack(spacing: 6) {
                    TextField("添加标签（空格、逗号或 # 分隔）", text: $tagInput)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(Garden.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: Garden.cornerSmall)
                                .stroke(Garden.line, lineWidth: 1)
                        )
                        .onSubmit {
                            if Self.parseTagTokens(tagInput).isEmpty {
                                commit()
                            } else {
                                commitTagInput()
                            }
                        }
                    Button("添加") { commitTagInput() }
                        .disabled(Self.parseTagTokens(tagInput).isEmpty)
                }

                if !suggestedTags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(suggestedTags.prefix(8)), id: \.self) { tag in
                                let selected = tags.contains { FocusRecord.sameTag($0, tag) }
                                Button {
                                    tags = FocusRecord.togglingTag(tag, in: tags)
                                } label: {
                                    Text("#\(tag)")
                                        .font(.caption2)
                                        .foregroundColor(selected ? Garden.onAccent : Garden.muted)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(
                                            Capsule().fill(selected ? Garden.redFill : Garden.surface)
                                        )
                                        .overlay(
                                            Capsule().stroke(selected ? Garden.redFill : Garden.line, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            if let saveError {
                Text(saveError).font(.caption).foregroundColor(Garden.red)
                    .fixedSize(horizontal: false, vertical: true)
                if timer.storageError != nil {
                    Button(timer.storageRetryTitle) { timer.retryStorage() }
                        .font(.caption)
                }
            }

            HStack {
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(submitTitle) { commit() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(GardenPrimaryButtonStyle())
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 440)
        .background(Garden.paper)
        .foregroundColor(Garden.ink)
        .accentColor(Garden.redFill)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                isFocused = true
            }
        }
    }

    private func commitTagInput() {
        tags = Self.mergedTags(tags, pendingInput: tagInput)
        tagInput = ""
    }

    private func commit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        saveError = onSave(trimmed, Self.mergedTags(tags, pendingInput: tagInput))
    }
}

struct NewProjectSheet: View {
    let suggestedTags: [String]
    @ObservedObject var timer: TBTimer
    let onSave: (String, [String]) -> String?
    let onCancel: () -> Void

    var body: some View {
        ProjectFormSheet(
            title: "新建大任务",
            submitTitle: "创建大任务",
            suggestedTags: suggestedTags,
            timer: timer,
            onSave: onSave,
            onCancel: onCancel
        )
    }
}

struct EditProjectSheet: View {
    let project: FocusProject
    let suggestedTags: [String]
    @ObservedObject var timer: TBTimer
    let onSave: (String, [String]) -> String?
    let onCancel: () -> Void

    init(project: FocusProject, suggestedTags: [String] = [], timer: TBTimer, onSave: @escaping (String, [String]) -> String?, onCancel: @escaping () -> Void) {
        self.project = project
        self.suggestedTags = suggestedTags
        self.timer = timer
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        ProjectFormSheet(
            title: "编辑大任务",
            submitTitle: "保存修改",
            initialName: project.name,
            initialTags: project.tags,
            suggestedTags: suggestedTags,
            timer: timer,
            onSave: onSave,
            onCancel: onCancel
        )
    }
}

typealias RenameProjectSheet = EditProjectSheet


/// Local-only, explicitly enabled focus aids. No page titles or task data leave the app.
final class FocusShield {
    static let appsKey = "focusHiddenBundleIDs"
    static let sitesKey = "focusShieldDomains"
    static let enabledKey = "focusShieldEnabled"
    private var observation: AnyCancellable?
    private var activation: NSObjectProtocol?
    private var pulse: Timer?
    private var active = false
    private let defaults = UserDefaults.standard

    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "TomatoBar", isDirectory: true)
            .appendingPathComponent("FocusShield", isDirectory: true)
    }

    static func host(_ raw: String) -> String? {
        let host = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let labels = host.components(separatedBy: ".")
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        guard host.count <= 253, labels.count >= 2, labels.allSatisfy({
            (1...63).contains($0.count) && !$0.hasPrefix("-") && !$0.hasSuffix("-") &&
            $0.unicodeScalars.allSatisfy { allowed.contains($0) }
        }) else { return nil }
        return host
    }

    init(timer: TBTimer) {
        observation = timer.$state.map { $0.phase == .work && !$0.paused && $0.activeAssistantFocusID == nil }
            .removeDuplicates().sink { [weak self] running in
                self?.active = running
                self?.pulse?.invalidate()
                self?.writeStatus()
                if running {
                    self?.pulse = Timer.scheduledTimer(withTimeInterval: 12, repeats: true) { [weak self] _ in self?.writeStatus() }
                    self?.check(NSWorkspace.shared.frontmostApplication)
                }
            }
        activation = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main) { [weak self] notification in
                self?.check(notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
            }
    }
    deinit {
        pulse?.invalidate()
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
    }

    private func check(_ app: NSRunningApplication?) {
        guard active, defaults.bool(forKey: Self.enabledKey), let app, let id = app.bundleIdentifier,
              id != Bundle.main.bundleIdentifier, app.activationPolicy == .regular,
              defaults.string(forKey: Self.appsKey)?.components(separatedBy: "\n").contains(id) == true else { return }
        if app.isActive { _ = app.hide() }
    }

    func writeStatus() {
        guard FileManager.default.fileExists(atPath: Self.folder.appendingPathComponent("manifest.json").path) else { return }
        let on = active && defaults.bool(forKey: Self.enabledKey)
        let sites = (defaults.string(forKey: Self.sitesKey) ?? "").components(separatedBy: "\n").compactMap(Self.host)
        let payload: [String: Any] = ["expires": on ? Date().addingTimeInterval(35).timeIntervalSince1970 : 0,
                                      "domains": sites]
        if let bytes = try? JSONSerialization.data(withJSONObject: payload) {
            try? bytes.write(to: Self.folder.appendingPathComponent("status.json"), options: .atomic)
        }
    }

    /// An unpacked extension is optional. Its exact host permissions come from the explicit list.
    static func generate(sites: [String], in folder: URL) throws {
        let matches = sites.compactMap(host).map { "*://*." + $0 + "/*" }
        guard !matches.isEmpty else { throw CocoaError(.fileWriteInvalidFileName) }
        let manifest: [String: Any] = [
            "manifest_version": 3, "name": "TomatoBar · 专注遮罩", "version": "1.0",
            "background": ["service_worker": "status.js"],
            "content_scripts": [["matches": matches, "js": ["shield.js"], "run_at": "document_end"]]
        ]
        let worker = """
        chrome.runtime.onMessage.addListener((message, sender, reply) => {
          if (message !== 'check' || sender.id !== chrome.runtime.id) return;
          fetch(chrome.runtime.getURL('status.json'), {cache: 'no-store'})
            .then(r => r.json()).then(data => {
              const host = new URL(sender.url).hostname;
              reply(data.expires > Date.now()/1000 && data.domains.some(d => host === d || host.endsWith('.'+d)));
            }).catch(() => reply(false));
          return true;
        });
        """
        let script = """
        const shield = document.createElement('dialog');
        shield.textContent = '正在专注，休息时再来看吧。';
        shield.style.cssText = 'margin:auto;color:#fff5df;background:#842e23;border:0;width:100vw;height:100vh;max-width:none;max-height:none;text-align:center;padding-top:42vh;font:600 22px system-ui;box-sizing:border-box';
        shield.addEventListener('cancel', event => event.preventDefault());
        async function update() {
          if (document.hidden) return;
          let active = false;
          try { active = await chrome.runtime.sendMessage('check'); } catch {}
          if (active && !shield.open) { document.body.append(shield); shield.showModal(); }
          if (!active && shield.open) { shield.close(); shield.remove(); }
        }
        document.addEventListener('visibilitychange', update);
        setInterval(update, 2500);
        update();
        """
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(worker.utf8).write(to: folder.appendingPathComponent("status.js"), options: .atomic)
        try Data(script.utf8).write(to: folder.appendingPathComponent("shield.js"), options: .atomic)
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"), options: .atomic)
    }
}

struct ShieldPreferences: View {
    @AppStorage(FocusShield.enabledKey) private var enable = false
    @AppStorage(FocusShield.appsKey) private var apps = ""
    @AppStorage(FocusShield.sitesKey) private var sites = ""
    @State private var domain = ""
    @State private var info = ""
    private var domains: [String] { sites.components(separatedBy: "\n").compactMap(FocusShield.host) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("本机专注时启用", isOn: $enable)
            Text("暂停和休息时自动解除。助手发起的轮次不启用。").font(.caption).foregroundColor(Garden.muted)
            Divider()
            Text("应用").font(.headline)
            Text("切换到选中的应用时尝试将它隐藏，保留已经打开的文档。").font(.caption)
            ForEach(apps.split(separator: "\n").map(String.init), id: \.self) { id in
                HStack {
                    Text(NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.deletingPathExtension().lastPathComponent ?? id)
                    Spacer()
                    Button("移除") { apps = apps.components(separatedBy: "\n").filter { $0 != id }.joined(separator: "\n") }
                }
            }
            Button("选择应用…") {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.applicationBundle]
                panel.directoryURL = URL(fileURLWithPath: "/Applications")
                guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier,
                      id != Bundle.main.bundleIdentifier else { return }
                apps = Array(Set(apps.components(separatedBy: "\n") + [id])).filter { !$0.isEmpty }.sorted().joined(separator: "\n")
            }
            Divider()
            Text("网站 · Chrome 和 Edge").font(.headline)
            Text("扩展只在指定域名和子域名上遮住页面。网页仍会加载，音频可能继续。").font(.caption)
            ForEach(domains, id: \.self) { id in
                HStack {
                    Text(id)
                    Spacer()
                    Button("移除") { sites = domains.filter { $0 != id }.joined(separator: "\n") }
                }
            }
            HStack {
                TextField("仅输入域名，例如 example.org", text: $domain)
                Button("添加") {
                    guard let name = FocusShield.host(domain) else { info = "请输入有效域名"; return }
                    sites = Array(Set(domains + [name])).sorted().joined(separator: "\n")
                    domain = ""
                    info = ""
                }
            }
            Button("生成并显示本地扩展") {
                do {
                    try FocusShield.generate(sites: domains, in: FocusShield.folder)
                    TBStatusItem.shared?.shield?.writeStatus()
                    NSWorkspace.shared.open(FocusShield.folder)
                    info = "已生成，等待在浏览器中加载。"
                } catch { info = error.localizedDescription }
            }.disabled(domains.isEmpty)
            Text("在浏览器扩展管理页加载这个已解压的文件夹。修改域名后重新生成并重新加载扩展，刷新已有标签页。").font(.caption)
            if !info.isEmpty { Text(info).foregroundColor(Garden.red) }
        }.onChange(of: sites) { _ in TBStatusItem.shared?.shield?.writeStatus() }
            .onChange(of: enable) { _ in TBStatusItem.shared?.shield?.writeStatus() }
    }
}
