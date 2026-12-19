import Foundation
import LocalfoxKit
import MCP

enum LocalfoxMCP {
    static func run(_ arguments: [String]) async throws {
        guard Set(arguments).count == arguments.count,
              arguments.allSatisfy({ ["--manage", "--check"].contains($0) }) else {
            throw CLIError("Usage: localfox mcp [--manage] [--check]")
        }
        let manage = arguments.contains("--manage")
        if arguments.contains("--check") {
            try await ServerCheck.run(manage: manage)
            print("Localfox MCP check passed.")
            return
        }

        let server = Server(name: "localfox", version: "1.0.0")
        for operation in Operation.allCases where manage || operation.readOnly {
            await server.addTool(operation.tool) { arguments, _ in
                do {
                    return .text(try operation.execute(arguments))
                } catch {
                    return .error(error.localizedDescription)
                }
            }
        }
        try await server.start(transport: StdioTransport())
        try await server.waitUntilFinished()
    }

    enum Operation: String, CaseIterable {
        case listProjects = "list_projects"
        case detectProject = "detect_project"
        case getURL = "get_url"
        case getRequests = "get_requests"
        case getStatus = "get_status"
        case ensureRunning = "ensure_running"
        case stopService = "stop_service"
        case routeExistingServer = "route_existing_server"

        var readOnly: Bool {
            switch self {
            case .listProjects, .detectProject, .getURL, .getRequests, .getStatus: true
            case .ensureRunning, .stopService, .routeExistingServer: false
            }
        }

        var description: String {
            switch self {
            case .listProjects: "List registered Localfox services and worktree checkouts."
            case .detectProject: "Detect runnable services in a checkout without starting them."
            case .getURL: "Get ready local HTTPS URLs for the registered checkout."
            case .getRequests: "Read recent recorded requests for the checkout, without query strings."
            case .getStatus: "Get the registered checkout's service status."
            case .ensureRunning: "Start registered services that are stopped and wait for ready local HTTPS URLs."
            case .stopService: "Stop one managed service or remove its adopted route."
            case .routeExistingServer: "Route one registered domain to a matching HTTP server and wait for HTTPS."
            }
        }

        var required: [String] {
            switch self {
            case .listProjects: []
            case .stopService: ["directory", "domain", "confirm"]
            case .routeExistingServer: ["directory", "domain", "port"]
            default: ["directory"]
            }
        }

        var properties: [String: Value] {
            guard self != .listProjects else { return [:] }
            var fields: [String: Value] = ["directory": ["type": "string", "description": "Absolute checkout path"]]
            if self != .detectProject { fields["domain"] = ["type": "string", "description": "Registered .localhost domain"] }
            if self == .getRequests { fields["status"] = ["type": "integer", "minimum": 100, "maximum": 599] }
            if self == .stopService { fields["confirm"] = ["type": "boolean", "const": true] }
            if self == .routeExistingServer { fields["port"] = ["type": "integer", "minimum": 1, "maximum": 65535] }
            return fields
        }

        var tool: Tool {
            Tool(name: rawValue, description: description, inputSchema: [
                "type": "object",
                "properties": .object(properties),
                "required": .array(required.map(Value.string)),
                "additionalProperties": false
            ], annotations: .init(readOnlyHint: readOnly, destructiveHint: self == .stopService, openWorldHint: false))
        }

        func execute(_ arguments: [String: Value]) throws -> String {
            let args = try command(arguments)
            if self == .detectProject {
                let root = URL(fileURLWithPath: args[0], isDirectory: true).standardizedFileURL
                guard try root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
                    throw CLIError("Pass an existing checkout directory.")
                }
                let (services, warnings) = try suggestions(in: root)
                return try encoded(Detection(services: services, warnings: warnings))
            }
            switch try callApp(CLIRequest(args, mcp: true)) {
            case let .failure(message): throw CLIError(message)
            case let .requests(rows): return try encoded(rows)
            case let .services(rows):
                return self == .getURL ? try encoded(rows.compactMap(\.url)) : try encoded(rows)
            }
        }

        private var action: CLIRequest.Action {
            switch self {
            case .getURL: .getURL
            case .getRequests: .getRequests
            case .ensureRunning: .ensureRunning
            case .stopService: .stopService
            case .routeExistingServer: .routeExistingServer
            default: .getStatus
            }
        }

        func command(_ arguments: [String: Value]) throws -> [String] {
            guard arguments.keys.allSatisfy({ properties[$0] != nil }),
                  required.allSatisfy({ arguments[$0] != nil }) else {
                throw CLIError("Pass only the supported fields and include all required arguments.")
            }
            if self == .listProjects { return [CLIRequest.Action.listProjects.rawValue] }
            guard let directory = arguments["directory"]?.stringValue, directory.hasPrefix("/"), !directory.utf8.contains(0) else {
                throw CLIError("Pass the absolute checkout directory.")
            }
            if self == .detectProject { return [directory] }
            var args = [action.rawValue, directory]
            if let value = arguments["domain"] {
                guard let domain = value.stringValue, LocalDomain(domain) != nil else {
                    throw CLIError("Pass a registered .localhost domain.")
                }
                args += ["--service", domain]
            }
            if let value = arguments["status"] {
                guard let status = value.intValue else { throw CLIError("Pass an integer HTTP status.") }
                args += ["--status", String(status)]
            }
            if self == .stopService {
                guard arguments["confirm"]?.boolValue == true else {
                    throw CLIError("Set confirm to true after confirming the service should stop.")
                }
                args.append("--confirm")
            }
            if self == .routeExistingServer {
                guard let port = arguments["port"]?.intValue else { throw CLIError("Pass an integer HTTP port.") }
                args += ["--reuse-port", String(port)]
            }
            return args
        }
    }

    private struct Detection: Encodable {
        let services: [Suggestion]
        let warnings: [String]
    }
}
