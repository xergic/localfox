import LocalfoxKit
import SwiftUI

/// The menu bar popover: runtime status and quick actions only.
struct MenuView: View {
    @Environment(AppState.self) private var state

    var scrolls = true
    var forcesHover = false

    @State private var listHeight: CGFloat = Theme.Metrics.maximumListHeight
    @State private var isRefreshing = false
    @State private var query = ""
    /// Moved by the arrow keys. Nil until one is pressed, so a fresh query
    /// highlights its first match rather than whatever was picked before.
    @State private var keyboardSelectionID: UUID?
    @State private var actionsTarget: Service?
    /// The palette takes the keyboard, so closing it hands it back to the search.
    @State private var searchFocusRequest = 0

    var body: some View {
        let visible = state.sections(matching: query)
        let ordered = visible.flatMap(\.visibleRows).flatMap { section in
            section.project.services + section.worktrees
                .filter { !query.isEmpty || state.showsRows(of: $0) }
                .flatMap(\.services)
        }
        let selected = selection(in: ordered)
        let target = selected ?? ordered.first
        let selectedID = actionsTarget?.id ?? selected?.id
        VStack(spacing: 0) {
            header

            if state.needsSetup && state.projects.isEmpty {
                setupWall
            } else if state.projects.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "folder.badge.plus").font(.title).foregroundStyle(Theme.accent)
                    Text("No projects yet").font(.headline)
                    HStack {
                        Button("Add Project…") { present(.project) }
                        Button("Route a Port…") { present(.route) }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            } else {
                if state.needsSetup { setupBanner }
                searchField
                if visible.isEmpty && !query.isEmpty {
                    VStack(spacing: 10) {
                        Text("No matching services")
                            .font(.lfDetail)
                            .foregroundStyle(Theme.secondaryText)
                        Button("Clear Search") { query = "" }
                            .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                } else {
                    list(visible, selectedID: selectedID)
                }
            }

            UpdateBanner()
            Divider()
            footer(target: target)
        }
        .frame(width: Theme.Metrics.popoverWidth)
        // The palette needs room of its own over a short list.
        .frame(minHeight: actionsTarget == nil ? nil : 440, alignment: .top)
        // The live popover keeps the window's own material.
        .background(scrolls ? Color.clear : Theme.toolbarBackground)
        .overlay {
            if let actionsTarget {
                QuickActions(service: actionsTarget, dismiss: dismissActions)
            }
        }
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
        .onDisappear {
            keyboardSelectionID = nil
            query = ""
            actionsTarget = nil
        }
        .onChange(of: query) { keyboardSelectionID = nil }
        .onChange(of: target?.id) {
            if actionsTarget != nil { dismissActions() }
        }
    }

    private func dismissActions() {
        actionsTarget = nil
        searchFocusRequest += 1
    }

    private var searchField: some View {
        SearchField(
            text: $query,
            prompt: "Search services or domains",
            focusesOnAppear: true,
            isLive: scrolls,
            focusRequest: searchFocusRequest
        )
        .padding(.horizontal, 10)
        .padding(.bottom, 4)
    }

    private func handle(_ press: KeyPress, in ordered: [Service]) -> KeyPress.Result {
        guard actionsTarget == nil, !ordered.isEmpty else { return .ignored }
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
        case .delete where press.phase == .down && press.modifiers.contains(.command):
            guard let service = selection(in: ordered), state.status(of: service).canStop else { return .ignored }
            Task { await state.stop(service) }
            return .handled
        case "r" where press.modifiers.contains(.command):
            guard let directory = selection(in: ordered)?.directory else { return .ignored }
            NSWorkspace.shared.activateFileViewerSelecting([directory])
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
        HStack(spacing: 8) {
            AppIconView(size: 22)
            Text(AppInfo.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
            if !state.projects.isEmpty { PopoverSummary() }
            Spacer(minLength: 4)
            headerButton("plus", help: "Add a project or route a port") {
                popUpMenu([
                    ("Add Project…", { present(.project) }),
                    ("Route a Port…", { present(.route) }),
                ])
            }
            // The helper is approved in System Settings, outside this process,
            // and nothing else re-reads it while only the popover is open.
            IconButton(
                symbol: "arrow.clockwise",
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
                    await state.refreshLastResponses()
                    isRefreshing = false
                }
            }
        }
        .padding(.horizontal, Theme.Metrics.contentInset)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private func headerButton(_ symbol: String, help: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        IconButton(
            symbol: symbol,
            help: help,
            symbolSize: Theme.Metrics.headerSymbolSize,
            frameSize: Theme.Metrics.headerButtonSize,
            filled: true,
            action: action
        )
    }

    private func present(_ sheet: DashboardSheet) {
        state.presentedSheet = sheet
        WindowPresenter.showDashboard()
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
            Text(state.setupReason)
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
            Text(state.setupReason)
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
            state.dashboardScope = .setup
            WindowPresenter.showDashboard()
        }
    }

