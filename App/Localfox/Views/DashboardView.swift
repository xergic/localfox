import AppKit
import LocalfoxKit
import SwiftUI

/// The main window. Chrome only; everything renderable lives in `DashboardContent`.
struct DashboardView: View {
    @Environment(AppState.self) private var state
    @State private var window: NSWindow?

    var body: some View {
        DashboardContent()
            .background(Theme.background)
            .themedSurface(state.appearance.colorScheme)
            .background(WindowAccessor(onAttach: attach))
            // `attach` runs once per window, so a preference flipped while the
            // dashboard is open would leave the AppKit chrome on the old theme.
            .onChange(of: state.appearance.colorScheme) {
                if let window { applyAppearance(to: window) }
            }
    }

    private func attach(_ window: NSWindow) {
        self.window = window
        WindowPresenter.attach(window)
        window.isRestorable = false
        applyAppearance(to: window)
    }

    /// The window is drawn by SwiftUI, but its own background flashes the other
    /// theme during a resize without this.
    private func applyAppearance(to window: NSWindow) {
        window.appearance = state.appearance.nsAppearance
        window.backgroundColor = NSColor(Theme.background)
    }
}

/// Deliberately free of `NavigationSplitView`, `List`, `Table`, `.toolbar` and
/// `.searchable`, all of which need a hosting window and render blank under
/// `ImageRenderer`, which is how the design is reviewed.
struct DashboardContent: View {
    @Environment(AppState.self) private var state

    var scrolls = true
    @State private var query = ""
    @State private var sort: TableSort?
    @State private var paneHeight: CGFloat = Theme.Metrics.dashboardHeight
    @State private var tableHeight: CGFloat = 240
    @State private var actionsTarget: Service?
    @AppStorage("dashboard.showsInspector") private var showsInspector = true
    @State private var searchFocusRequest = 0
    @State private var isRefreshing = false
    @FocusState private var isTableFocused: Bool

