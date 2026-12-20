import AppKit
import LocalfoxKit
import SwiftUI

/// Everything known about one service, including its recent output.
struct ServiceDetailPane: View {
    let service: Service
    let project: Project
    var worktreeLabel: String?
    var scrolls = true

    @Environment(AppState.self) private var state
    @State private var showsQRCode = false

    enum ShareMode: Hashable {
        case quick
        case named
        case ssh

        var title: String {
            switch self {
            case .quick: String(localized: "Quick Tunnel", comment: "Cloudflare quick tunnel sharing mode")
            case .named: String(localized: "Named Tunnel", comment: "Cloudflare named tunnel sharing mode")
            case .ssh: String(localized: "SSH Tunnel", comment: "SSH reverse tunnel sharing mode")
            }
        }

        var warning: String {
            SharingWarning.exposure(self)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            explanation
            HStack(alignment: .top, spacing: 24) {
                FactList(facts: configurationFacts)
                VStack(spacing: 0) {
                    FactList(facts: routingFacts)
                    if tunnel != .off { publicRow }
                }
            }

            if case let .failed(failure) = status {
                DetailCard(title: "Why it failed") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(Self.explain(failure.reason))
                            .font(.lfDetail)
                            .foregroundStyle(Theme.danger)
                            .fixedSize(horizontal: false, vertical: true)
                        // Inline rather than a pointer to the diagnostics panel.
                        // The PATH is the whole answer to this one failure, and
                        // sending the user somewhere else to read it is a step
                        // that buys nothing.
                        if case .commandNotFound = failure.reason,
                           let environment = state.shellEnvironment {
                            CardDivider()
                            PathList(entries: environment.pathEntries)
                        }
                        if !failure.output.isEmpty {
                            LogText(text: failure.output)
                        }
                    }
                }
            }

