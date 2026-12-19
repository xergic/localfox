import Foundation
import Testing

@testable import LocalfoxKit

@Suite("Localfox CLI")
struct CLITests {
    private func project(_ path: String, _ domain: String) -> Project {
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        let service = Service(name: "Web", directory: directory, framework: .node, command: "secret-command",
                              domain: LocalDomain(domain)!, environment: ["TOKEN": "secret-value"])
        return Project(name: "Demo", directory: directory, services: [service])
    }

    @Test("Exact checkout and domain selection, even for nested worktrees")
    func selection() throws {
        let main = project("/repo", "demo.localhost")
        let tree = project("/repo/.claude/worktrees/bug", "demo-bug.localhost")
        let projects = [main, tree]
        let all = try CLIRequest([]).select(from: projects)
        #expect(all.count == 2)
        let start = try CLIRequest(["up", "/repo/.claude/worktrees/bug", "--service", "demo-bug.localhost"])
        #expect(try start.select(from: projects) == tree.services)
        let stop = try CLIRequest(["down", "/repo", "--confirm"])
        #expect(try stop.select(from: projects) == main.services)
        #expect(throws: CLIError.self) { try stop.select(from: [main, main]) }
        #expect(throws: CLIError.self) { try start.select(from: [main]) }
        #expect(throws: CLIError.self) { try CLIRequest(["url", "/repo", "--service", "demo-bug.localhost"]).select(from: projects) }
    }

    @Test("Unsafe or malformed commands are rejected before reaching the app")
    func validation() throws {
        for args in [["down"], ["down", "/repo"], ["down", "--confrm"], ["up", "--confirm"], ["detect"],
                     ["up", "a", "b"], ["up", "--service", "example.com"], ["list", "--status", "401"],
                     ["requests", "--status", "600"], ["requests", "--status"], ["requests", "--status", "abc"]] {
            #expect(throws: CLIError.self) { try CLIRequest(args) }
        }
        let log = try CLIRequest(["requests", "--status", "500", "--service", "demo.localhost"])
        #expect(log.status == 500)
        let forged = Data(#"{"action":"down","directory":"/repo","confirmed":false}"#.utf8)
        let unconfirmed = try JSONDecoder().decode(CLIRequest.self, from: forged)
        #expect(throws: CLIError.self) { try unconfirmed.select(from: [project("/repo", "demo.localhost")]) }
    }

    @Test("Adoption needs a domain and a specific matching port")
    func adoption() throws {
        for args in [["up", "--reuse-port", "5173"], ["up", "--service", "demo.localhost", "--reuse-port", "443"],
                     ["down", "--confirm", "--reuse-port", "5173"], ["up", "--reuse-port", "0"]] {
            #expect(throws: CLIError.self) { try CLIRequest(args) }
        }
        let request = try CLIRequest(["up", "/repo", "--service", "demo.localhost", "--reuse-port", "5173"])
        let demo = project("/repo", "demo.localhost")
        #expect(try request.select(from: [demo]) == demo.services)
        #expect(request.reusePort == 5173)
    }

    @Test("MCP management requires an exact checkout and validates explicit mutations")
    func mcpRequests() throws {
        for args in [
            ["getStatus"],
            ["getURL", "relative"],
            ["ensureRunning", "~/repo"],
            ["ensureRunning", "/repo", "--service", "demo.localhost", "--reuse-port", "5173"],
            ["stopService", "/repo", "--confirm"],
            ["stopService", "/repo", "--service", "demo.localhost"],
            ["routeExistingServer", "/repo", "--service", "demo.localhost"],
            ["routeExistingServer", "/repo", "--reuse-port", "5173"]
        ] {
            #expect(throws: CLIError.self) { try CLIRequest(args, mcp: true) }
        }
        let args = ["routeExistingServer", "/repo/tree", "--service", "demo-tree.localhost", "--reuse-port", "5173"]
        let main = project("/repo", "demo.localhost")
        let tree = project("/repo/tree", "demo-tree.localhost")
        let request = try CLIRequest(args, mcp: true)
        #expect(throws: CLIError.self) { try CLIRequest(args) }
        #expect(throws: CLIError.self) { try request.select(from: [main]) }
        #expect(try request.select(from: [main, tree]) == tree.services)
        let forged = Data(#"{"action":"stopService","directory":"/repo","confirmed":true}"#.utf8)
        let unscopedStop = try JSONDecoder().decode(CLIRequest.self, from: forged)
        #expect(throws: CLIError.self) { try unscopedStop.select(from: [main]) }
    }

    @Test("Failure to scan for listeners is not treated as an empty result")
    func discoveryFailure() async {
        let finder = ExistingServerFinder(scanner: ListenerScanner(lsofPath: "/nonexistent/localfox-lsof"))
        await #expect(throws: (any Error).self) {
            try await finder.findChecked(in: URL(fileURLWithPath: "/repo"), excludingGroups: [], excludingPorts: [])
        }
    }

    @Test("Machine output omits commands, environment, raw access logs and query strings")
    func redaction() throws {
        let demo = project("/repo", "demo.localhost")
        let row = CLIService(project: demo, service: demo.services[0], status: .running(pid: 1, port: 3123),
                             url: nil, adopted: false, changed: false)
        #expect(row.url == nil)
        #expect(row.port == 3123)
        let entry = AccessLogEntry(id: "secret-raw", timestamp: .now, host: "demo.localhost",
                                   method: "GET", uri: "/callback?token=secret#secret", status: 500, duration: .seconds(1), size: 2)
        let log = CLIRequestLog(entry)
        #expect(log.path == "/callback")
        let data = try JSONEncoder().encode([CLIReply.services([row]), .requests([log])])
        #expect(!String(decoding: data, as: UTF8.self).contains("secret"))
    }

    @Test("Real user socket carries requests and multi-buffer replies")
    func roundTrip() async throws {
        let server = try CLIChannel.listen { request in
            guard request.action == .requests, request.status == 404 else { return .failure("wrong request") }
            let entry = AccessLogEntry(id: "raw", timestamp: .now, host: "demo.localhost", method: "GET",
                                       uri: "/missing", status: 404, duration: .seconds(1), size: 0)
            return .requests(Array(repeating: CLIRequestLog(entry), count: 500))
        }
        defer { server.cancel() }
        let request = try CLIRequest(["requests", "--status", "404"])
        let reply = try await Task.detached { try CLIChannel.call(request, pid: getpid()) }.value
        guard case .requests(let entries) = reply else {
            Issue.record("Unexpected reply from CLI listener: \(reply)")
            return
        }
        #expect(entries.count == 500)
        #expect(entries.last?.status == 404)
    }
}
