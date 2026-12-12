import SwiftUI
import SwiftData

struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var context

    @Query(sort: \Project.sortIndex) private var projects: [Project]
    @Query(filter: #Predicate<TimeBlock> { $0.statusRaw == "planned" }) private var plannedBlocks: [TimeBlock]

    @AppStorage(Keys.textSize) private var textSize = TextSize.large.rawValue
    @State private var creatingProject = false
    @State private var projectName = ""
    @State private var abbreviation = ""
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
                    pageLabel("Today", systemImage: "sun.max")
                        .badge(awaitingCount)
                        .sidebarSelection(.today, selected: appState.selection)
                    pageLabel("Calendar", systemImage: "calendar")
                        .sidebarSelection(.calendar, selected: appState.selection)
                    pageLabel("Timeline", systemImage: "chart.line.uptrend.xyaxis")
                        .sidebarSelection(.timeline, selected: appState.selection)
                    pageLabel("Statistics", systemImage: "chart.bar.xaxis")
                        .sidebarSelection(.stats, selected: appState.selection)
                }

                Section {
                    ForEach(visibleProjects) { project in
                        ProjectSidebarRow(project: project)
                            .sidebarSelection(.project(project.persistentModelID), selected: appState.selection)
                            .contextMenu {
                                Button("Delete Project…", role: .destructive) {
                                    projectPendingDeletion = project
                                }
                            }
                    }
                    .onMove(perform: moveProjects)
                } header: {
                    Text("Projects").font(.appSidebarHeader)
                }
            }
            .font(.appSidebar)
            .environment(\.sidebarRowSize, .large)
            .safeAreaInset(edge: .bottom) {
                Button { creatingProject = true } label: {
                    Label("New Project", systemImage: "plus")
                        .font(.appSidebar)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.borderless)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 250)
        } detail: {
            detail
        }
        .sheet(item: $appState.confirmingBlock) { block in
            ConfirmBlockSheet(block: block)
        }
        .sheet(isPresented: $appState.showDailyReport) {
            DailyReportView()
        }
        .sheet(isPresented: $creatingProject) {
            VStack(alignment: .leading, spacing: 16) {
                Text("New Project").font(.appTitle2.bold())
                Form {
                    TextField("Project name", text: $projectName).font(.appBody)
                    TextField("Abbreviation", text: $abbreviation, prompt: Text("e.g. VRP")).font(.appBody)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { creatingProject = false }.keyboardShortcut(.cancelAction)
                    Button("Create", action: addProject)
                        .keyboardShortcut(.defaultAction)
                        .disabled(projectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                  abbreviation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(24)
            .frame(width: 380)
            .onDisappear { projectName = ""; abbreviation = "" }
        }
        .confirmationDialog(
            "Delete project “\(projectPendingDeletion?.title ?? "")”?",
            isPresented: Binding(
                get: { projectPendingDeletion != nil },
                set: { if !$0 { projectPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let p = projectPendingDeletion { deleteProject(p) }
                projectPendingDeletion = nil
            }
        } message: {
            Text("This permanently deletes the project and all of its milestones, tasks, and time blocks.")
        }

        .font(.appBody)
        .id(textSize)   // fonts are read when views are built: rebuild when the setting changes
        .environment(\.appearsActive, true)
        .materialActiveAppearance(.active)
    }

    private func pageLabel(_ title: LocalizedStringKey, systemImage: String) -> some View {
        Label {
            Text(title).font(.appSidebarTitle)
        } icon: {
            Image(systemName: systemImage)
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch appState.selection ?? .today {
        case .today:
            TodayView()
        case .calendar:
            CalendarWeekView()
        case .timeline:
            ProjectTimelineView()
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
        let title = projectName.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = abbreviation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !code.isEmpty else { return }
        let project = Project(title: title, abbreviation: code, colorHex: color, sortIndex: index)
        context.insert(project)
        let milestone = Milestone(title: L10n.text("Milestone 1"), sortIndex: 0)
        context.insert(milestone)
        milestone.project = project
        try? context.save()
        creatingProject = false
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
                .fill(Palette.color(project.colorHex))
                .frame(width: 9, height: 9)
            Text(project.title.isEmpty ? L10n.text("Untitled project") : project.title)
                .font(.appSidebarTitle)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }
}

private extension View {
    func sidebarSelection(_ item: SidebarItem, selected: SidebarItem?) -> some View {
        let isSelected = selected == item
        let selectionText = Color(nsColor: .alternateSelectedControlTextColor)
        return self
            .foregroundColor(isSelected ? selectionText : nil)
            .listItemTint(isSelected ? .fixed(selectionText) : nil)
            .listRowBackground(isSelected ? RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlAccentColor))
                .padding(.horizontal, 10) : nil)
            .tag(item)
    }
}
