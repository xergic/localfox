import LocalfoxKit
import SwiftUI

/// Finder-style source list: the library filters, then projects and their worktrees.
struct DashboardSidebar: View {
    var scrolls = true
    let addProject: () -> Void
    let addRoute: () -> Void

    @Environment(AppState.self) private var state

    var body: some View {
        let listings = state.listings()
        VStack(spacing: 0) {
            // The traffic lights sit here.
            Color.clear.frame(height: Theme.Metrics.toolbarHeight)
            Scrollable(scrolls: scrolls) {
                VStack(alignment: .leading, spacing: 1) {
                    heading("Library")
                    ForEach(library, id: \.scope) { item in
                        SidebarRow(
                            title: item.title,
                            count: item.scope == .setup ? nil : count(item.scope, in: listings),
                            isSelected: state.dashboardScope == item.scope
                        ) {
                            Image(systemName: item.symbol)
                                .foregroundStyle(item.tint)
                        } action: {
                            state.dashboardScope = item.scope
                        }
                    }

                    heading("Projects").padding(.top, 10)
                    ForEach(state.orderedProjects) { project in
                        SidebarProject(project: project, listings: listings)
                    }
                    Button {
                        popUpMenu([("Add Project…", addProject), ("Route a Port…", addRoute)])
                    } label: {
                        Label("Add…", systemImage: "plus")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.secondaryText)
                            .padding(.horizontal, 8)
                            .frame(height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(AppControlStyle())
                }
                .padding(.horizontal, 8)
            }
            Spacer(minLength: 0)
            UpdateBanner()
            Divider()
            footer
        }
    }

    private var library: [LibraryItem] {
        [
            LibraryItem(scope: .all, title: "All Services", symbol: "list.bullet", tint: Theme.accentText),
            LibraryItem(scope: .running, title: "Running", symbol: "play.fill", tint: Theme.accentText),
            LibraryItem(scope: .attention, title: "Needs Attention", symbol: "exclamationmark.triangle", tint: Theme.warning),
            LibraryItem(scope: .shared, title: "Shared", symbol: "link", tint: Theme.accentText),
            LibraryItem(scope: .setup, title: "Local HTTPS", symbol: "lock", tint: state.needsSetup ? Theme.warning : Theme.accentText),
        ]
    }

    private func count(_ scope: DashboardScope, in listings: [ServiceListing]) -> Int {
        listings.count { state.includes($0, in: scope) }
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.secondaryText)
            .padding(.horizontal, 8)
            .padding(.bottom, 3)
    }

    private var footer: some View {
        HStack(spacing: 7) {
            AppIconView(size: 20)
            Text(AppInfo.name).font(.system(size: 13, weight: .semibold))
            Spacer(minLength: 4)
            IconButton(
                symbol: "terminal",
                help: "Set up the CLI, agent skills and MCP connections",
                symbolSize: 13,
                frameSize: 26,
                filled: true
            ) { state.presentedSheet = .agents }
            IconButton(
                symbol: "slider.horizontal.3",
                help: "Preferences",
                symbolSize: 13,
                frameSize: 26,
                filled: true
            ) { state.presentedSheet = .general }
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
    }
}

private struct LibraryItem {
    let scope: DashboardScope
    let title: String
    let symbol: String
    let tint: Color
}

private struct SidebarRow<Icon: View, Accessory: View>: View {
    let title: String
    var count: Int?
    let isSelected: Bool
    var indent: CGFloat = 0
    @ViewBuilder let icon: () -> Icon
    @ViewBuilder let accessory: () -> Accessory
    let action: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            icon()
                .font(.system(size: 12, weight: .medium))
                .frame(width: 16)
            Text(title)
                .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            accessory()
            if let count {
                Text(String(count))
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.leading, 8 + indent)
        .padding(.trailing, 8)
        .frame(height: 30)
        .background(isSelected ? Theme.sidebarSelection : .clear, in: .row)
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, action)
    }
}

