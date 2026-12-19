import LocalfoxKit
import SwiftUI

/// The menu bar popover: runtime status and quick actions only.
struct MenuView: View {
    @Environment(AppState.self) private var state
    @Environment(\.openWindow) private var openWindow

    var scrolls = true
    var forcesHover = false

    @State private var listHeight: CGFloat = Theme.Metrics.maximumListHeight
    @State private var isRefreshing = false
    @State private var query = ""
    /// Moved by the arrow keys. Nil until one is pressed, so a fresh query
    /// highlights its first match rather than whatever was picked before.
    @State private var keyboardSelectionID: UUID?

    var body: some View {
        let visible = state.sections(matching: query)
        let ordered = visible.flatMap { section in
            section.project.services + section.worktrees
                .filter { !query.isEmpty || state.showsRows(of: $0) }
                .flatMap(\.services)
        }
        let selectedID = selection(in: ordered)?.id
        VStack(spacing: 0) {
            header

            if state.needsSetup && state.projects.isEmpty {
                setupWall
            } else if state.projects.isEmpty {
                EmptyStateView(
                    symbol: "folder.badge.plus",
                    message: "No projects yet",
                    hint: "Add one from the Localfox window"
                )
            } else {
                if state.needsSetup { setupBanner }
                searchField
                if visible.isEmpty {
                    EmptyStateView(symbol: "magnifyingglass", message: "No services match \u{201C}\(query)\u{201D}", hint: nil)
                } else {
                    list(visible, selectedID: selectedID)
                }
            }

            UpdateBanner()
            Divider().overlay(Theme.separator)
            footer
        }
        .frame(width: Theme.Metrics.popoverWidth)
        .background(Theme.sidebarBackground)
        .themedSurface(state.appearance.colorScheme)
        // On the root rather than the field, so the keys still work after a
        // click lands on a row and the field loses focus.
        .onKeyPress { press in handle(press, in: ordered) }
        .onAppear {
            Task {
                // The helper is approved in System Settings, outside this process,
                // and trust is only read while the helper can answer. A check made
                // before approval would keep this wall up over a working setup.
                if state.needsSetup { await state.refreshSetup() }
                await state.refreshLastResponses()
            }
        }
        .task(id: state.versionDirectories) { await state.refreshVersions() }
        .onDisappear { query = "" }
        .onChange(of: query) { keyboardSelectionID = nil }
    }

    private var searchField: some View {
        SearchField(
            text: $query,
            prompt: "Search services, domains, ports",
            focusesOnAppear: true,
            isLive: scrolls
        )
        .padding(.horizontal, Theme.Metrics.contentInset)
        .padding(.top, 2)
        .padding(.bottom, 4)
    }

    private func handle(_ press: KeyPress, in ordered: [Service]) -> KeyPress.Result {
        guard !ordered.isEmpty else { return .ignored }
        switch press.key {
        case .downArrow:
            return moveSelection(by: 1, in: ordered)
        case .upArrow:
            return moveSelection(by: -1, in: ordered)
        case .return:
            guard let service = selection(in: ordered) else { return .ignored }
            if let url = state.url(for: service) {
                NSWorkspace.shared.open(url)
                return .handled
            }
            guard state.status(of: service).canStart else { return .ignored }
            Task { await state.start(service) }
            return .handled
        case .delete where press.modifiers.contains(.command):
            guard let service = selection(in: ordered), state.status(of: service).canStop else { return .ignored }
            Task { await state.stop(service) }
            return .handled
        default:
            return .ignored
        }
    }

    /// The row Return and Cmd-Delete act on. A typed query always has one, so
    /// "api, Return" opens it without touching the arrows.
    private func selection(in ordered: [Service]) -> Service? {
        if let keyboardSelectionID, let match = ordered.first(where: { $0.id == keyboardSelectionID }) {
            return match
        }
        return query.isEmpty ? nil : ordered.first
    }

