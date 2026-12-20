import LocalfoxKit
import SwiftUI

/// The setup wall, which is the whole interface until HTTPS actually works.
struct SetupCard: View {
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
struct DiagnosticsCard: View {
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