            if service.kind == .command { logs }
            requestsCard
        }
        // Polls only while this pane is on screen, and restarts when the pane
        // moves to another service. The access log is read over XPC, so a
        // dashboard nobody is looking at must not pay for it.
        .task(id: service.id) {
            while !Task.isCancelled {
                await state.refreshRequests(for: service)
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
    }

    private var status: ServiceStatus { state.status(of: service) }

    private var tunnel: TunnelStatus { state.tunnel(of: service) }

    private var header: some View {
        // The buttons drop under the name when a narrow window cannot hold both.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 11) {
                identity
                Spacer(minLength: 12)
                actions
            }
            VStack(alignment: .leading, spacing: 10) {
                identity
                actions
            }
        }
    }

    private var identity: some View {
        HStack(spacing: 11) {
            ServiceIconView(type: service.framework, isPortRoute: service.kind == .portRoute, size: Theme.Metrics.detailIcon)
            VStack(alignment: .leading, spacing: 2) {
                Text(service.name)
                    .font(.system(size: 18, weight: .semibold))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Image(systemName: "lock")
                        .font(.system(size: 10))
                    Text("https://\(service.domain.value)")
                        .font(.system(size: 12.5))
                        .lineLimit(1)
                        .textSelection(.enabled)
                }
                .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 7) {
            if status.canStart {
                ActionButton(title: "Start", symbol: "play.fill", isPrimary: true) {
                    Task { await state.start(service) }
                }
            }
            if let url = state.url(for: service) {
                ActionButton(title: "Open", symbol: "arrow.up.right.square", isPrimary: true) { NSWorkspace.shared.open(url) }
            }
            if let url = service.url {
                ActionButton(title: "Copy URL", symbol: "doc.on.doc") { Pasteboard.copy(url.absoluteString) }
            }
            if status.canStop, status.isActive, !state.isAdopted(service) {
                ActionButton(title: "Restart", symbol: "arrow.clockwise") {
                    Task { await state.restart(service) }
                }
            }
            share
            if status.canStop {
                ActionButton(title: "Stop", symbol: "stop.fill", tint: Theme.danger) {
                    Task { await state.stop(service) }
                }
            }
        }
        .opacity(status == .stopping ? 0.5 : 1)
    }

    /// Only while running: a tunnel needs the discovered port, and under Auto
    /// that does not exist until the dev server has bound it.
    @ViewBuilder
    private var share: some View {
        if status.isRunning, service.kind == .command, !state.isAdopted(service) {
            let modes = state.shareModes(for: service)
            if tunnel.isLive {
                ActionButton(
                    title: "Stop Sharing",
                    symbol: "antenna.radiowaves.left.and.right.slash",
                    tint: Theme.danger
                ) {
                    Task { await state.unshare(service) }
                }
            } else if modes.count > 1 {
                // A menu only once there is a choice to make. With nothing
                // else configured there is exactly one thing Share can do,
                // and a one-item menu is a button with an extra click.
                ShareMenu(modes: modes, isTransitioning: tunnel.isTransitioning) { state.requestShare(service, mode: $0) }
            } else {
                ActionButton(
                    title: tunnel.isTransitioning ? "Sharing…" : "Share",
                    symbol: "antenna.radiowaves.left.and.right"
                ) {
                    state.requestShare(service, mode: .quick)
                }
                .disabled(tunnel.isTransitioning)
            }
        }
    }

    private var explanation: some View {
        let note = note
        return HStack(spacing: 7) {
            Image(systemName: note.symbol)
            Text(note.text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 12.5))
        .foregroundStyle(note.tint)
    }

    private var note: Note {
        let warning = "exclamationmark.triangle"
        switch status {
        case .failed:
            return Note(
                warning,
                String(localized: "Startup failed. Check the output below for details."),
                Theme.danger
            )
        case let .waiting(port):
            return Note("clock", Self.explainWaiting(port: port), Theme.secondaryText)
        case .running:
            let entry = state.lastResponses.entries[service.id]
            if let entry, entry.statusClass == .serverError {
                return Note(
                    warning,
                    String(localized: "The service is running. The last request returned HTTP \(String(entry.status))."),
                    Theme.danger
                )
            }
            if state.isAdopted(service) {
                return Note(
                    "info.circle",
                    String(localized: "Routing to an existing server. To share it publicly, start the service from Localfox."),
                    Theme.secondaryText
                )
            }
            let summary: String = switch (state.trust.isUsable, entry) {
            case let (true, entry?):
                String(localized: "Local HTTPS is trusted. The last request returned \(ResponseText.short(entry)).")
            case (true, nil):
                String(localized: "Local HTTPS is trusted.")
            case let (false, entry?):
                String(localized: "Local HTTPS is not trusted yet. The last request returned \(ResponseText.short(entry)).")
            case (false, nil):
                String(localized: "Local HTTPS is not trusted yet.")
            }
            return Note("info.circle", summary, Theme.secondaryText)
        case .stopped:
            return Note(
                "info.circle",
                String(localized: "Start this service to make the domain available."),
                Theme.secondaryText
            )
        case .starting, .stillStarting:
            return Note("clock", String(localized: "Waiting for the server to open a port."), Theme.secondaryText)
        case .stopping:
            return Note("clock", String(localized: "Stopping."), Theme.secondaryText)
        }
    }

    private var configurationFacts: [Fact] {
        var facts: [Fact] = []
        switch service.kind {
        case .command:
            facts.append(Fact(id: "framework", label: "Framework", value: service.framework.displayName))
            if let version = state.version(for: service) { facts.append(Fact(id: "version", label: "Version", value: version)) }
            facts.append(Fact(id: "command", label: "Command", value: service.command))
        case .portRoute:
            facts.append(Fact(
                id: "kind",
                label: "Kind",
                value: String(localized: "Port route", comment: "Service kind label in the service inspector")
            ))
        }
        if let directory = service.directory {
            facts.append(Fact(id: "directory", label: "Directory", value: (directory.path as NSString).abbreviatingWithTildeInPath))
        }
        facts.append(Fact(id: "project", label: "Project", value: project.name))
        if let worktreeLabel { facts.append(Fact(id: "worktree", label: "Worktree", value: worktreeLabel)) }
        return facts
    }

    private var routingFacts: [Fact] {
        var facts = [Fact(id: "state", label: "State", value: status.title)]
        if case let .running(pid, port, family) = status {
            facts.append(Fact(id: "target", label: "Target", value: "\(family.loopbackHost):\(port)"))
            facts.append(Fact(id: "pid", label: "Process ID", value: pid.map(String.init) ?? "–"))
        }
        facts.append(Fact(id: "port", label: "Port", value: portDescription))
        if tunnel == .off {
            facts.append(Fact(
                id: "public-link",
                label: "Public link",
                value: String(localized: "Off", comment: "Public link value when no tunnel is active")
            ))
        }
        return facts
    }

    @ViewBuilder
    private var publicRow: some View {
        switch tunnel {
        case .off:
            EmptyView()
        case .starting:
            FactRow(
                label: "Public link",
                value: String(localized: "Opening tunnel…", comment: "Public link status while a tunnel is starting")
            )
        case let .live(url):
            FactRow(label: "Public link", value: url.absoluteString, tint: Theme.publicShare) {
                IconButton(symbol: "doc.on.doc", help: "Copy public URL") { Pasteboard.copy(url.absoluteString) }
                IconButton(symbol: "qrcode", help: "Open the public URL on your phone") { showsQRCode = true }
                    .popover(isPresented: $showsQRCode, arrowEdge: .bottom) { QRCodeView(url: url) }
            }
        case let .failed(message):
            FactRow(label: "Public link", value: message, tint: Theme.danger)
        }
    }

    private var portDescription: String {
        switch service.portMode {
        case .auto:
            if let expected = service.expectedPort {
                return String(
                    localized: "Auto, \(String(expected)) expected",
                    comment: "Port mode description for automatic port discovery with an expected default port"
                )
            }
            return String(localized: "Auto", comment: "Port mode description for automatic port discovery")
        case let .fixed(port):
            return String(
                localized: "Fixed at \(String(port))",
                comment: "Port mode description when pinned to a specific port"
            )
        }
    }

    @ViewBuilder
    private var requestsCard: some View {
        let entries = state.requests(for: service)
        if status != .stopped || !entries.isEmpty || !state.preferences.recordsRequests {
            DetailCard(title: "Requests") {
                if !state.preferences.recordsRequests {
                    HStack {
                        Text("Request logging is off.")
                            .font(.lfDetail)
                            .foregroundStyle(Theme.secondaryText)
                        Spacer()
                        Button("Open Proxy Settings…") { state.presentedSheet = .proxy }
                            .controlSize(.small)
                    }
                } else if entries.isEmpty {
                    Text(status.isRunning ? "Open the service to see requests here." : "No requests yet.")
                        .font(.lfDetail)
                        .foregroundStyle(Theme.secondaryText)
                } else {
                    Scrollable(scrolls: scrolls) {
                        VStack(alignment: .leading, spacing: 0) {
                            // Newest first: the reason to open this panel is always
                            // the request that just happened.
                            ForEach(entries.reversed()) { entry in
                                RequestRow(entry: entry)
                            }
                        }
                    }
                    .frame(maxHeight: scrolls ? 200 : nil)
                }
            }
        }
    }

    @ViewBuilder
    private var logs: some View {
        let text = state.log(for: service)
        if status != .stopped || !text.isEmpty {
            DetailCard(title: "Output") {
                if text.isEmpty {
                    Text("No output yet.")
                        .font(.lfDetail)
                        .foregroundStyle(Theme.secondaryText)
                } else {
                    LogText(text: text, scrolls: scrolls)
                }
            }
        }
    }

    static func explainWaiting(port: Int) -> String {
        // swiftlint:disable:next line_length
        String(localized: "Waiting for a local listener on port \(String(port)). Localfox checks IPv4 and IPv6 loopback every 2 seconds and routes the domain when the port opens.", comment: "Status note for a port route waiting for its local port to open")
    }

    /// Says what went wrong in words the user can act on. An exit code alone is
    /// not something anybody can do anything about.
    static func explain(_ reason: ServiceStatus.Failure.Reason) -> String {
        switch reason {
        case let .exited(code):
            String(
                localized: "The command exited with status \(String(code)).",
                comment: "Failure explanation when a dev server process exits with a status code"
            )
        case let .signalled(signal):
            String(
                localized: "The command was stopped by signal \(String(signal)).",
                comment: "Failure explanation when a dev server process is terminated by a signal"
            )
        case let .commandNotFound(command):
            // swiftlint:disable:next line_length
            String(localized: "\(command) was not found on the PATH Localfox recovered from your login shell.", comment: "Failure explanation when a service command is not found on PATH")
        case .noPortDiscovered:
            // swiftlint:disable:next line_length
            String(localized: "The command never opened a port Localfox could find, so Localfox stopped it. Another process may already hold the port, or this server listens on one you need to set by hand.", comment: "Failure explanation when port discovery finds no listening port")
        case let .spawnFailed(code):
            String(
                localized: "The command could not be started (errno \(String(code))).",
                comment: "Failure explanation when posix_spawn fails for a service"
            )
        }
    }
}

