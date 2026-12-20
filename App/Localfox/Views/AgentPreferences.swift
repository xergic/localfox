import LocalfoxKit
import SwiftUI

struct AgentPreferences: View {
    private typealias Item = AgentSetup.Item
    private let setup = AgentSetup(name: "localfox", bundle: Bundle.main.bundleURL)
    @State private var states: [Item: AgentSetup.State] = [:]
    @State private var pending: Item?
    @State private var busy = false
    @State private var message = String(
        localized: "Restart the client after changing its configuration.",
        comment: "Default footer note in Agent integrations preferences"
    )
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PreferencesSection(title: "Command line and skills") {
                row(.cli, "localfox", "terminal")
                PreferenceDivider()
                row(.agentsSkill, String(localized: "Codex skill", comment: "Agent integration row title"), "book.closed")
                PreferenceDivider()
                row(.claudeSkill, String(localized: "Claude Code skill", comment: "Agent integration row title"), "book.closed")
                PreferenceDivider()
                row(.cursorSkill, String(localized: "Cursor skill", comment: "Agent integration row title"), "book.closed")
            }
            PreferencesSection(title: "Model Context Protocol") {
                row(.codex, "Codex", "point.3.connected.trianglepath.dotted")
                PreferenceDivider()
                row(.claude, "Claude Code", "point.3.connected.trianglepath.dotted")
                PreferenceDivider()
                row(.cursor, "Cursor", "point.3.connected.trianglepath.dotted")
            }
            HStack(spacing: 10) {
                Text(busy
                     ? String(localized: "Checking integrations…", comment: "Status message while inspecting CLI and MCP integrations")
                     : message)
                    .font(.lfCaption)
                    .foregroundStyle(failed ? Color.red : Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                Spacer(minLength: 4)
                Button("Refresh") { perform() }
                Button("Test MCP") { perform(test: true) }
            }
        }
        .controlSize(.small)
        .disabled(busy)
        .onAppear { if SnapshotRenderer.request == nil { perform() } }
        .confirmationDialog("Agent integrations", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), titleVisibility: .visible, presenting: pending) { item in
            if states[item] == .missing {
                Button("Connect read-only") { perform(item) }
                Button("Allow management") { perform(item, manage: true) }
            } else {
                Button("Remove", role: .destructive) { perform(item) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            if states[item] == .missing {
                // swiftlint:disable:next line_length
                Text("Read-only includes recorded requests. Management also lets the client start, route and stop services. This updates your user configuration at \(setup.location(item)).")
            } else {
                Text(item.isServer ? "Remove the localfox server from \(setup.location(item))? Restart this client to disconnect."
                     : "Remove the link at \(setup.location(item))?")
            }
        }
    }

    private func row(_ item: Item, _ title: String, _ symbol: String) -> some View {
        let state = states[item] ?? .missing
        return HStack(spacing: 9) {
            Image(systemName: symbol).frame(width: 16).foregroundStyle(Theme.secondaryText)
            Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.primaryText)
            Spacer(minLength: 6)
            Text(label(state, item)).font(.lfCaption).foregroundStyle(Theme.secondaryText)
                .lineLimit(1).truncationMode(.middle).help(setup.location(item))
            switch state {
            case .conflict, .unavailable:
                Button("Details") {
                    message = detail(state, item)
                    failed = true
                }
            default:
                Button(state == .missing ? (item.isServer ? "Connect…" : "Install") : "Remove…") {
                    if !item.isServer && state == .missing { perform(item) } else { pending = item }
                }
            }
        }
        .padding(.horizontal, Theme.Metrics.rowPaddingH)
        .frame(height: 37)
    }

    private func label(_ state: AgentSetup.State, _ item: Item) -> String {
        switch state {
        case .missing:
            if item.isServer {
                String(localized: "Not connected", comment: "Status of an unconfigured MCP integration")
            } else {
                setup.location(item)
            }
        case .linked: String(localized: "Installed", comment: "Status of a linked CLI or agent skill")
        case .readOnly: String(localized: "Read-only", comment: "Status of a read-only MCP integration")
        case .management: String(localized: "Management", comment: "Status of a management-enabled MCP integration")
        case .conflict: String(localized: "Already in use", comment: "Status when a conflicting CLI, skill, or MCP entry exists")
        case .unavailable: String(localized: "Unavailable", comment: "Status when an agent integration cannot be inspected")
        }
    }

    private func detail(_ state: AgentSetup.State, _ item: Item) -> String {
        if case .unavailable(let reason) = state { return reason }
        return String(
            localized: "Another entry exists at \(setup.location(item)). Check it manually.",
            comment: "Error detail when a conflicting CLI, skill, or MCP configuration exists"
        )
    }

    private func perform(_ item: Item? = nil, manage: Bool = false, test: Bool = false) {
        guard !busy else { return }
        busy = true
        let expected = item.flatMap { states[$0] }
        let checkManagement = states.values.contains(.management)
        Task { [setup] in
            let result = await Task.detached {
                var errorMessage: String?
                do {
                    if let item, let expected {
                        try setup.update(item, from: expected, manage: manage)
                    } else if test {
                        try setup.test(manage: false)
                        if checkManagement { try setup.test(manage: true) }
                    }
                } catch { errorMessage = error.localizedDescription }
                return (Dictionary(uniqueKeysWithValues: Item.allCases.map { ($0, setup.status($0)) }), errorMessage)
            }.value
            states = result.0
            busy = false
            failed = result.1 != nil
            if let error = result.1 {
                message = error
            } else if test {
                message = String(
                    localized: "MCP connected and returned the expected tools.",
                    comment: "Success message after testing the MCP server"
                )
            } else if item == .cli && expected == .missing {
                message = String(
                    localized: "Add ~/.local/bin to your PATH if needed.",
                    comment: "Hint shown after installing the localfox CLI symlink"
                )
            } else {
                message = String(
                    localized: "Restart the client after changing its configuration.",
                    comment: "Default footer note in Agent integrations preferences"
                )
            }
        }
    }
}
