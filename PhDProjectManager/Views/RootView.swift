import SwiftUI
import SwiftData

struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var context
    @Environment(\.openWindow) private var openWindow

    @Query(sort: \Project.sortIndex) private var projects: [Project]
    @Query(filter: #Predicate<TimeBlock> { $0.statusRaw == "planned" }) private var plannedBlocks: [TimeBlock]

    @State private var projectPendingDeletion: Project?

    private var visibleProjects: [Project] { projects.filter { !$0.isArchived } }

    private var awaitingCount: Int {
        plannedBlocks.filter { $0.isAwaiting(at: appState.now) }.count
    }

    var body: some View {
        @Bindable var appState = appState

        NavigationSplitView {
            List(selection: $appState.selection) {
                Section {
                    Label("今日", systemImage: "sun.max")
                        .badge(awaitingCount)
                        .tag(SidebarItem.today)
                    Label("日历", systemImage: "calendar")
                        .tag(SidebarItem.calendar)
                    Label("统计", systemImage: "chart.bar.xaxis")
                        .tag(SidebarItem.stats)
                }

                Section("项目") {
                    ForEach(visibleProjects) { project in
                        ProjectSidebarRow(project: project)
                            .tag(SidebarItem.project(project.persistentModelID))
                            .contextMenu {
                                Button("删除项目…", role: .destructive) {
                                    projectPendingDeletion = project
                                }
                            }
                    }
                    .onMove(perform: moveProjects)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: addProject) {
                    Label("新建项目", systemImage: "plus")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.borderless)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
        } detail: {
            detail
        }
        .sheet(item: $appState.confirmingBlock) { block in
            ConfirmBlockSheet(block: block)
        }
        .sheet(isPresented: $appState.showDailyReport) {
            DailyReportView()
        }
        .confirmationDialog(
            "删除项目「\(projectPendingDeletion?.title ?? "")」？",
            isPresented: Binding(
                get: { projectPendingDeletion != nil },
                set: { if !$0 { projectPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let p = projectPendingDeletion { deleteProject(p) }
                projectPendingDeletion = nil
            }
        } message: {
            Text("项目下的所有里程碑、任务和时间块都会被删除，且无法恢复。")
        }
        .onAppear {
            appState.openMainWindow = { openWindow(id: "main") }
            NotificationService.shared.tick()
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch appState.selection ?? .today {
        case .today:
            TodayView()
        case .calendar:
            CalendarWeekView()
        case .stats:
            StatsView()
        case .project(let id):
            if let project = projects.first(where: { $0.persistentModelID == id }) {
                ProjectDetailView(project: project)
                    .id(id)
            } else {
                TodayView()
            }
        }
    }

    // MARK: - Actions

    private func addProject() {
        let index = (projects.map(\.sortIndex).max() ?? -1) + 1
        let color = Palette.colors[index % Palette.colors.count]
        let project = Project(title: "新项目", colorHex: color, sortIndex: index)
        context.insert(project)
        let milestone = Milestone(title: "里程碑 1", sortIndex: 0)
        context.insert(milestone)
        milestone.project = project
        try? context.save()
        appState.selection = .project(project.persistentModelID)
    }

    private func moveProjects(from source: IndexSet, to destination: Int) {
        var list = visibleProjects
        list.move(fromOffsets: source, toOffset: destination)
        for (i, p) in list.enumerated() { p.sortIndex = i }
        try? context.save()
    }

    private func deleteProject(_ project: Project) {
        if appState.selection == .project(project.persistentModelID) {
            appState.selection = .today
        }
        for task in project.allTasks { NotificationService.shared.clearDelivered(for: task) }
        context.delete(project)
        Scheduler.commit(context)
    }
}

private struct ProjectSidebarRow: View {
    let project: Project

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Color(hex: project.colorHex))
                .frame(width: 9, height: 9)
            Text(project.title.isEmpty ? "未命名项目" : project.title)
                .lineLimit(1)
            Spacer(minLength: 4)
            if !project.allTasks.isEmpty {
                Text("\(Int((project.progress * 100).rounded()))%")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }
}
