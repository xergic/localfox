import Foundation
import LocalfoxKit

@MainActor
extension AppState {
    func execute(_ request: CLIRequest) async -> CLIReply {
        do {
            guard !isShuttingDown else { throw CLIError("Localfox is closing.") }
            // The menu and dashboard may never have opened in this login session.
            if shellResolution == nil {
                if request.action.readsWithoutSetup {
                    try await loadRegisteredProjects()
                } else {
                    await load()
                }
            }
            if request.action.starts { await shellResolution?.value }
            await refreshWorktrees()
            let checkouts = projects.flatMap { project in
                [project] + worktrees.checkouts(for: project.id).map {
                    Project(name: project.name, directory: $0.directory, services: $0.services)
                }
            }
            let services = try request.select(from: checkouts)
            var changed = Set<UUID>()
            switch request.action {
            case .list, .listProjects, .getStatus:
                break
            case .requests, .getRequests:
                return try await recentRequests(services, status: request.status)
            case .url, .getURL:
                guard services.allSatisfy({ url(for: $0) != nil }) else {
                    throw CLIError("HTTPS is not ready for every selected service. Check localfox list and Localfox setup.")
                }
            case .up, .ensureRunning, .routeExistingServer:
                let deadline = request.action.waitsForURL ? ContinuousClock.now + .seconds(45) : nil
                changed = try await startSelected(services, request: request, deadline: deadline)
                if let deadline { try await waitForHTTPS(services, until: deadline) }
            case .down, .stopService:
                let active = services.filter { status(of: $0).canStop }
                changed = Set(active.map(\.id))
                if request.action == .stopService, let target = active.first {
                    guard await stop(target, requireUnchanged: true) else {
                        throw CLIError("Service changed before stopping. Check localfox list before retrying.")
                    }
                } else {
                    await stopAll(active)
                }
            }
            let owners = Dictionary(checkouts.flatMap { project in
                project.services.map { ($0.id, project) }
            }, uniquingKeysWith: { first, _ in first })
            return .services(services.compactMap { service in
                guard let owner = owners[service.id] else { return nil }
                return CLIService(project: owner, service: service, status: status(of: service),
                                  url: url(for: service), adopted: isAdopted(service), changed: changed.contains(service.id))
            })
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    private func waitForHTTPS(_ services: [Service], until deadline: ContinuousClock.Instant) async throws {
        while ContinuousClock.now < deadline {
            guard !isShuttingDown, services.allSatisfy({ service(id: $0.id) == $0 }) else {
                throw CLIError("Configuration changed during startup. Check localfox list before retrying.")
            }
            if services.allSatisfy({ url(for: $0) != nil }) { return }
            if let failed = services.first(where: { if case .failed = status(of: $0) { true } else { false } }) {
                throw CLIError("Could not start \(failed.domain). Check the service log in Localfox.")
            }
            try await Task.sleep(until: min(deadline, ContinuousClock.now + .milliseconds(200)), clock: .continuous)
        }
        throw CLIError("HTTPS did not become ready within 45 seconds. Check service and proxy status in Localfox.")
    }

    private func startSelected(
        _ services: [Service], request: CLIRequest, deadline: ContinuousClock.Instant?
    ) async throws -> Set<UUID> {
        guard let runtime, !needsSetup else {
            throw CLIError("Localfox is not ready. Check helper and certificate setup in the app, then retry.")
        }
        var changed = Set<UUID>()
        for service in services {
            if let deadline, ContinuousClock.now >= deadline {
                throw CLIError("Startup exceeded 45 seconds. Check which services started before retrying.")
            }
            guard !isShuttingDown, self.service(id: service.id) == service else {
                throw CLIError("Configuration changed during startup. Check localfox list before retrying.")
            }
            let current = status(of: service)
            guard current != .stopping else {
                throw CLIError("\(service.domain) is stopping. Retry when it has stopped.")
            }
            if let port = request.reusePort, !current.canStart,
               current.port != port || (request.action == .routeExistingServer && !isAdopted(service)) {
                throw CLIError("Service is already active. Check localfox list before routing another port.")
            }
            if request.action == .routeExistingServer, !current.canStart, verifiedListeners[service.id]?.stillOwnsListener != true {
                throw CLIError("Cannot verify this existing route. Inspect it in Localfox before retrying.")
            }
            guard current.canStart else { continue }
            if service.kind == .command, let project = project(owning: service.id) {
                try await startCommand(service, projectName: project.name, runtime: runtime, cli: request, deadline: deadline)
                if !isAdopted(service), !(await runtime.isRunning(service.id)) {
                    throw CLIError("Could not start \(service.domain). Check the command and service log in Localfox.")
                }
            } else {
                await start(service)
            }
            changed.insert(service.id)
        }
        return changed
    }

    private func recentRequests(_ services: [Service], status: Int?) async throws -> CLIReply {
        guard preferences.recordsRequests else { throw CLIError("Enable Record requests in Localfox preferences first.") }
        guard helper.canServe else { throw CLIError("Check helper setup in Localfox before reading requests.") }
        var entries: [CLIRequestLog] = []
        for service in services {
            let recent = try await fetchRequests(for: service)
            entries += recent.filter { status == nil || $0.status == status }.map(CLIRequestLog.init)
        }
        return .requests(entries.sorted { $0.time < $1.time })
    }
}