    var body: some View {
        @Bindable var state = state
        let rows = rows
        let current = rows.first { $0.id == state.selectedServiceID } ?? rows.first

        HStack(spacing: 0) {
            DashboardSidebar(
                scrolls: scrolls,
                addProject: { state.presentedSheet = .project },
                addRoute: { state.presentedSheet = .route }
            )
            .frame(width: Theme.Metrics.sidebarWidth)
            .background {
                if scrolls { SidebarMaterial() } else { Theme.sidebarBackground }
            }
            Divider()
            VStack(spacing: 0) {
                toolbar(count: rows.count, target: current?.service)
                Divider()
                banners
                if state.dashboardScope == .setup {
                    setupPage
                } else if state.projects.isEmpty {
                    emptyProjects
                } else {
                    services(rows, current: current)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.background)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { paneHeight = $0 }
        }
        // The window hides its title bar, so the columns run up beneath it.
        .ignoresSafeArea(.container, edges: .top)
        .overlay {
            if let actionsTarget {
                QuickActions(service: actionsTarget, dismiss: dismissActions)
            }
        }
        .background { if scrolls { shortcuts } }
        .task(id: state.versionDirectories) { await state.refreshVersions() }
        // A response is only read when something started, never on a timer.
        .task(id: state.runningCount) { await state.refreshLastResponses() }
        .onChange(of: state.dashboardScope) { query = "" }
        .onChange(of: current?.id) {
            if actionsTarget != nil { dismissActions() }
        }
        .onChange(of: state.dashboardRevealRequest) {
            query = ""
            actionsTarget = nil
            isTableFocused = true
        }
        .sheet(item: $state.presentedSheet, onDismiss: state.sheetDidDismiss) { sheet in
            Group {
                switch sheet {
                case .project: AddProjectSheet()
                case .route: AddRouteSheet()
                case .general: PreferencesSheet()
                case .proxy: PreferencesSheet(category: .proxy)
                case .agents: PreferencesSheet(category: .agents)
                case .about: AboutSheet()
                }
            }
            .environment(state)
            .allowsAppTermination()
        }
        // The helper is approved in System Settings, outside this process, so
        // returning to Localfox is the only signal that anything changed.
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didBecomeActiveNotification
        )) { _ in
            Task {
                await state.refreshSetup()
                await state.refreshWorktrees()
                await state.refreshLastResponses()
            }
        }
    }

    private func dismissActions() {
        actionsTarget = nil
        isTableFocused = true
    }

    private var rows: [ServiceListing] {
        let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        let shown = state.listings(matching: query)
            .filter { state.includes($0, in: state.dashboardScope, searching: searching) }
        return state.sorted(shown, by: sort)
    }

    private var title: String {
        switch state.dashboardScope {
        case .all: "All Services"
        case .running: "Running"
        case .attention: "Needs Attention"
        case .shared: "Shared"
        case .setup: "Local HTTPS"
        case let .project(id): state.projects.first { $0.id == id }?.name ?? "Project"
        case let .worktree(id):
            state.worktrees.checkouts.values.joined().first { $0.id == id }?.label ?? "Worktree"
        }
    }

    private func toolbar(count: Int, target: Service?) -> some View {
        let isSetup = state.dashboardScope == .setup
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                Text(isSetup ? "Helper and certificate" : "\(count) \(count == 1 ? "service" : "services")")
                    .font(.lfCaption)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 8)
            IconButton(
                symbol: "plus",
                help: "Add a project or route a port",
                symbolSize: 14,
                frameSize: 28,
                filled: true
            ) {
                popUpMenu([
                    ("Add Project…", { state.presentedSheet = .project }),
                    ("Route a Port…", { state.presentedSheet = .route }),
                ])
            }
            IconButton(
                symbol: "arrow.clockwise",
                help: "Check setup and responses again",
                symbolSize: 13,
                frameSize: 28,
                filled: true,
                spins: isRefreshing
            ) { refresh() }
            if !isSetup {
                IconButton(
                    symbol: "rectangle.bottomthird.inset.filled",
                    tint: showsInspector ? Theme.accent : Theme.secondaryText,
                    help: showsInspector ? "Hide inspector (⌥⌘I)" : "Show inspector (⌥⌘I)",
                    symbolSize: 15,
                    frameSize: 28,
                    filled: true
                ) { showsInspector.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
                QuickActionsButton(isDisabled: target == nil) {
                    if actionsTarget != nil { dismissActions() } else { actionsTarget = target }
                }
                SearchField(
                    text: $query, prompt: "Search services", isLive: scrolls,
                    focusRequest: searchFocusRequest, showsShortcut: true
                )
                    .frame(width: 202)
                    .onKeyPress(.downArrow) { move(by: 1) }
                    .onKeyPress(.upArrow) { move(by: -1) }
                    .onKeyPress(.return) { activate() }
            }
        }
        .padding(.leading, 17)
        .padding(.trailing, 12)
        .frame(height: Theme.Metrics.toolbarHeight)
        .background(Theme.card)
    }

    @ViewBuilder
    private var banners: some View {
        if let error = state.lastError {
            ErrorBanner(message: error) { state.clearError() }
                .padding(.horizontal, 12)
                .padding(.top, 8)
        }
        if state.needsSetup, state.dashboardScope != .setup, !state.projects.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "lock.shield").foregroundStyle(Theme.warning)
                Text(state.setupReason).font(.lfDetail)
                Spacer()
                ActionButton(title: "Open Setup", isPrimary: true) { state.dashboardScope = .setup }
            }
            .padding(.horizontal, 17)
            .padding(.vertical, 8)
            Divider()
        }
    }

    private var setupPage: some View {
        Scrollable(scrolls: scrolls) {
            VStack(alignment: .leading, spacing: 18) {
                SetupCard()
                DiagnosticsCard()
            }
            .padding(Theme.Metrics.detailPadding)
        }
    }

    private var emptyProjects: some View {
        Scrollable(scrolls: scrolls) {
            VStack(spacing: 10) {
                EmptyStateView(
                    symbol: "folder.badge.plus",
                    message: "No projects yet",
                    hint: "Add a project directory to get started"
                )
                HStack {
                    ActionButton(title: "Add Project", symbol: "plus", isPrimary: true) {
                        state.presentedSheet = .project
                    }
                    ActionButton(title: "Route a Port", symbol: "arrow.left.arrow.right") {
                        state.presentedSheet = .route
                    }
                }
                if state.needsSetup { SetupCard().padding(.top, 14) }
            }
            .padding(Theme.Metrics.detailPadding)
        }
    }

    @ViewBuilder
    private func services(_ rows: [ServiceListing], current: ServiceListing?) -> some View {
        ServiceTableHeader(sort: $sort)
        Divider()
        if rows.isEmpty {
            VStack(spacing: 9) {
                Image(systemName: query.isEmpty ? "server.rack" : "magnifyingglass")
                    .font(.title)
                    .foregroundStyle(Theme.secondaryText)
                Text(query.isEmpty ? emptyMessage : "No matching services")
                    .font(.headline)
                if !query.isEmpty {
                    Button("Clear Search") { query = "" }
                } else if state.dashboardScope != .all {
                    Button("Show All Services") { state.dashboardScope = .all }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 44)
            Spacer(minLength: 0)
        } else {
            table(rows, current: current)
            if let current, showsInspector {
                Divider()
                Scrollable(scrolls: scrolls) {
                    ServiceDetailPane(
                        service: current.service,
                        project: current.project,
                        worktreeLabel: current.checkout?.label,
                        scrolls: scrolls
                    )
                    .padding(.horizontal, Theme.Metrics.detailPadding)
                    .padding(.vertical, 15)
                }
                // Another service starts at the top, not where this one was scrolled to.
                .id(current.id)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    private var emptyMessage: String {
        switch state.dashboardScope {
        case .attention: "No services need attention"
        case .running: "No services are running"
        case .shared: "No services are shared"
        default: "No services in this view"
        }
    }

    private func table(_ rows: [ServiceListing], current: ServiceListing?) -> some View {
        ScrollViewReader { proxy in
            MeasuredScrollView(height: $tableHeight, maximum: showsInspector ? max(130, paneHeight * 0.42) : nil, scrolls: scrolls) {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, listing in
                        ServiceTableRow(
                            listing: listing,
                            isSelected: listing.id == current?.id,
                            isStriped: index % 2 == 1
                        )
                        .onTapGesture {
                            state.selectedServiceID = listing.id
                            isTableFocused = true
                        }
                        .contextMenu { ServiceMenu(service: listing.service) }
                    }
                }
                .padding(.vertical, 4)
            }
            .onChange(of: current?.id, initial: true) {
                if let current { proxy.scrollTo(current.id) }
            }
            .onChange(of: sort) {
                if let current { proxy.scrollTo(current.id) }
            }
            .onChange(of: showsInspector) {
                if let current { proxy.scrollTo(current.id) }
            }
        }
        .focusable(scrolls)
        .focusEffectDisabled()
        .focused($isTableFocused)
        .defaultFocus($isTableFocused, true)
        .onKeyPress(.downArrow) { move(by: 1) }
        .onKeyPress(.upArrow) { move(by: -1) }
        .onKeyPress(.return) { activate() }
        .onKeyPress(phases: .down) { press in
            guard actionsTarget == nil, press.modifiers.contains(.command), let service = currentService else { return .ignored }
            // A stopped row disappears from Running. Its replacement is a preview,
            // not an explicit target for a second destructive shortcut.
            if press.key == .delete, service.id == state.selectedServiceID, state.status(of: service).canStop {
                Task { await state.stop(service) }
                return .handled
            }
            if press.key == "r", let directory = service.directory {
                NSWorkspace.shared.activateFileViewerSelecting([directory])
                return .handled
            }
            return .ignored
        }
    }

    /// Command-F, which no visible control owns.
    private var shortcuts: some View {
        Button("Search") { searchFocusRequest += 1 }
            .keyboardShortcut("f", modifiers: .command)
            .opacity(0)
            .accessibilityHidden(true)
    }

    private var currentService: Service? {
        let rows = rows
        return (rows.first { $0.id == state.selectedServiceID } ?? rows.first)?.service
    }

    private func move(by step: Int) -> KeyPress.Result {
        let rows = rows
        guard actionsTarget == nil, !rows.isEmpty else { return .ignored }
        let current = rows.firstIndex { $0.id == state.selectedServiceID } ?? 0
        state.selectedServiceID = rows[(current + step + rows.count) % rows.count].id
        return .handled
    }

    /// Return opens a running service and starts a stopped one, as in the popover.
    private func activate() -> KeyPress.Result {
        guard actionsTarget == nil, let service = currentService else { return .ignored }
        if let url = state.url(for: service) {
            NSWorkspace.shared.open(url)
        } else if state.status(of: service).canStart {
            Task { await state.start(service) }
        } else {
            return .ignored
        }
        return .handled
    }

    private func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        Task {
            await state.refreshSetup()
            await state.refreshWorktrees()
            await state.refreshLastResponses()
            isRefreshing = false
        }
    }
}

