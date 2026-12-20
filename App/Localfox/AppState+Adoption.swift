import AppKit
import Foundation
import LocalfoxKit

/// Serving a domain from a server Localfox did not start.
///
/// A coding agent often runs `pnpm dev` in the project itself, and pressing
/// Start would run it twice. The route rides on `PortRouteWatcher`, so it is
/// watched and never owned: nothing here signals the process.
@MainActor
extension AppState {
    private enum Choice {
        case route, startAnother, cancel
    }

    func isAdopted(_ service: Service) -> Bool {
        adoptedServiceIDs.contains(service.id)
    }

    /// Stop or project removal can cancel a Start while the filesystem and socket scan is in flight.
    func startCommand(
        _ service: Service, projectName: String, runtime: ServiceRuntime, cli: CLIRequest? = nil,
        deadline: ContinuousClock.Instant? = nil
    ) async throws {
        let lookup = Task { try await existingServer(for: service, runtime: runtime, port: cli?.reusePort) }
        pendingStarts[service.id] = lookup
        setStatus(.starting, for: service.id)
        defer {
            if pendingStarts[service.id] == lookup {
                pendingStarts.removeValue(forKey: service.id)
                setStatus(.stopped, for: service.id)
            }
        }
        let timeout = deadline.map { deadline in
            Task {
                try await Task.sleep(until: deadline, clock: .continuous)
                lookup.cancel()
            }
        }
        defer { timeout?.cancel() }
        let found = try await lookup.value
        if let deadline, ContinuousClock.now >= deadline {
            throw CLIError("Startup exceeded 45 seconds. Check which services started before retrying.")
        }
        guard pendingStarts[service.id] == lookup else { return }
        let choice: Choice
        if let cli {
            guard self.service(id: service.id) == service else {
                throw CLIError("Configuration changed. Check localfox list before retrying.")
            }
            if let port = cli.reusePort {
                guard found?.port == port else {
                    throw CLIError("No matching HTTP server on port \(port) in this service folder. Inspect the listener first.")
                }
                choice = .route
            } else if let found {
                throw CLIError("An HTTP server already runs on :\(found.port). Verify it before using "
                               + "up --service \(service.domain) --reuse-port \(found.port).")
            } else {
                choice = .startAnother
            }
        } else {
            choice = found.map { ask(about: $0, for: service) } ?? .startAnother
        }
        // A modal panel runs its own event loop. Check again before acting on its answer.
        guard pendingStarts[service.id] == lookup else { return }
        pendingStarts.removeValue(forKey: service.id)
        switch choice {
        case .route:
            guard let found, let routeWatcher else {
                setStatus(.stopped, for: service.id)
                return
            }
            if cli?.action == .routeExistingServer {
                guard found.stillOwnsListener else {
                    setStatus(.stopped, for: service.id)
                    throw CLIError("The HTTP server changed during detection. Verify its listener before routing it.")
                }
                verifiedListeners[service.id] = found
                adoptedServiceIDs.insert(service.id)
                await routeWatcher.start(id: service.id, port: found.port, family: found.family) {
                    found.stillOwnsListener
                }
            } else {
                adoptedServiceIDs.insert(service.id)
                await routeWatcher.start(id: service.id, port: found.port, family: found.family)
            }
        case .startAnother:
            await runtime.start(service, projectName: projectName)
            Telemetry.send(.serviceStarted)
        case .cancel:
            setStatus(.stopped, for: service.id)
        }
    }

    private func existingServer(for service: Service, runtime: ServiceRuntime, port: Int?) async throws -> ExistingServer? {
        guard !isHeadlessRun, let directory = service.directory else { return nil }
        return try await ExistingServerFinder().findChecked(
            in: directory,
            excludingGroups: await runtime.ownedGroups(),
            excludingPorts: Set(statuses.values.compactMap(\.port)),
            excludingDirectories: worktreeDirectories(of: service),
            host: service.domain.value, port: port
        )
    }

    /// Closes the tunnel first, and waits for it.
    ///
    /// The reactive teardown in `setStatus` is a safety net, not the ordering:
    /// it fires from an unstructured task, so on its own the port can close
    /// while cloudflared is still queued behind a multi-second termination
    /// grace period, serving 502s under a URL somebody already has.
    @discardableResult
    func stop(_ service: Service, requireUnchanged: Bool = false) async -> Bool {
        guard !requireUnchanged || self.service(id: service.id) == service else { return false }
        let expected = status(of: service)
        if let lookup = pendingStarts.removeValue(forKey: service.id) {
            lookup.cancel()
            setStatus(.stopped, for: service.id)
            return true
        }
        await unshare(service)
        guard !requireUnchanged || (self.service(id: service.id) == service && status(of: service) == expected) else { return false }
        switch service.kind {
        case .command where isAdopted(service): await endAdoption(of: service.id)
        case .command: await runtime?.stop(service)
        case .portRoute: await routeWatcher?.stop(id: service.id)
        }
        return true
    }

    /// The route is gone and the process is untouched, whichever side ended it.
    func endAdoption(of id: UUID) async {
        verifiedListeners[id] = nil
        adoptedServiceIDs.remove(id)
        await routeWatcher?.stop(id: id)
    }

    /// An adopted service goes back to stopped when its port stops answering,
    /// where a port route would wait for it. Nothing is left to wait on: the
    /// server was somebody else's, and it is not coming back under this row.
    func handle(_ event: PortRouteEvent) async {
        if case .waiting = event.status, adoptedServiceIDs.contains(event.id) {
            await endAdoption(of: event.id)
        } else {
            setStatus(event.status, for: event.id)
        }
    }

    /// An app-modal `NSAlert`, for the reason `AppState.requestShare`
    /// gives: this is reached from the menu bar popover.
    private func ask(about server: ExistingServer, for service: Service) -> Choice {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = String(
            localized: "Already running on :\(String(server.port))",
            comment: "Alert title when starting a service whose folder already has a running server"
        )
        // swiftlint:disable:next line_length
        alert.informativeText = String(localized: "\(server.executableName) (pid \(String(server.pid))) is serving \(service.name)'s folder. Route \(service.domain.value) to it, or start another copy on a different port. Localfox never stops a server it did not start.", comment: "Alert body asking whether to adopt an already-running server or start another copy")
        alert.addButton(withTitle: String(
            localized: "Route It",
            comment: "Alert button to route the domain to an already-running server"
        ))
        alert.addButton(withTitle: String(
            localized: "Start Another Copy",
            comment: "Alert button to start a new server instead of adopting the existing one"
        ))
        alert.addButton(withTitle: String(localized: "Cancel"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .route
        case .alertSecondButtonReturn: return .startAnother
        default: return .cancel
        }
    }
}
