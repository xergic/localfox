import KeyboardShortcuts
import SwiftUI

struct PreferencesSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var launchAtLogin = LaunchAtLogin()
    @State private var category: PreferencesCategory
    @State private var contentHeight: CGFloat = 460

    /// Snapshots expand all sections so controls below the fold are visible.
    var scrolls = true

    init(category: PreferencesCategory = .general, scrolls: Bool = true) {
        _category = State(initialValue: category)
        self.scrolls = scrolls
    }

    var body: some View {
        VStack(spacing: 0) {
            PreferencesToolbar(selection: $category)
            Divider()
            settings
            Divider()
            footer
        }
        .frame(width: 590)
        .background(Theme.toolbarBackground)
        .themedSurface(state.appearance.colorScheme)
        .background {
            Button("Close Settings") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    private var settings: some View {
        MeasuredScrollView(height: $contentHeight, maximum: 460, scrolls: scrolls) {
            sections
        }
        .background(Theme.card)
        .id(category)
    }

    private var sections: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch category {
            case .general: generalSection
            case .appearance: appearanceSection
            case .proxy: proxySection
            case .sharing: sharingSection
            case .agents: AgentPreferences()
            }
        }
        .padding(20)
    }

    private var proxySection: some View {
        PreferencesSection(title: "Request logging") {
            PreferenceRow(
                title: "Record requests",
                subtitle: "Method, URL, status and duration. Headers and cookies are never recorded"
            ) {
                PreferenceSwitch(isOn: Binding(
                    get: { state.preferences.recordsRequests },
                    // The proxy only learns about this through a route sync,
                    // so the write and the sync are one action.
                    set: { enabled in
                        state.preferences.recordsRequests = enabled
                        Task { await state.syncProxy() }
                    }
                ))
            }
        }
    }

    private var sharingSection: some View {
        PreferencesSection(title: "Public tunnels") {
            @Bindable var preferences = state.preferences
            VStack(alignment: .leading, spacing: 0) {
                PreferenceRow(
                    title: "Rewrite the Host header",
                    subtitle: "Helps Vite and Next.js. Turn off for Django host checks or OAuth."
                ) {
                    PreferenceSwitch(isOn: $preferences.rewritesHostHeader)
                }
                PreferenceDivider()
                PreferenceRow(
                    title: "Warn before sharing",
                    subtitle: "Ask what a public tunnel exposes each time one is opened"
                ) {
                    PreferenceSwitch(isOn: $preferences.warnsBeforeSharing)
                }
            }
        }
    }

    @ViewBuilder
    private var appearanceSection: some View {
        @Bindable var appearance = state.appearance
        PreferencesSection(title: "Appearance") {
            PreferenceRow(
                title: "Theme",
                subtitle: "System follows your Mac’s appearance"
            ) {
                SegmentedControl(
                    selection: $appearance.preference,
                    options: AppAppearance.allCases.map { ($0, $0.displayName) }
                )
            }
        }
        PreferencesSection(title: "Service list") {
            @Bindable var preferences = state.preferences
            VStack(alignment: .leading, spacing: 0) {
                PreferenceRow(
                    title: "Compact rows",
                    subtitle: "Fit more services in the menu bar popover"
                ) {
                    PreferenceSwitch(isOn: $preferences.compactRows)
                }
                PreferenceDivider()
                PreferenceRow(
                    title: "Show versions",
                    subtitle: "Show project versions in the menu and dashboard"
                ) {
                    PreferenceSwitch(isOn: $preferences.showsVersions)
                }
            }
        }
    }

    private var generalSection: some View {
        PreferencesSection(title: "Startup and behavior") {
            VStack(alignment: .leading, spacing: 0) {
                PreferenceRow(
                    title: "Launch at login",
                    subtitle: "Open Localfox in the menu bar when you sign in"
                ) {
                    PreferenceSwitch(isOn: Binding(
                        get: { launchAtLogin.isEnabled },
                        set: { launchAtLogin.set($0) }
                    ))
                }
                if let error = launchAtLogin.lastError {
                    Text(error)
                        .font(.lfCaption)
                        .foregroundStyle(Theme.danger)
                        .padding(.horizontal, Theme.Metrics.rowPaddingH)
                        .padding(.bottom, 12)
                }
                if Updater.shared.isAvailable {
                    PreferenceDivider()
                    updateRows
                }
                PreferenceDivider()
                PreferenceRow(
                    title: "Menu bar shortcut",
                    subtitle: "Show or hide the menu from any app"
                ) {
                    KeyboardShortcuts.Recorder(for: .togglePopover).frame(width: 140)
                }
                PreferenceDivider()
                PreferenceRow(
                    title: "Service notifications",
                    subtitle: "Notify when a service is ready or stops unexpectedly"
                ) {
                    PreferenceSwitch(isOn: Binding(
                        get: { state.preferences.notifiesCrashes },
                        set: { state.preferences.notifiesCrashes = $0 }
                    ))
                }
                PreferenceDivider()
                PreferenceRow(
                    title: "Share anonymous usage data",
                    subtitle: "Never includes domains, paths or ports"
                ) {
                    PreferenceSwitch(isOn: Binding(
                        get: { state.preferences.sharesUsageData },
                        set: { enabled in
                            state.preferences.sharesUsageData = enabled
                            Telemetry.setEnabled(enabled)
                        }
                    ))
                }
            }
        }
    }

    @ViewBuilder private var updateRows: some View {
        @Bindable var updater = Updater.shared
        PreferenceRow(
            title: "Check for updates automatically",
            subtitle: "Look for a new version once a day"
        ) {
            PreferenceSwitch(isOn: $updater.automaticallyChecks)
        }
        PreferenceDivider()
        PreferenceRow(title: "Check for updates") {
            Button("Check Now") { state.checkForUpdates() }
                .disabled(!updater.canCheckForUpdates)
        }
    }

    private var footer: some View {
        HStack {
            if category == .agents {
                Link(destination: AppInfo.repositoryURL.appendingPathComponent("blob/main/docs/agent-integrations.md")) {
                    Label("Setup guide", systemImage: "arrow.up.right.square")
                }
            } else {
                Text(AppInfo.name + " " + AppInfo.versionLabel)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            Button("Done") { dismiss() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}
