import Foundation

public struct CLIError: LocalizedError, Sendable {
    public let message: String
    public var errorDescription: String? { message }
    public init(_ message: String) { self.message = message }
}

/// Only registered services can cross the app boundary. Detection stays in the client.
public struct CLIRequest: Codable, Sendable {
    public enum Action: String, Codable, Sendable {
        case list, up, down, url, requests
        case ensureRunning, routeExistingServer, stopService
        case listProjects, getStatus, getURL, getRequests

        public var starts: Bool { self == .up || waitsForURL }
        public var waitsForURL: Bool { self == .ensureRunning || self == .routeExistingServer }
        public var readsWithoutSetup: Bool {
            switch self {
            case .listProjects, .getStatus, .getURL, .getRequests: true
            default: false
            }
        }
        var listsAll: Bool { self == .list || self == .listProjects }
        var stops: Bool { self == .down || self == .stopService }
    }

    public let action: Action
    public let directory: String?
    public let domain: String?
    public let status: Int?
    public let confirmed: Bool
    public let reusePort: Int?

    public init(_ arguments: [String], mcp: Bool = false) throws {
        var args = arguments[...]
        guard let action = Action(rawValue: args.popFirst() ?? "list"),
              mcp || (!action.waitsForURL && action != .stopService && !action.readsWithoutSetup) else {
            throw CLIError("Unknown command. Run localfox --help.")
        }
        var folder: String?
        var domain: String?
        var status: Int?
        var confirmed = false
        var reusePort: Int?
        while let argument = args.popFirst() {
            switch argument {
            case "--confirm" where action.stops && !confirmed:
                confirmed = true
            case "--reuse-port" where action.starts && reusePort == nil:
                guard let value = args.popFirst(), let port = Service.routablePort(from: value) else {
                    throw CLIError("Pass the existing server's port to --reuse-port.")
                }
                reusePort = port
            case "--status" where (action == .requests || action == .getRequests) && status == nil:
                guard let value = args.popFirst(), let code = Int(value), (100...599).contains(code) else {
                    throw CLIError("Pass an HTTP status from 100 to 599.")
                }
                status = code
            case "--service" where domain == nil:
                guard let value = args.popFirst(), let host = LocalDomain(value) else {
                    throw CLIError("Pass a .localhost domain from localfox list.")
                }
                domain = host.value
            default:
                guard !argument.hasPrefix("-"), !argument.isEmpty, folder == nil else {
                    throw CLIError("Unexpected argument \(argument). Run localfox --help.")
                }
                folder = argument
            }
        }
        if mcp, !action.listsAll, folder?.hasPrefix("/") != true {
            throw CLIError("Pass the absolute checkout directory.")
        }
        self.action = action
        self.domain = domain
        self.status = status
        self.confirmed = confirmed
        self.reusePort = reusePort
        if folder == nil && action.listsAll {
            directory = nil
        } else {
            let path = ((folder ?? ".") as NSString).expandingTildeInPath
            directory = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath().path
        }
        try validate()
    }

    public func validate() throws {
        guard action.listsAll || directory?.hasPrefix("/") == true else {
            throw CLIError("Use a registered project or worktree directory.")
        }
        if let reusePort, (!action.starts || action == .ensureRunning) || domain == nil || !Service.isRoutablePort(reusePort) {
            throw CLIError("Use --reuse-port only with up --service NAME.localhost.")
        }
        if action == .routeExistingServer && reusePort == nil {
            throw CLIError("Pass the existing server's port and registered domain.")
        }
        if action == .stopService && domain == nil {
            throw CLIError("Pass one registered service domain to stop.")
        }
        guard !action.stops || confirmed else {
            throw CLIError("Stopping services requires down --confirm. Check localfox list first.")
        }
    }

    public func select(from projects: [Project]) throws -> [Service] {
        try validate()
        let matches = projects.filter { project in
            guard let directory else { return true }
            return project.directory?.standardizedFileURL.resolvingSymlinksInPath().path == directory
        }
        guard directory == nil || matches.count == 1 else {
            throw CLIError("Expected one registered checkout at this path. Check localfox list or add the project in Localfox.")
        }
        let services = matches.flatMap(\.services).filter { domain == nil || $0.domain.value == domain }
        guard domain == nil || services.count == 1 else {
            throw CLIError("No unique service matches this domain. Check localfox list.")
        }
        guard action.listsAll || action == .getStatus || !services.isEmpty else {
            throw CLIError("No services configured in this checkout.")
        }
        if reusePort != nil, services.first?.kind != .command {
            throw CLIError("Only a command service can adopt an HTTP server.")
        }
        return services
    }
}