    private func moveSelection(by step: Int, in ordered: [Service]) -> KeyPress.Result {
        guard !ordered.isEmpty else { return .ignored }
        let current = selection(in: ordered).flatMap { selected in ordered.firstIndex { $0.id == selected.id } }
        let next = current.map { ($0 + step + ordered.count) % ordered.count } ?? (step > 0 ? 0 : ordered.count - 1)
        keyboardSelectionID = ordered[next].id
        return .handled
    }

    private var header: some View {
        AppHeader(stacksSummary: true) {
            if !state.projects.isEmpty || !state.needsSetup { ServiceSummary() }
        } trailing: {
            // The helper is approved in System Settings, outside this process,
            // and nothing else re-reads it while only the popover is open.
            IconButton(
                symbol: "arrow.trianglehead.2.clockwise",
                help: "Check setup again",
                symbolSize: Theme.Metrics.headerSymbolSize,
                frameSize: Theme.Metrics.headerButtonSize,
                filled: true,
                spins: isRefreshing
            ) {
                guard !isRefreshing else { return }
                isRefreshing = true
                Task {
                    await state.refreshSetup()
                    isRefreshing = false
                }
            }
        }
        .padding(.horizontal, Theme.Metrics.contentInset)
        .padding(.top, 12)
        .padding(.bottom, 12)
        .background(Theme.toolbarBackground)
    }

    /// New installations have no service controls competing for this space.
    private var setupWall: some View {
        VStack(spacing: 8) {
            Image(systemName: "lock.shield")
                .font(.system(size: 24))
                .foregroundStyle(Theme.accentText)
                .padding(.bottom, 2)
            Text("Finish setting up local HTTPS")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
            Text(setupReason)
                .font(.lfDetail)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            openSetup.padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 28)
    }

    private var setupBanner: some View {
        HStack(spacing: 8) {
            Text(setupReason)
                .font(.lfDetail)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            openSetup
        }
        .padding(.horizontal, Theme.Metrics.contentInset)
        .padding(.vertical, 6)
    }

    private var openSetup: some View {
        ActionButton(title: "Open Setup", symbol: "arrow.up.forward.app", isPrimary: true) {
            state.selectedServiceID = nil
            WindowPresenter.showDashboard(openWindow)
        }
    }

    private var setupReason: String {
        switch state.helper {
        case .notRegistered: "Install the Localfox helper to enable local HTTPS."
        case .requiresApproval: "Approve the Localfox helper in System Settings to enable local HTTPS."
        case .enabledButUnreachable: "The Localfox helper is not responding."
        case .versionMismatch: "The installed helper needs an update."
        case .ready(_, false): "The local HTTPS proxy is stopped."
        case .ready: "Local HTTPS needs a trusted certificate."
        }
    }

