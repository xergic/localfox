import LocalfoxKit
import SwiftUI

/// A service in the popover.
struct ServiceRow: View {
    let service: Service
    var forcesHover = false
    var isKeyboardSelected = false

    @Environment(AppState.self) private var state
    @State private var isHovering = false
    /// Holds the actions on screen while the QR popover is open, because the
    /// pointer leaves the row to reach it and the button would vanish under it.
    @State private var showsQRCode = false

    private var isSelected: Bool { isKeyboardSelected }
    private var showsActions: Bool { isHovering || forcesHover || showsQRCode }

    var body: some View {
        HStack(spacing: 10) {
            ServiceIconView(
                type: service.framework,
                isPortRoute: service.kind == .portRoute,
                size: Theme.Metrics.rowIcon(compact: isCompact)
            )
            Group {
                // A line that does not fit falls back to two for this row alone.
                // `fixedSize` keeps the one line from being chosen and then
                // squeezed, which would truncate the domain this row exists to show.
                if isCompact {
                    ViewThatFits(in: .horizontal) {
                        oneLine.fixedSize(horizontal: true, vertical: false)
                        twoLines
                    }
                } else {
                    twoLines
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 0)

            trailingSlot
        }
        .padding(.horizontal, Theme.Metrics.listRowPaddingH)
        .padding(.vertical, Theme.Metrics.rowPaddingV(compact: isCompact) - 2)
        .frame(minHeight: isCompact ? 30 : 42)
        .background(rowFill, in: .row)
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovering = hovering }
        }
        .contextMenu {
            Button("Show in Dashboard") {
                state.selectedServiceID = service.id
                state.dashboardScope = .all
                state.dashboardRevealRequest += 1
                WindowPresenter.showDashboard()
            }
            ServiceMenu(service: service)
        }
        .opacity(status == .stopping ? 0.5 : 1)
    }

    private var isCompact: Bool { state.preferences.compactRows }

    private var primary: Color { isSelected ? Theme.onAccent : Theme.primaryText }
    private var secondary: Color { isSelected ? Theme.onAccent.opacity(0.85) : Theme.secondaryText }

    private var twoLines: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Beside the name, not the domain. A service name is a word, and
            // beside the domain the badge truncated the one fact the row shows.
            // A public tunnel the user has forgotten is the failure that
            // matters here, so it is marked at rest and not behind hover.
            // A name too long to sit beside the badge drops the badge to a
            // line of its own rather than truncating the name.
            if service.kind == .command, tunnel != .off {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { nameText; ShareBadge(tunnel: tunnel, isSelected: isSelected) }
                    VStack(alignment: .leading, spacing: 2) { nameText; ShareBadge(tunnel: tunnel, isSelected: isSelected) }
                }
            } else {
                nameText
            }
            domainText
        }
    }

    private var oneLine: some View {
        HStack(spacing: 6) {
            nameText
            domainText
            if tunnel != .off { ShareBadge(tunnel: tunnel, isSelected: isSelected) }
        }
    }

    private var domainText: some View {
        Text(service.domain.value)
            .font(.system(size: 11.5))
            .foregroundStyle(secondary)
            .lineLimit(1)
            // Tail, not middle. The subdomain is what distinguishes
            // api.wishfox.localhost from admin.wishfox.localhost, and
            // middle truncation ate exactly that: "wishfo…calhost".
            .truncationMode(.tail)
            .help(service.domain.value)
    }

    /// On hover the actions take the status's place, so they never cover the
    /// name or the domain. Both are always laid out in one slot as wide as the
    /// wider of them, so the text beside it never re-truncates as the pointer
    /// moves across rows.
    private var trailingSlot: some View {
        ZStack(alignment: .trailing) {
            RowStatus(service: service, isSelected: isSelected)
                .opacity(showsActions ? 0 : 1)
            actions
                .opacity(showsActions ? 1 : 0)
                .allowsHitTesting(showsActions)
        }
    }

    private var actions: some View {
        HStack(spacing: 1) {
            if status.canStop {
                IconButton(symbol: "stop.fill", tint: tint(Theme.danger), help: "Stop") {
                    Task { await state.stop(service) }
                }
                if status.isActive, !state.isAdopted(service) {
                    IconButton(symbol: "arrow.clockwise", tint: tint(Theme.secondaryText), help: "Restart") {
                        Task { await state.restart(service) }
                    }
                }
            } else if status.canStart {
                IconButton(symbol: "play.fill", tint: tint(Theme.success), help: "Start") {
                    Task { await state.start(service) }
                }
            }
            if let url = state.url(for: service) {
                IconButton(symbol: "arrow.up.right.square", tint: tint(Theme.secondaryText), help: "Open in browser") {
                    NSWorkspace.shared.open(url)
                }
            }
            if let url = service.url {
                IconButton(symbol: "doc.on.doc", tint: tint(Theme.secondaryText), help: "Copy URL") {
                    Pasteboard.copy(url.absoluteString)
                }
            }
            if let shared = state.publicURL(for: service) {
                IconButton(symbol: "qrcode", tint: tint(Theme.secondaryText), help: "Open the public URL on your phone") {
                    showsQRCode = true
                }
                .popover(isPresented: $showsQRCode, arrowEdge: .bottom) { QRCodeView(url: shared) }
            }
            if let directory = service.directory {
                IconButton(symbol: "folder", tint: tint(Theme.secondaryText), help: "Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([directory])
                }
            }
        }
    }

    private func tint(_ color: Color) -> Color {
        isSelected ? Theme.onAccent : color
    }

    private var rowFill: Color {
        if isSelected { return Theme.selectedRow }
        return showsActions ? Theme.cardHover : .clear
    }

    private var status: ServiceStatus { state.status(of: service) }

    private var tunnel: TunnelStatus { state.tunnel(of: service) }

    @ViewBuilder
    private var nameText: some View {
        let name = Text(service.name)
            .font(.lfName)
            .foregroundStyle(primary)
            .lineLimit(1)

        if let version = state.version(for: service) {
            let versionText = Text("@ " + version)
                .font(.lfVersion)
                .foregroundStyle(secondary)
                .lineLimit(1)

            // A long name can leave less than a single glyph for the version.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) {
                    name
                    versionText
                }
                VStack(alignment: .leading, spacing: 2) {
                    name
                    versionText
                }
            }
        } else {
            name
        }
    }
}

