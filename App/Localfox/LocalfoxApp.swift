import AppKit
import KeyboardShortcuts
import LocalfoxKit
import SwiftUI

@main
struct LocalfoxApp: App {
    @State private var state: AppState
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    init() {
        let state = AppState()
        _state = State(initialValue: state)
        AppDelegate.state = state
        state.notifier.onRestart = { serviceID in
            guard let service = state.service(id: serviceID) else { return }
            Task { await state.restart(service) }
        }
    }

    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Localfox", id: WindowPresenter.dashboardSceneID) {
            DashboardView()
                .environment(state)
                .frame(minWidth: 900, minHeight: 620)
                .task {
                    await state.load()
                    await state.refreshWorktrees()
                }
        }
        .defaultSize(width: Theme.Metrics.dashboardWidth, height: Theme.Metrics.dashboardHeight)
        .defaultPosition(.center)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
        .defaultLaunchBehavior(.suppressed)
        .onChange(of: delegate.isReady, initial: true) {
            guard delegate.isReady else { return }
            WindowPresenter.install(state: state, openWindow: openWindow)
            KeyboardShortcuts.onKeyUp(for: .togglePopover) {
                WindowPresenter.togglePopover()
            }
        }
        .onChange(of: state.runningCount) { _, count in
            WindowPresenter.setCount(count)
        }
        .restorationBehavior(.disabled)
        .commands {
            TextEditingCommands()
            CommandGroup(replacing: .appInfo) {
                Button("About Localfox") {
                    state.presentedSheet = .about
                    WindowPresenter.showDashboard()
                }
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    state.presentedSheet = .general
                    WindowPresenter.showDashboard()
                }
                .keyboardShortcut(",")
            }
            CommandGroup(replacing: .appTermination) {
                Button("Quit Localfox") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            }
            CommandGroup(after: .windowSize) {
                Button("Close") { NSApp.keyWindow?.performClose(nil) }
                    .keyboardShortcut("w")
            }
        }
    }
}

@MainActor
@Observable
final class AppDelegate: NSObject, NSApplicationDelegate {
    var isReady = false

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        WindowPresenter.showDashboard()
        return false
    }

    /// Closing the dashboard must not quit a menu bar app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let arguments = CommandLine.arguments
        if arguments.contains("--verify-runtime") {
            Task { @MainActor in
                await SnapshotRenderer.runVerification(state: AppState())
            }
            return
        }
        if arguments.contains("--install-helper") {
            Task { @MainActor in
                await SnapshotRenderer.runHelperInstall(state: AppState())
            }
            return
        }
        if arguments.contains("--verify-proxy") {
            Task { @MainActor in
                await SnapshotRenderer.runProxyVerify(state: AppState())
            }
            return
        }
        if arguments.contains("--verify-helper") {
            Task { @MainActor in
                await SnapshotRenderer.runHelperVerify(state: AppState())
            }
            return
        }
        if arguments.contains("--uninstall-helper") {
            Task { @MainActor in
                await SnapshotRenderer.runHelperUninstall(state: AppState())
            }
            return
        }
        Telemetry.setEnabled(Preferences().sharesUsageData)
        guard let request = SnapshotRenderer.request else {
            if let state = AppDelegate.state {
                do {
                    cli = try CLIChannel.listen { [weak state] request in
                        guard let state else { return .failure("Localfox is closing.") }
                        return await state.execute(request)
                    }
                } catch {
                    state.report(String(
                        localized: "Could not start the Localfox CLI. \(error.localizedDescription)",
                        comment: "Error shown when starting the local CLI socket fails"
                    ))
                }
                isReady = true
                state.notifier.activate()
                Updater.shared.start(delegate: InstallGuard(state: state))
            }
            return
        }
        // Rendered offscreen and then exits, so no window is ever shown.
        Task { @MainActor in
            await SnapshotRenderer.run(request, state: AppState())
        }
    }

    /// A dev server must never outlive Localfox. Quitting is deferred until the
    /// process groups are gone, because `NSApplication` would otherwise exit
    /// while the children are still being signalled.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let state = AppDelegate.state else { return .terminateNow }
        guard !isTerminating else { return .terminateLater }
        isTerminating = true
        cli?.cancel()
        Task { @MainActor in
            await state.stopEverything()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private var cli: DispatchSourceRead?
    private var isTerminating = false
    /// Set by `LocalfoxApp.init`, because the delegate is created before the state is.
    @MainActor static var state: AppState?
}
