#if DEBUG
import Foundation
import LocalfoxKit

/// The populated machine `--demo` renders: an approved helper, a trusted root,
/// and one service in each state the popover draws differently. The dashboard
/// opens on the shared one, the service with the most to show.
@MainActor
enum SnapshotFixture {
    static func state() -> (state: AppState, selection: UUID) {
        let state = AppState(helperClient: HelperClient(fixture: .ready(version: "fixture", caddyRunning: true)))
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Projects")

        let web = service("web", .nuxt, "wishfox.localhost", home.appendingPathComponent("wishfox/web"))
        let api = service("api", .nestJS, "api.wishfox.localhost", home.appendingPathComponent("wishfox/api"))
        let admin = service("admin", .vite, "admin.wishfox.localhost", home.appendingPathComponent("wishfox/admin"))
        let site = service("site", .astro, "portfox.localhost", home.appendingPathComponent("portfox-site"))
        let docs = service("docs", .svelteKit, "docs.portfox.localhost", home.appendingPathComponent("portfox-docs"))

        let route = Service.portRoute(name: "app", domain: LocalDomain("docker.localhost")!, port: 8081, directory: nil)!
        let grafana = Service.portRoute(name: "grafana", domain: LocalDomain("grafana.localhost")!, port: 3300, directory: nil)!

        let projects = [
            // A bundled PNG, because a real project icon is read from the project folder.
            Project(
                name: "wishfox",
                directory: home.appendingPathComponent("wishfox"),
                services: [web, api, admin],
                iconPath: Bundle.main.path(forResource: "DemoProjectIcon", ofType: "png")
            ),
            Project(name: "portfox-site", directory: home.appendingPathComponent("portfox-site"), services: [site, docs]),
            Project(name: "docker", directory: nil, services: [route, grafana]),
        ]
        let failure = ServiceStatus.Failure(reason: .exited(code: 1), output: "")
        let worktrees = [("fix/cart", "fix-cart"), ("agent/onboarding", "onboarding")].compactMap { branch, folder in
            WorktreeServices.checkout(
                of: projects[0],
                in: GitWorktree(directory: home.appendingPathComponent("wishfox/.claude/worktrees/\(folder)"), branch: branch),
                projectPath: "",
                taken: Set(projects.flatMap(\.services).map(\.domain)),
                directoryExists: { _ in true }
            )
        }
        let worktreeWeb = worktrees.first?.services.first

        state.worktrees.adoptFixture([projects[0].id: worktrees])
        state.adoptFixture(
            projects,
            statuses: [
                web.id: .running(pid: 4242, port: 3000),
                api.id: .running(pid: 4243, port: 3041),
                site.id: .running(pid: 4244, port: 4321),
                docs.id: .failed(failure),
                route.id: .running(pid: nil, port: 8081),
                grafana.id: .waiting(port: 3300),
                worktreeWeb?.id ?? UUID(): .running(pid: 4250, port: 3001),
            ],
            tunnels: [api.id: .live(URL(string: "https://example.trycloudflare.com")!)],
            logs: [api.id: apiLog]
        )
        state.projectVersions = [
            home.appendingPathComponent("wishfox/web"): "6.8.3",
            home.appendingPathComponent("wishfox/api"): "0.4.2",
            home.appendingPathComponent("portfox-site"): "1.8.2",
        ]
        state.lastResponses.record(response(200, "/", "wishfox.localhost", ms: 18), for: web.id)
        state.lastResponses.record(response(500, "/wishlists", "api.wishfox.localhost", ms: 241), for: api.id)
        return (state, api.id)
    }

    private static let apiLog = """
        > api@0.4.2 dev
        > nest start --watch

        [Nest] 4243  - LOG [NestFactory] Starting Nest application...
        [Nest] 4243  - LOG [InstanceLoader] AppModule dependencies initialized
        [Nest] 4243  - LOG [RoutesResolver] WishlistController {/wishlists}
        [Nest] 4243  - LOG [NestApplication] Nest application successfully started
        """

    private static func response(_ status: Int, _ uri: String, _ host: String, ms: Int) -> AccessLogEntry {
        AccessLogEntry(
            id: "\(host)\(uri)", timestamp: .now.addingTimeInterval(-90), host: host, method: "GET",
            uri: uri, status: status, duration: .milliseconds(ms), size: 2_048
        )
    }

    private static func service(_ name: String, _ framework: ServiceType, _ domain: String, _ directory: URL) -> Service {
        Service(name: name, directory: directory, framework: framework, command: "pnpm dev", domain: LocalDomain(domain)!)
    }
}
#endif
