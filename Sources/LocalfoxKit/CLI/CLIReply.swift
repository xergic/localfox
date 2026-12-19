import Foundation

public struct CLIService: Codable, Sendable {
    public let project: String
    public let directory: String?
    public let domain: String
    public let name: String
    public let state: String
    public let port: Int?
    public let url: String?
    public let adopted: Bool
    public let kind: ServiceKind
    public let changed: Bool

    public init(project: Project, service: Service, status: ServiceStatus, url: URL?, adopted: Bool, changed: Bool) {
        self.project = project.name
        directory = project.directory?.path
        domain = service.domain.value
        name = service.name
        kind = service.kind
        self.url = url?.absoluteString
        self.adopted = adopted
        self.changed = changed
        port = status.port
        state = switch status {
        case .running: "running"
        case .starting, .stillStarting: "starting"
        case .failed: "failed"
        case .waiting: "waiting"
        case .stopping: "stopping"
        case .stopped: "stopped"
        }
    }
}

/// AccessLogEntry.id is the original log line. Never send it to the client.
public struct CLIRequestLog: Codable, Sendable {
    public let time: Date
    public let host: String
    public let method: String
    public let path: String
    public let status: Int
    public let milliseconds: Int

    public init(_ entry: AccessLogEntry) {
        time = entry.timestamp
        host = entry.host
        method = entry.method
        path = String(entry.uri.prefix { $0 != "?" && $0 != "#" })
        status = entry.status
        milliseconds = entry.milliseconds
    }
}

public enum CLIReply: Codable, Sendable {
    case services([CLIService])
    case requests([CLIRequestLog])
    case failure(String)
}