extension SidebarRow where Accessory == EmptyView {
    init(
        title: String,
        count: Int? = nil,
        isSelected: Bool,
        indent: CGFloat = 0,
        @ViewBuilder icon: @escaping () -> Icon,
        action: @escaping () -> Void
    ) {
        self.init(
            title: title, count: count, isSelected: isSelected, indent: indent,
            icon: icon, accessory: { EmptyView() }, action: action
        )
    }
}

/// A project, its worktrees and everything that can be done to it.
private struct SidebarProject: View {
    let project: Project
    let listings: [ServiceListing]

    @Environment(AppState.self) private var state
    @State private var isConfirmingRemove = false
    @State private var isEditing = false
    @State private var isPickingIcon = false
    @State private var assets: [ProjectAsset] = []
    @State private var isHovering = false

    var body: some View {
        let isSelected = state.dashboardScope == .project(project.id)
        VStack(spacing: 1) {
            SidebarRow(
                title: project.name,
                count: isHovering ? nil : listings.count { state.includes($0, in: .project(project.id)) },
                isSelected: isSelected
            ) {
                ProjectIcon(project: project, size: 15, tint: Theme.accentText)
            } accessory: {
                if state.isPinned(project) {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.tertiaryText)
                        .help("Pinned to the top")
                }
                if isHovering {
                    Menu { menu } label: { Image(systemName: "ellipsis") }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .accessibilityLabel("Project actions")
                }
            } action: {
                state.dashboardScope = .project(project.id)
            }
            .onHover { isHovering = $0 }
            .contextMenu { menu }
            .help(project.displayPath ?? project.name)
            .popover(isPresented: $isPickingIcon, arrowEdge: .trailing) {
                IconPickerView(
                    projectName: project.name,
                    projectDirectory: project.directory,
                    assets: assets,
                    currentPath: project.iconURL?.path
                ) { path in
                    Task { await state.setIcon(path, for: project.id) }
                }
            }

            ForEach(state.worktrees.checkouts(for: project.id)) { checkout in
                worktree(checkout)
            }
        }
        .sheet(isPresented: $isEditing) {
            EditProjectSheet(project: project).environment(state).allowsAppTermination()
        }
        .alert("Remove \(project.name)?", isPresented: $isConfirmingRemove) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) {
                if state.dashboardScope == .project(project.id) { state.dashboardScope = .all }
                Task { await state.remove(projectID: project.id) }
            }
        } message: {
            Text("Localfox forgets this project and its services. Nothing on disk changes.")
        }
    }

    private func worktree(_ checkout: WorktreeCheckout) -> some View {
        let isSelected = state.dashboardScope == .worktree(checkout.id)
        let isRunning = checkout.services.contains { state.status(of: $0).isRunning }
        return SidebarRow(title: checkout.label, isSelected: isSelected, indent: 16) {
            Image(systemName: "arrow.triangle.branch")
                .foregroundStyle(Theme.secondaryText)
        } accessory: {
            if isRunning { StateDot(color: Theme.success) }
        } action: {
            state.dashboardScope = .worktree(checkout.id)
        }
        .help(checkout.directory.path)
        .contextMenu {
            if checkout.services.contains(where: { state.status(of: $0).canStop }) {
                Button("Stop All") { Task { await state.stopAll(checkout.services) } }
            } else {
                Button("Start All") { Task { await state.startAll(checkout.services) } }
            }
            Button("Reveal in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([checkout.directory])
            }
        }
    }

    @ViewBuilder
    private var menu: some View {
        if project.services.contains(where: { state.status(of: $0).canStop }) {
            Button("Stop All") { Task { await state.stopAll(project.services) } }
        } else {
            Button("Start All") { Task { await state.startAll(project.services) } }
        }
        Divider()
        Button(state.isPinned(project) ? "Unpin" : "Pin to Top") { state.togglePin(project) }
        Button("Change Icon…") {
            assets = state.projectAssets(for: project)
            isPickingIcon = true
        }
        if state.hasIconOverride(project) {
            Button("Use Default Icon") { Task { await state.setIcon(nil, for: project.id) } }
        }
        if let directory = project.directory {
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([directory]) }
        }
        Divider()
        Button("Edit Project…") { isEditing = true }
        Button("Remove Project…", role: .destructive) { isConfirmingRemove = true }
    }
}