/// Port and state at the right edge of a popover row. A leaf, so a new last
/// response redraws this and not every row around it.
private struct RowStatus: View {
    let service: Service
    let isSelected: Bool

    @Environment(AppState.self) private var state

    var body: some View {
        let status = state.status(of: service)
        Group {
            if let port = status.port {
                let entry = state.lastResponses.entries[service.id]
                let failing = entry.map { $0.status >= 400 } ?? false
                VStack(alignment: .trailing, spacing: 1) {
                    HStack(spacing: 5) {
                        if !failing { StateDot(color: isSelected ? Theme.onAccent : Theme.success) }
                        // A port is an identifier, not a quantity. Locale grouping
                        // renders 3111 as "3 111".
                        Text(String(port))
                            .font(.lfPort)
                            .foregroundStyle(isSelected ? Theme.onAccent : Theme.primaryText)
                    }
                    if let entry, failing {
                        Text("HTTP \(String(entry.status))")
                            .font(.lfCaption.weight(.medium))
                            .foregroundStyle(isSelected ? Theme.onAccent : entry.statusClass.tint)
                    }
                }
                .help(entry.map(ResponseText.detail) ?? String(
                    localized: "Running on port \(String(port))",
                    comment: "Tooltip on a running service port when no request has been recorded yet"
                ))
            } else {
                HStack(spacing: 4) {
                    if let symbol = status.symbol {
                        Image(systemName: symbol).font(.system(size: 9, weight: .semibold))
                    }
                    Text(status.label).font(.lfCaption.weight(.medium))
                }
                .foregroundStyle(isSelected ? Theme.onAccent : status.tint)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }
}

struct StateDot: View {
    let color: Color

    var body: some View {
        Circle().fill(color).frame(width: 6, height: 6)
    }
}

/// A public tunnel, marked beside the service it exposes.
struct ShareBadge: View {
    let tunnel: TunnelStatus
    var isSelected = false
    var showsWord = true

    var body: some View {
        if let label {
            HStack(spacing: 3) {
                Image(systemName: "link")
                if showsWord { Text(label) }
            }
            .font(.lfCaption.weight(.medium))
            .foregroundStyle(isSelected ? Theme.onAccent : tint)
            .lineLimit(1)
            .fixedSize()
            .help(help)
            .accessibilityLabel(label)
        }
    }

    private var label: String? {
        switch tunnel {
        case .off: nil
        case .starting:
            String(
                localized: "share.badge.sharing",
                defaultValue: "Sharing",
                comment: "Badge label on a service row while a public tunnel is opening (in-progress state)"
            )
        case .live: String(localized: "Shared", comment: "Badge label when a public tunnel is active")
        case .failed: String(localized: "Share failed", comment: "Badge label when opening a public tunnel failed")
        }
    }

    /// One tint for a live share and a failed one would show a healthy-looking
    /// badge on a share that never opened.
    private var tint: Color {
        switch tunnel {
        case .live: Theme.publicShare
        case .failed: Theme.danger
        case .starting, .off: Theme.secondaryText
        }
    }

    private var help: String {
        switch tunnel {
        case .off:
            String(localized: "Not shared", comment: "Tooltip when a service has no active public tunnel")
        case .starting:
            String(localized: "Opening a public tunnel…", comment: "Tooltip while opening a public tunnel")
        case let .live(url):
            String(localized: "Shared publicly at \(url.absoluteString)", comment: "Tooltip showing the active public tunnel URL")
        case let .failed(message):
            String(localized: "Sharing failed. \(message)", comment: "Tooltip when opening a public tunnel failed")
        }
    }
}
