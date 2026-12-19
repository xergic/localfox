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
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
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

/// Deliberately free of `NavigationSplitView`, `List`, `.toolbar` and
/// `.searchable`, all of which need a hosting window and render blank under
/// `ImageRenderer`, which is how the design is reviewed.
struct DashboardContent: View {
    @Environment(AppState.self) private var state

    var scrolls = true
    @State private var query = ""
    @State private var isAddingProject = false
    @State private var isAddingRoute = false

    var body: some View {
        @Bindable var state = state

        VStack(spacing: 0) {
            topBar
            Divider().overlay(Theme.separator)
            HStack(spacing: 0) {
                sidebar
                    .frame(width: Theme.Metrics.sidebarWidth)
                    .background(Theme.sidebarBackground)
                Divider().overlay(Theme.separator)
                detail
            }
        }
        .task(id: state.versionDirectories) { await state.refreshVersions() }
        .sheet(isPresented: $isAddingProject) {
            AddProjectSheet().environment(state).allowsAppTermination()
        }
        .sheet(isPresented: $isAddingRoute) {
            AddRouteSheet().environment(state).allowsAppTermination()
        }
        .sheet(item: $state.presentedPreferences, onDismiss: state.sheetDidDismiss) { category in
            PreferencesSheet(category: category).environment(state).allowsAppTermination()
        }
        // The helper is approved in System Settings, outside this process, so
        // returning to Localfox is the only signal that anything changed.
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didBecomeActiveNotification
        )) { _ in
            Task {
                await state.refreshSetup()
                await state.refreshWorktrees()
            }
        }
    }

    private var topBar: some View {
        AppHeader {
            ServiceSummary()
        } trailing: {
            IconButton(
                symbol: "plus",
                help: "Add a project or route a port",
                symbolSize: Theme.Metrics.headerSymbolSize,
                frameSize: Theme.Metrics.headerButtonSize,
                filled: true
            ) {
                popUpMenu([
                    ("Add Project…", { isAddingProject = true }),
                    ("Route a Port…", { isAddingRoute = true }),
                ])
            }

            IconButton(
                symbol: "slider.horizontal.3",
                help: "Preferences",
                symbolSize: Theme.Metrics.headerSymbolSize,
                frameSize: Theme.Metrics.headerButtonSize,
                filled: true
            ) { state.presentedPreferences = .general }
        }
        .padding(.horizontal, Theme.Metrics.barPaddingH)
        .frame(height: 52)
        .background(Theme.toolbarBackground)
    }

    private var sidebar: some View {
        @Bindable var state = state
        return VStack(spacing: 0) {
            if state.projects.isEmpty {
                VStack(spacing: 10) {
                    EmptyStateView(
                        symbol: "folder.badge.plus",
                        message: "No projects yet",
                        hint: "Add a project directory to get started"
                    )
                    ActionButton(title: "Add Project", symbol: "plus", isPrimary: true) {
                        isAddingProject = true
                    }
                    ActionButton(title: "Route a Port", symbol: "arrow.left.arrow.right") {
                        isAddingRoute = true
                    }
                }
            } else {
                SearchField(text: $query, prompt: "Search services, domains, ports", isLive: scrolls)
                    .padding(.horizontal, Theme.Metrics.contentInset)
                    .padding(.top, 12)
                    .padding(.bottom, 6)
                let sections = state.sections(matching: query)
                if sections.isEmpty {
                    EmptyStateView(symbol: "magnifyingglass", message: "No services match “\(query)”", hint: nil)
                } else {
                    Scrollable(scrolls: scrolls) {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(sections, id: \.project.id) { section in
                                ProjectSection(
                                    project: section.project,
                                    worktrees: section.worktrees,
                                    selection: $state.selectedServiceID,
                                    showsHoverActions: false,
                                    showsRemove: true,
                                    showsEdit: true,
                                    opensWorktrees: !query.isEmpty
                                )
                            }
                        }
                        .padding(.horizontal, Theme.Metrics.listInset)
                        .padding(.vertical, 6)
                    }
                }
            }
            Spacer(minLength: 0)
            UpdateBanner()
            Divider().overlay(Theme.separator)
            HStack {
                Text("\(state.projects.count) project\(state.projects.count == 1 ? "" : "s")")
                    .font(.lfDetail)
                    .foregroundStyle(Theme.tertiaryText)
                Spacer()
                Button {
                    state.presentedPreferences = .agents
                } label: {
                    Label("Agent integrations", systemImage: "terminal")
                        .font(.lfCaption.weight(.medium))
                        .foregroundStyle(Theme.accentText)
                }
                .buttonStyle(AppControlStyle())
                .help("Set up the CLI, agent skills and MCP connections")
            }
            .padding(.horizontal, Theme.Metrics.barPaddingH)
            .padding(.vertical, Theme.Metrics.barPaddingV)
            .background(Theme.toolbarBackground)
        }
    }

    @ViewBuilder
    private var detail: some View {
        Scrollable(scrolls: scrolls) {
            VStack(alignment: .leading, spacing: 18) {
                if let error = state.lastError {
                    ErrorBanner(message: error) { state.clearError() }
                }
                if let (project, service) = selected {
                    ActionButton(title: "Local HTTPS", symbol: "chevron.left") { state.selectedServiceID = nil }
                    ServiceDetailPane(
                        service: service,
                        project: project,
                        worktreeLabel: state.worktrees.checkout(containing: service.id)?.label,
                        scrolls: scrolls
                    )
                } else {
                    SetupCard()
                    DiagnosticsCard()
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(Theme.Metrics.detailPadding)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var selected: (project: Project, service: Service)? {
        guard let selection = state.selectedServiceID, let service = state.service(id: selection),
              let project = state.project(owning: selection) else { return nil }
        return (project, service)
    }
}

/// The setup wall, which is the whole interface until HTTPS actually works.
private struct SetupCard: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let blocker = HelperIdentity.registrationBlocker()
        DetailCard(title: "Local HTTPS") {
            VStack(alignment: .leading, spacing: 10) {
                LabeledRow(label: "Helper", value: helperText, valueFont: .lfDetail, tint: helperTint)
                CardDivider()
                LabeledRow(label: "Certificate", value: trustText, valueFont: .lfDetail, tint: trustTint)

                if state.needsSetup {
                    Text(explanation)
                        .font(.lfDetail)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                    if let blocker {
                        CardDivider()
                        Label(blocker.message, systemImage: "exclamationmark.triangle")
                            .font(.lfDetail)
                            .foregroundStyle(Theme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                actions(registrationBlocked: blocker != nil).disabled(state.isChangingCertificate)
                if let fingerprint = state.trust.identity?.fingerprint {
                    CardDivider()
                    LabeledRow(label: "Fingerprint", value: Self.grouped(fingerprint))
                }
            }
        }
    }

    /// One action per state, matching the remedy the state machine reports.
    @ViewBuilder
    private func actions(registrationBlocked: Bool) -> some View {
        HStack(spacing: 8) {
            switch state.helper {
            case .notRegistered:
                ActionButton(title: "Install Helper", symbol: "arrow.down.circle", isPrimary: true) {
                    Task { await state.installHelper() }
                }
                .disabled(registrationBlocked)
            case .requiresApproval:
                ActionButton(title: "Approve in System Settings", symbol: "gearshape", isPrimary: true) {
                    state.openHelperApproval()
                }
            case .enabledButUnreachable, .versionMismatch:
                ActionButton(title: "Reinstall Helper", symbol: "arrow.clockwise", isPrimary: true) {
                    Task { await state.reinstallHelper() }
                }
                .disabled(registrationBlocked)
            case .ready where !state.helper.isProxyRunning && state.trust.remedy != .regenerate:
                retrySetup
            case .ready:
                switch state.trust.remedy {
                case .install:
                    ActionButton(title: "Trust Certificate", symbol: "checkmark.seal", isPrimary: true) {
                        Task { await state.installCertificate() }
                    }
                case .reinstall, .repair, .regenerate:
                    ActionButton(title: "Repair Certificate", symbol: "wrench", isPrimary: true) {
                        Task { await state.installCertificate() }
                    }
                case .startProxy:
                    retrySetup
                case .none:
                    EmptyView()
                }
            }

            if state.trust.removalFingerprint != nil {
                ActionButton(title: "Remove", tint: Theme.danger) {
                    Task { await state.removeCertificate() }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 4)
    }

    private var retrySetup: some View {
        ActionButton(title: "Retry HTTPS Setup", symbol: "arrow.clockwise", isPrimary: true) {
            state.clearError()
            Task { await state.refreshSetup(syncExistingRoutes: true) }
        }
    }

    /// Grouped in fours, because a user comparing this against Keychain Access
    /// is reading it a character at a time.
    static func grouped(_ fingerprint: String) -> String {
        stride(from: 0, to: fingerprint.count, by: 4).map {
            let start = fingerprint.index(fingerprint.startIndex, offsetBy: $0)
            let end = fingerprint.index(start, offsetBy: 4, limitedBy: fingerprint.endIndex)
                ?? fingerprint.endIndex
            return String(fingerprint[start..<end]).uppercased()
        }.joined(separator: " ")
    }

    private var helperText: String {
        switch state.helper {
        case .notRegistered: "Not installed"
        case .requiresApproval: "Waiting for approval"
        case .enabledButUnreachable: "Not responding"
        case let .versionMismatch(expected, found): "Version \(found), expected \(expected)"
        case let .ready(version, running): "Ready \(version)\(running ? ", proxy up" : "")"
        }
    }

    private var helperTint: Color {
        state.helper.canServe ? Theme.success : Theme.warning
    }

    private var trustText: String {
        switch state.trust {
        case .notGenerated: "Not created yet"
        case .notInstalled: "Not installed"
        case .installedNotTrusted: "Installed but not trusted"
        case .stale: "An older certificate is installed"
        case .expired: "Expired"
        case .trusted: "Trusted"
        }
    }

    private var trustTint: Color {
        state.trust.isUsable ? Theme.success : Theme.warning
    }

    /// Localfox has no unprivileged fallback, so this explains the wall rather
    /// than quietly serving on another port.
    private var explanation: String {
        if !state.helper.canServe {
            return """
            Localfox serves on ports 80 and 443, which macOS reserves for root. \
            Its helper runs as a background service you approve once in System \
            Settings under Login Items & Extensions.
            """
        }
        if !state.helper.isProxyRunning {
            return "The helper is ready. Retry HTTPS setup to start the proxy on ports 80 and 443."
        }
        return """
        Localfox issues certificates from its own local authority. Trusting it \
        once is what makes https:// work without a browser warning.
        """
    }
}

/// Collapsed by default. The PATH answers exactly one question, "why was my
/// command not found", and the failure that raises it now prints the PATH itself,
/// so this is the second place to look rather than the first thing the window shows.
private struct DiagnosticsCard: View {
    @Environment(AppState.self) private var state
    @State private var isExpanded = false

    var body: some View {
        DetailCard(title: "Diagnostics", isExpanded: $isExpanded) {
            if let environment = state.shellEnvironment {
                VStack(alignment: .leading, spacing: 8) {
                    LabeledRow(label: "Shell", value: environment.shell)
                    CardDivider()
                    PathList(entries: environment.pathEntries)
                }
            } else {
                Text("Reading your login shell…")
                    .font(.lfDetail)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }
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
