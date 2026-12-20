import AppKit
import LocalfoxKit
import SwiftUI

/// One thing that can be done to a service right now. Row context menus and the
/// Command-K palette both read this list, so neither can offer what the other
/// would refuse.
struct ServiceAction: Identifiable {
    let id: String
    let title: String
    let symbol: String
    var shortcut: String?
    var isDestructive = false
    let perform: @MainActor () -> Void
}

@MainActor
extension AppState {
    /// Grouped as a menu draws them, with a divider between groups.
    func actions(for service: Service) -> [[ServiceAction]] {
        [lifecycleActions(for: service), addressActions(for: service)].filter { !$0.isEmpty }
    }

    private func lifecycleActions(for service: Service) -> [ServiceAction] {
        let status = status(of: service)
        if status.canStart {
            return [ServiceAction(
                id: "start",
                title: String(localized: "Start", comment: "Service action to start a stopped service"),
                symbol: "play.fill"
            ) { Task { await self.start(service) } }]
        }
        guard status.canStop else { return [] }
        var actions = [ServiceAction(
            id: "stop",
            title: String(localized: "Stop", comment: "Service action to stop a running service"),
            symbol: "stop.fill",
            shortcut: "⌘⌫",
            isDestructive: true
        ) {
            Task { await self.stop(service) }
        }]
        if status.isActive, !isAdopted(service) {
            actions.append(ServiceAction(
                id: "restart",
                title: String(localized: "Restart", comment: "Action to restart a service"),
                symbol: "arrow.clockwise"
            ) {
                Task { await self.restart(service) }
            })
        }
        return actions
    }

    private func addressActions(for service: Service) -> [ServiceAction] {
        var actions: [ServiceAction] = []
        if let url = url(for: service) {
            actions.append(ServiceAction(
                id: "open-browser",
                title: String(localized: "Open in Browser", comment: "Service action to open the service URL in the default browser"),
                symbol: "arrow.up.right.square",
                shortcut: "↩"
            ) {
                NSWorkspace.shared.open(url)
            })
        }
        if let url = service.url {
            actions.append(ServiceAction(
                id: "copy-url",
                title: String(localized: "Copy URL", comment: "Service action to copy the service URL"),
                symbol: "doc.on.doc"
            ) { Pasteboard.copy(url.absoluteString) })
        }
        actions += shareActions(for: service)
        if let directory = service.directory {
            actions.append(ServiceAction(
                id: "reveal-finder",
                title: String(localized: "Reveal in Finder", comment: "Service action to show the service folder in Finder"),
                symbol: "folder",
                shortcut: "⌘R"
            ) {
                NSWorkspace.shared.activateFileViewerSelecting([directory])
            })
            actions.append(ServiceAction(
                id: "open-terminal",
                title: String(localized: "Open in Terminal", comment: "Service action to open the service folder in Terminal"),
                symbol: "terminal"
            ) {
                // `open -a` rather than AppleScript, which would need the automation
                // entitlement and a TCC prompt for a one-line action.
                NSWorkspace.shared.open(
                    [directory],
                    withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
                    configuration: NSWorkspace.OpenConfiguration()
                )
            })
        }
        return actions
    }

    private func shareActions(for service: Service) -> [ServiceAction] {
        guard service.kind == .command, !isAdopted(service), status(of: service).isRunning else { return [] }
        if let url = publicURL(for: service) {
            return [
                ServiceAction(
                    id: "copy-public-url",
                    title: String(localized: "Copy Public URL", comment: "Service action to copy the active public tunnel URL"),
                    symbol: "link"
                ) { Pasteboard.copy(url.absoluteString) },
                ServiceAction(
                    id: "stop-sharing",
                    title: String(localized: "Stop Sharing", comment: "Service action to close the active public tunnel"),
                    symbol: "antenna.radiowaves.left.and.right.slash"
                ) {
                    Task { await self.unshare(service) }
                },
            ]
        }
        guard !tunnel(of: service).isTransitioning else { return [] }
        return shareModes(for: service).map { mode in
            let (id, title): (String, String) = switch mode {
            case .quick:
                ("share-quick", String(localized: "Share Publicly…", comment: "Service action to open a Cloudflare quick tunnel"))
            case .named:
                ("share-named", String(localized: "Share with Named Tunnel…", comment: "Service action to open a named Cloudflare tunnel"))
            case .ssh:
                ("share-ssh", String(localized: "Share with SSH Tunnel…", comment: "Service action to open an SSH reverse tunnel"))
            }
            return ServiceAction(id: id, title: title, symbol: "antenna.radiowaves.left.and.right") {
                self.requestShare(service, mode: mode)
            }
        }
    }

    /// Quick, plus the modes this service actually has configured.
    func shareModes(for service: Service) -> [ServiceDetailPane.ShareMode] {
        var modes: [ServiceDetailPane.ShareMode] = [.quick]
        if tunnelTargets.isConfigured(service.id) { modes.append(.named) }
        if tunnelTargets.ssh(for: service.id) != nil { modes.append(.ssh) }
        return modes
    }

    /// An app-modal `NSAlert`, not a SwiftUI dialog. This is asked from the menu
    /// bar popover too, and a dialog attached to that window first dimmed it without
    /// appearing, then appeared with a Share button that took no clicks.
    func requestShare(_ service: Service, mode: ServiceDetailPane.ShareMode) {
        guard status(of: service).isRunning else { return }
        if preferences.warnsBeforeSharing {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = String(
                localized: "Share \(service.name) on the public internet?",
                comment: "Confirmation alert title before opening a public tunnel"
            )
            alert.informativeText = SharingWarning.exposure(mode)
            alert.alertStyle = .warning
            alert.addButton(withTitle: String(
                localized: "Share Publicly",
                comment: "Destructive confirmation button to open a public tunnel"
            )).hasDestructiveAction = true
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        Task {
            switch mode {
            case .quick: await share(service)
            case .named: await shareNamed(service)
            case .ssh: await shareSSH(service)
            }
        }
    }
}

/// The context menu of a service, in the popover and the dashboard table.
struct ServiceMenu: View {
    let service: Service

    @Environment(AppState.self) private var state

    var body: some View {
        ForEach(Array(state.actions(for: service).enumerated()), id: \.offset) { index, group in
            if index > 0 { Divider() }
            ForEach(group) { action in
                Button(action.title, role: action.isDestructive ? .destructive : nil) { action.perform() }
            }
        }
        if service.kind == .command {
            Divider()
            Text(service.command)
        }
    }
}
