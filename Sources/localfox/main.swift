import AppKit
import LocalfoxKit

struct Suggestion: Encodable {
    let name: String
    let framework: String
    let directory: String
    let domain: String
    let expectedPort: Int?
}

let usage = """
Usage: localfox [command] [directory] [options]

  list                  List registered services and linked worktrees (default)
  detect                Suggest services without changing or launching anything
  up                    Start missing services, keeping active services running
  up --reuse-port PORT  Route a matching HTTP server (requires --service)
  url                   Print ready HTTPS URLs, one per line
  requests [--status N] Show recent recorded HTTP requests without query strings
  mcp [--manage] [--check] Serve MCP over stdio or verify the server handshake
  down --confirm        Stop managed services and remove adopted routes

Except for list, the directory defaults to the current checkout root.
Use --service NAME.localhost for one service, --json for machine-readable output.
Open Localfox first for all commands except detect.
"""

func encoded(_ value: some Encodable) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    encoder.dateEncodingStrategy = .iso8601
    return String(decoding: try encoder.encode(value), as: UTF8.self)
}

func output(_ value: some Encodable) throws {
    print(try encoded(value))
}

func detect(_ args: [String], json: Bool) throws {
    guard args.count <= 1, args.first?.hasPrefix("-") != true else { throw CLIError("Usage: localfox detect [directory] [--json]") }
    let path = ((args.first ?? ".") as NSString).expandingTildeInPath
    let root = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
    guard try root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
        throw CLIError("Pass a project directory to localfox detect.")
    }
    let (rows, warnings) = try suggestions(in: root)
    if json { return try output(rows) }
    if rows.isEmpty { print("No runnable services found.") }
    for row in rows { print("\(row.domain)  \(row.framework)  \(row.directory)") }
    for warning in warnings { print("Warning: \(warning)") }
}

func suggestions(in root: URL) throws -> ([Suggestion], [String]) {
    let scan = try ProjectScanner().scan(directory: root)
    let rows = scan.candidates.map {
        Suggestion(name: $0.name, framework: $0.framework.displayName, directory: $0.directory.path,
                   domain: $0.domain.value, expectedPort: $0.expectedPort)
    }
    return (rows, scan.warnings)
}

func run(_ args: [String], json: Bool) async throws {
    if args.first == "mcp" { return try await LocalfoxMCP.run(Array(args.dropFirst())) }
    if ["help", "-h", "--help"].contains(args.first) { return print(usage) }
    if args.first == "detect" { return try detect(Array(args.dropFirst()), json: json) }
    let request = try CLIRequest(args)
    try printReply(callApp(request), action: request.action, json: json)
}

func callApp(_ request: CLIRequest) throws -> CLIReply {
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "net.kandera.Localfox")
    guard apps.count == 1, let app = apps.first else { throw CLIError("Open one copy of Localfox and try again.") }
    do {
        return try CLIChannel.call(request, pid: app.processIdentifier)
    } catch let error as POSIXError {
        throw CLIError("Cannot reach Localfox (\(error.localizedDescription)). Open the app bundled with this CLI.")
    }
}

func printReply(_ reply: CLIReply, action: CLIRequest.Action, json: Bool) throws {
    switch reply {
    case let .failure(message):
        throw CLIError(message)
    case let .services(rows):
        if action == .url {
            let urls = rows.compactMap(\.url)
            if json { return try output(urls) }
            for url in urls { print(url) }
        } else if json {
            try output(rows)
        } else {
            if rows.isEmpty { print("No services configured.") }
            for row in rows {
                let origin = row.adopted ? " (adopted)" : ""
                print("\(row.url ?? row.domain)  \(row.state)\(origin)  \(row.project) / \(row.name)  \(row.directory ?? "")")
            }
        }
    case let .requests(rows):
        if json { return try output(rows) }
        if rows.isEmpty { print("No matching requests.") }
        for row in rows {
            print("\(row.time.ISO8601Format())  \(row.status)  \(row.method) \(row.host)\(row.path)  \(row.milliseconds)ms")
        }
    }
}

let arguments = CommandLine.arguments.dropFirst()
let json = arguments.contains("--json")
do {
    try await run(arguments.filter { $0 != "--json" }, json: json)
} catch {
    let message = error.localizedDescription
    if json, let data = try? JSONEncoder().encode(["error": message]) {
        FileHandle.standardError.write(data + Data([10]))
    } else {
        FileHandle.standardError.write(Data("localfox: \(message)\n".utf8))
    }
    exit(EXIT_FAILURE)
}