    private func list(_ sections: [(project: Project, worktrees: [WorktreeCheckout])], selectedID: UUID?) -> some View {
        ScrollViewReader { proxy in
            MeasuredScrollView(height: $listHeight, maximum: Theme.Metrics.maximumListHeight, scrolls: scrolls) {
                VStack(alignment: .leading, spacing: 10) {
                    if let error = state.lastError {
                        ErrorBanner(message: error) { state.clearError() }
                    }
                    ForEach(sections, id: \.project.id) { section in
                        ProjectSection(
                            project: section.project,
                            worktrees: section.worktrees,
                            forcesHover: forcesHover,
                            keyboardSelectionID: selectedID,
                            opensWorktrees: !query.isEmpty
                        )
                    }
                }
                .padding(.horizontal, Theme.Metrics.listInset)
                .padding(.vertical, 6)
            }
            .onChange(of: selectedID) {
                guard let selectedID else { return }
                proxy.scrollTo(selectedID)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            FooterButton(title: "Dashboard", symbol: "sidebar.left", tint: Theme.accentText) {
                WindowPresenter.showDashboard(openWindow)
            }
            Spacer()
            FooterButton(title: "Preferences…", symbol: "slider.horizontal.3") {
                state.presentedPreferences = .general
                WindowPresenter.showDashboard(openWindow)
            }
            // ImageRenderer cannot draw the native menu control.
            if scrolls {
                moreActions
            } else {
                moreLabel
            }
        }
        .padding(.horizontal, Theme.Metrics.contentInset)
        .padding(.vertical, 8)
        .background(Theme.toolbarBackground)
    }

    private var moreLabel: some View {
        Image(systemName: "ellipsis")
            .foregroundStyle(Theme.secondaryText)
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
    }

    private var moreActions: some View {
        let targets = state.allServices.filter {
            $0.kind == .command && state.status(of: $0).canStop && !state.isAdopted($0)
        }
        return Menu {
            Button("About Localfox  " + AppInfo.versionLabel) {
                NSApplication.shared.orderFrontStandardAboutPanel(nil)
            }
            if targets.count > 1 {
                Divider()
                // Confirm inside the menu. A modal alert would dismiss the popover.
                Menu("Stop All Managed Servers…") {
                    Button("Stop \(targets.count) Services", role: .destructive) {
                        Task { await state.stopAll(targets) }
                    }
                }
            }
            Divider()
            Button("Quit Localfox") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            moreLabel
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(Theme.secondaryText)
        .accessibilityLabel("More actions")
        .help("More actions")
    }
}

private struct FooterButton: View {
    let title: String
    let symbol: String
    var tint: Color = Theme.secondaryText
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                Text(title)
            }
            .foregroundStyle(isHovering ? Theme.primaryText : tint)
            .font(.system(size: 12, weight: .medium))
            .frame(minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(AppControlStyle())
        .onHover { isHovering = $0 }
    }
}

/// A project heading and its services.
struct ProjectSection: View {
    let project: Project
    var worktrees: [WorktreeCheckout] = []
    var forcesHover = false
    /// Bound only by the dashboard. The popover has nowhere to show a detail
    /// pane, so it leaves this nil and rows stay unselectable.
    var selection: Binding<UUID?>?
    var showsHoverActions = true
    /// Dashboard only. The popover is a launcher, and a destructive action one
    /// mis-click from Start all does not belong in a window that dismisses itself.
    var showsRemove = false
    /// Dashboard only, for a second reason: a sheet presented from the popover
    /// attaches to a window that closes when it resigns key, which loses the
    /// edit mid-typing.
    var showsEdit = false
    /// The popover's arrow-key selection, drawn like a selected row.
    var keyboardSelectionID: UUID?
    /// While searching, so a matching worktree row is not hidden behind its heading.
    var opensWorktrees = false