/// Share, with every configured tunnel kind behind it.
private struct ShareMenu: View {
    let modes: [ServiceDetailPane.ShareMode]
    let isTransitioning: Bool
    let onSelect: (ServiceDetailPane.ShareMode) -> Void

    var body: some View {
        Menu {
            ForEach(modes, id: \.self) { mode in
                Button(mode.title) { onSelect(mode) }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 11, weight: .medium))
                Text(isTransitioning ? "Sharing…" : "Share")
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(Theme.primaryText)
            .actionChrome()
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(isTransitioning)
    }
}

/// The one line under the header that says how the service is doing.
private struct Note {
    let symbol: String
    let text: String
    let tint: Color

    init(_ symbol: String, _ text: String, _ tint: Color) {
        (self.symbol, self.text, self.tint) = (symbol, text, tint)
    }
}

private struct Fact: Identifiable {
    let id: String
    let label: LocalizedStringKey
    let value: String
}

/// Label and value rows divided by hairlines.
private struct FactList: View {
    let facts: [Fact]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(facts) { fact in
                FactRow(label: fact.label, value: fact.value)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct FactRow<Accessory: View>: View {
    let label: LocalizedStringKey
    let value: String
    var tint: Color = Theme.primaryText
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 8) {
                Text(label).foregroundStyle(Theme.secondaryText)
                Spacer(minLength: 8)
                Text(value)
                    .monospacedDigit()
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(value)
                accessory()
            }
            .font(.system(size: 12.5))
            .frame(height: 26)
        }
    }
}

