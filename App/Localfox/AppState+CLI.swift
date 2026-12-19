import Foundation
import LocalfoxKit

@MainActor
extension AppState {
    func execute(_ request: CLIRequest) async -> CLIReply {
        do {
            guard !isShuttingDown else { throw CLIError("Localfox is closing.") }
            // The menu and dashboard may never have opened in this login session.
            if shellResolution == nil { await load() }
            if request.action == .up { await shellResolution?.value }
            await refreshWorktrees()
            let checkouts = projects.flatMap { project in
                [project] + worktrees.checkouts(for: project.id).map {
                    Project(name: project.name, directory: $0.directory, services: $0.services)
                }
            }
            let services = try request.select(from: checkouts)
            var changed = Set<UUID>()
            switch request.action {
            case .list:
                break
            case .requests:
                return try await recentRequests(services, status: request.status)
            case .url:
                guard services.allSatisfy({ url(for: $0) != nil }) else {
                    throw CLIError("HTTPS is not ready for every selected service. Check localfox list and Localfox setup.")
                }
            case .up:
                changed = try await startSelected(services, request: request)
            case .down:
                let active = services.filter { status(of: $0).canStop }
                changed = Set(active.map(\.id))
                await stopAll(active)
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

    private func startSelected(_ services: [Service], request: CLIRequest) async throws -> Set<UUID> {
        guard let runtime, !needsSetup else {
            throw CLIError("Localfox is not ready. Check helper and certificate setup in the app, then retry.")
        }
        var changed = Set<UUID>()
        for service in services {
            let current = status(of: service)
            guard current != .stopping else {
                throw CLIError("\(service.domain) is stopping. Retry when it has stopped.")
            }
            if let port = request.reusePort, !current.canStart, current.port != port {
                throw CLIError("Service is already active. Check localfox list before routing another port.")
            }
            guard current.canStart else { continue }
            guard !isShuttingDown, self.service(id: service.id) == service else {
                throw CLIError("Configuration changed during startup. Check localfox list before retrying.")
            }
            if service.kind == .command, let project = project(owning: service.id) {
                try await startCommand(service, projectName: project.name, runtime: runtime, cli: request)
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