    private func list(_ sections: [ProjectListSection], selectedID: UUID?) -> some View {
        ScrollViewReader { proxy in
            MeasuredScrollView(height: $listHeight, maximum: Theme.Metrics.maximumListHeight, scrolls: scrolls) {
                VStack(alignment: .leading, spacing: 5) {
                    if let error = state.lastError {
                        ErrorBanner(message: error) { state.clearError() }
                    }
                    ForEach(sections) { section in
                        if section.id != sections.first?.id { separator }
                        if let group = section.group {
                            ProjectGroupHeader(
                                group: group, count: section.rows.count,
                                searching: !query.trimmingCharacters(in: .whitespaces).isEmpty
                            )
                        }
                        ForEach(section.visibleRows, id: \.project.id) { row in
                            if row.project.id != section.rows.first?.project.id { separator }
                            ProjectSection(
                                project: row.project,
                                worktrees: row.worktrees,
                                forcesHover: forcesHover,
                                keyboardSelectionID: selectedID,
                                opensWorktrees: !query.isEmpty
                            )
                        }
                    }
                }
                .padding(.horizontal, Theme.Metrics.listInset)
                .padding(.bottom, 6)
            }
            .onChange(of: selectedID) {
                guard let selectedID else { return }
                proxy.scrollTo(selectedID)
            }
        }
    }

    private var separator: some View {
        Divider().padding(.horizontal, Theme.Metrics.listRowPaddingH)
    }

    private func footer(target: Service?) -> some View {
        HStack(spacing: 8) {
            Button {
                WindowPresenter.showDashboard()
            } label: {
                Label("Dashboard", systemImage: "sidebar.left")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.primaryText)
                    .frame(minHeight: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(AppControlStyle())
            Spacer()
            QuickActionsButton(isDisabled: target == nil) {
                if actionsTarget != nil { dismissActions() } else { actionsTarget = target }
            }
            IconButton(
                symbol: "slider.horizontal.3",
                help: "Preferences",
                symbolSize: 13,
                frameSize: 24,
                filled: true
            ) {
                state.presentedSheet = .general
                WindowPresenter.showDashboard()
            }
            // ImageRenderer cannot draw the native menu control.
            if scrolls {
                moreActions
            } else {
                moreLabel
            }
        }
        .padding(.horizontal, Theme.Metrics.contentInset)
        .padding(.vertical, 7)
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
            Button("About Localfox  \(AppInfo.versionLabel)") {
                present(.about)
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

/// "3 running", plus whatever needs a second look.
private struct PopoverSummary: View {
    @Environment(AppState.self) private var state

    var body: some View {
        var (running, failed, shared) = (0, 0, 0)
        for service in state.allServices {
            let status = state.status(of: service)
            if case .failed = status { failed += 1 }
            if status.isRunning { running += 1 }
            if state.tunnel(of: service).isLive { shared += 1 }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) {
                Text("\(running) running").foregroundStyle(Theme.secondaryText)
                if failed > 0 { Text("· \(failed) failed").foregroundStyle(Theme.danger) }
                if shared > 0 { Text("· \(shared) shared").foregroundStyle(Theme.publicShare) }
            }
            HStack(spacing: 8) {
                Label(String(running), systemImage: "play.fill").foregroundStyle(Theme.secondaryText)
                if failed > 0 {
                    Label(String(failed), systemImage: "exclamationmark.triangle").foregroundStyle(Theme.danger)
                }
                if shared > 0 { Label(String(shared), systemImage: "link").foregroundStyle(Theme.publicShare) }
            }
        }
        .font(.lfCaption.monospacedDigit())
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(running) running, \(failed) failed, \(shared) shared")
    }
}