extension FactRow where Accessory == EmptyView {
    init(label: LocalizedStringKey, value: String, tint: Color = Theme.primaryText) {
        self.init(label: label, value: value, tint: tint) { EmptyView() }
    }
}

/// One handled request, as the access log recorded it.
private struct RequestRow: View {
    let entry: AccessLogEntry

    var body: some View {
        HStack(spacing: 8) {
            Text(entry.method)
                .font(.mono(10, .medium))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 46, alignment: .leading)
            Text(entry.uri)
                .font(.lfSubtitle)
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            Text("\(entry.milliseconds) ms")
                .font(.mono(10))
                .foregroundStyle(Theme.tertiaryText)
            Text(Self.size(entry.size))
                .font(.mono(10))
                .foregroundStyle(Theme.tertiaryText)
                .frame(width: 58, alignment: .trailing)
            TintedBadge(text: String(entry.status), tint: entry.statusClass.tint)
        }
        .padding(.vertical, 3)
    }

    private static func size(_ bytes: Int) -> String {
        bytes < 1_024
            ? String(localized: "\(bytes) B", comment: "Response body size in bytes")
            : String(localized: "\(bytes / 1_024) kB", comment: "Response body size in kilobytes")
    }
}

/// Monospaced, selectable output on the darkest surface.
private struct LogText: View {
    let text: String
    var scrolls = true

    var body: some View {
        Scrollable(scrolls: scrolls) {
            Text(text)
                .font(.lfSubtitle)
                .foregroundStyle(Theme.secondaryText)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(8)
        }
        .frame(maxHeight: scrolls ? 260 : nil)
        .background(
            RoundedRectangle(cornerRadius: Theme.Metrics.controlRadius, style: .continuous).fill(Theme.background)
        )
    }
}