    @Environment(AppState.self) private var state
    @State private var isConfirmingRemove = false
    @State private var isEditing = false
    @State private var isPickingIcon = false
    @State private var assets: [ProjectAsset] = []
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 9) {
                ServiceIconView(
                    type: project.services.first?.framework ?? .unknown,
                    projectIconPath: state.iconPath(for: project),
                    isPortRoute: !project.services.isEmpty && project.services.allSatisfy { $0.kind == .portRoute },
                    size: Theme.Metrics.projectIcon
                )
                .overlay(alignment: .bottomTrailing) {
                    Circle()
                        .fill(anyRunning ? Theme.success : Theme.tertiaryText)
                        .frame(width: 7, height: 7)
                        .overlay(Circle().strokeBorder(Theme.background, lineWidth: 1.5))
                        .offset(x: 2, y: 2)
                }
                Text(project.name)
                    .groupLabelStyle()
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)
                if state.isPinned(project) {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.tertiaryText)
                        .help("Pinned to the top")
                }
                // Give the path the full width when the actions are hidden.
                Spacer(minLength: 8)
                if let displayPath = project.displayPath {
                    Text(displayPath)
                        .font(.lfSubtitle)
                        .foregroundStyle(Theme.tertiaryText)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .frame(minWidth: Theme.Metrics.pathMinWidth, alignment: .trailing)
                        .help(displayPath)
                        .opacity(showsActions ? 0 : 1)
                }
            }
            .padding(Theme.Metrics.groupHeaderInsets)
            .overlay(alignment: .trailing) {
                if showsActions { headerActions }
            }
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
            .popover(isPresented: $isPickingIcon, arrowEdge: .bottom) {
                IconPickerView(
                    projectName: project.name,
                    projectDirectory: project.directory,
                    assets: assets,
                    currentPath: project.iconURL?.path
                ) { path in
                    Task { await state.setIcon(path, for: project.id) }
                }
            }

            RowList(project.services) { service in
                ServiceRow(
                    service: service,
                    forcesHover: forcesHover,
                    selection: selection,
                    showsHoverActions: showsHoverActions,
                    isKeyboardSelected: service.id == keyboardSelectionID
                )
            }

            ForEach(worktrees) { checkout in
                WorktreeSection(
                    checkout: checkout,
                    forcesHover: forcesHover,
                    selection: selection,
                    showsHoverActions: showsHoverActions,
                    keyboardSelectionID: keyboardSelectionID,
                    forcesOpen: opensWorktrees
                )
            }
        }
        .sheet(isPresented: $isEditing) {
            // A search result may contain only part of the project.
            if let original = state.projects.first(where: { $0.id == project.id }) {
                EditProjectSheet(project: original).environment(state).allowsAppTermination()
            }
        }
        .alert("Remove \(project.name)?", isPresented: $isConfirmingRemove) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) {
                if let selected = selection?.wrappedValue, state.project(owning: selected)?.id == project.id {
                    selection?.wrappedValue = nil
                }
                Task { await state.remove(projectID: project.id) }
            }
        } message: {
            Text("Localfox forgets this project and its services. Nothing on disk changes.")
        }
    }

    private var headerActions: some View {
        HStack(spacing: 1) {
            if anyActive {
                IconButton(symbol: "stop.fill", tint: Theme.danger, help: "Stop all") {
                    Task { await state.stopAll(project.services) }
                }
            } else {
                IconButton(symbol: "play.fill", tint: Theme.success, help: "Start all") {
                    Task { await state.startAll(project.services) }
                }
            }
            IconButton(
                symbol: state.isPinned(project) ? "pin.slash" : "pin",
                help: state.isPinned(project) ? "Unpin" : "Pin to top"
            ) { state.togglePin(project) }
            IconButton(symbol: "photo", help: "Change icon") {
                assets = state.projectAssets(for: project)
                isPickingIcon = true
            }
            if state.hasIconOverride(project) {
                IconButton(symbol: "arrow.uturn.backward", help: "Use the default icon") {
                    Task { await state.setIcon(nil, for: project.id) }
                }
            }
            if let directory = project.directory {
                IconButton(symbol: "folder", help: "Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([directory])
                }
            }
            if showsEdit {
                IconButton(symbol: "pencil", help: "Edit project") { isEditing = true }
            }
            if showsRemove {
                IconButton(symbol: "trash", help: "Remove project") { isConfirmingRemove = true }
            }
        }
        // On the surface colour, so a long name running under the buttons is
        // covered rather than drawn through them.
        .padding(.leading, 6)
        .background(Theme.sidebarBackground)
        .padding(.trailing, Theme.Metrics.headerActionsInset)
    }

    private var showsActions: Bool { isHovering || forcesHover }

    private var anyRunning: Bool {
        (project.services + worktrees.flatMap(\.services)).contains { state.status(of: $0).isRunning }
    }

    private var anyActive: Bool {
        project.services.contains { state.status(of: $0).canStop }
    }
}

struct RowList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    init(_ items: [Item], @ViewBuilder row: @escaping (Item) -> Row) {
        self.items = items
        self.row = row
    }

    var body: some View {
        VStack(spacing: 1) {
            ForEach(items) { item in row(item) }
        }
    }
}