/// The sidebar's vibrancy, which `ImageRenderer` cannot draw.
private struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// A titled group of facts, one step up from the surface.
struct DetailCard<Content: View>: View {
    let title: String
    /// Only where the glyph carries meaning, such as a candidate's checkmark in
    /// Add Project. A decorative one beside every title was dropped.
    var symbol: String?
    /// When bound, the title row becomes a disclosure and the card collapses to
    /// its header, for a panel that is only wanted once something has gone wrong.
    var isExpanded: Binding<Bool>?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let isExpanded {
                Button { isExpanded.wrappedValue.toggle() } label: {
                    titleRow(isOpen: isExpanded.wrappedValue)
                }
                .buttonStyle(.plain)
            } else {
                titleRow(isOpen: nil)
            }

            if isExpanded?.wrappedValue ?? true {
                CardDivider()
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.Metrics.cardPaddingH)
                    .padding(.vertical, Theme.Metrics.cardPaddingV)
            }
        }
        .background(CardBackground())
    }

    private func titleRow(isOpen: Bool?) -> some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.tertiaryText)
            }
            Text(title).font(.lfName).foregroundStyle(Theme.primaryText)
            if let isOpen {
                Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.tertiaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Metrics.cardPaddingH)
        .padding(.vertical, Theme.Metrics.cardPaddingV)
        .contentShape(Rectangle())
    }
}

/// One fact in a `DetailCard`. Monospace by default, since most values are
/// commands, paths, domains and pids; prose passes `.lfDetail`.
struct LabeledRow: View {
    let label: String
    let value: String
    var valueFont: Font = .lfSubtitle
    var tint: Color = Theme.primaryText

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.lfDetail)
                .foregroundStyle(Theme.secondaryText)
            Spacer(minLength: 12)
            Text(value)
                .font(valueFont)
                .foregroundStyle(tint)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
    }
}

struct CardDivider: View {
    var body: some View {
        Divider().overlay(Theme.separator)
    }
}

/// Wraps content in a `ScrollView` only when it is going to be drawn on screen.
///
/// `ImageRenderer` lays out in a single pass and never draws scroll content, so
/// a snapshot of a scrollable pane comes out blank.
struct Scrollable<Content: View>: View {
    var scrolls = true
    @ViewBuilder let content: Content

    var body: some View {
        if scrolls {
            ScrollView { content }
        } else {
            content
        }
    }
}
