import Foundation

/// A server somebody else already started for a project's folder.
public struct ExistingServer: Hashable, Sendable {
    public let pid: pid_t
    public let port: Int
    public let family: ListeningSocket.AddressFamily
    public let executableName: String
    public let processIdentity: String?

    /// A process can release its port and stay alive while a different server binds it.
    public var stillOwnsListener: Bool {
        guard let processIdentity, ProcessInspector().currentIdentity(pid: pid) == processIdentity else { return false }
        return PortDiscovery.listeners(ofProcess: pid).contains { $0.port == port && $0.family == family }
    }

    public init(
        pid: pid_t, port: Int, executableName: String, family: ListeningSocket.AddressFamily = .ipv4,
        processIdentity: String? = nil
    ) {
        self.pid = pid
        self.port = port
        self.family = family
        self.executableName = executableName
        self.processIdentity = processIdentity
    }
}

/// Decides which listeners belong to a project folder. Pure over values, so the
/// rules are tested without a socket or a process.
///
/// A coding agent often runs `pnpm dev` itself. Starting the same service from
/// Localfox would then bind a second port and run the project twice.
public enum ExistingServerMatcher {
    public struct Scope: Sendable {
        /// A resolved path. A process reports its cwd with symlinks resolved, so
        /// `/tmp/app` has to arrive as `/private/tmp/app`.
        public let directory: String
        public let ownUID: uid_t
        /// Process groups Localfox spawned. A server it started itself is not
        /// "already running".
        public let ownedGroups: Set<pid_t>
        /// Ports a route already serves.
        public let excludedPorts: Set<Int>
        /// Resolved paths inside `directory` that belong to something else: a git
        /// worktree nested at `.claude/worktrees/<name>` is another checkout, and
        /// an agent's server there is not the project's own.
        public let excludedDirectories: [String]

        public init(
            directory: String,
            ownUID: uid_t,
            ownedGroups: Set<pid_t>,
            excludedPorts: Set<Int>,
            excludedDirectories: [String] = []
        ) {
            self.directory = directory
            self.ownUID = ownUID
            self.ownedGroups = ownedGroups
            self.excludedPorts = excludedPorts
            self.excludedDirectories = excludedDirectories
        }
    }

    /// - Parameter processGroup: Group of a pid, read only for listeners that
    ///   survive the cheaper checks.
    /// - Returns: Each distinct listener, lowest port first. IPv4 wins ties.
    public static func servers(
        sockets: [ListeningSocket],
        tree: ProcessTree,
        scope: Scope,
        processGroup: (pid_t) -> pid_t?
    ) -> [ExistingServer] {
        var found: Set<ExistingServer> = []
        for socket in sockets
        where socket.isLocallyReachable && Service.isRoutablePort(socket.port) && socket.port < PortDiscovery.ephemeralFloor
            && !PortDiscovery.debuggerPorts.contains(socket.port) && !scope.excludedPorts.contains(socket.port) {
            guard let process = tree.process(socket.pid), process.uid == scope.ownUID,
                  isInside(scope, of: process, tree: tree)
            else { continue }
            if let group = processGroup(socket.pid), scope.ownedGroups.contains(group) { continue }
            found.insert(ExistingServer(
                pid: process.pid, port: socket.port, executableName: process.executableName, family: socket.family,
                processIdentity: process.startTime.map { _ in process.identity }
            ))
        }
        return found.sorted {
            if $0.port != $1.port { return $0.port < $1.port }
            if $0.family != $1.family { return $0.family == .ipv4 }
            return $0.pid < $1.pid
        }
    }

    /// Keep the ranking from the scan while preserving the family and process that answered.
    public static func preferred(from servers: [ExistingServer], confirmed: Set<ExistingServer>) -> ExistingServer? {
        servers.first(where: confirmed.contains)
    }

    /// The listener's own cwd first, then its ancestors', nearest first. `pnpm`
    /// is what ran in the project and the `node` under it is what listens.
    /// Stops at a shell or a terminal, whose cwd is the user's session and says
    /// nothing about which project a server belongs to.
    private static func isInside(_ scope: Scope, of listener: ProcessSnapshot, tree: ProcessTree) -> Bool {
        if let verdict = verdict(scope, listener.workingDirectory) { return verdict }
        for ancestor in tree.ancestors(of: listener.pid) {
            if ProcessRole.of(ancestor) == .boundary { return false }
            if let verdict = verdict(scope, ancestor.workingDirectory) { return verdict }
        }
        return false
    }

    /// nil when the path is outside the folder and says nothing either way.
    private static func verdict(_ scope: Scope, _ path: String?) -> Bool? {
        if scope.excludedDirectories.contains(where: { contains($0, path) }) { return false }
        return contains(scope.directory, path) ? true : nil
    }

    private static func contains(_ directory: String, _ path: String?) -> Bool {
        guard let path else { return false }
        return path == directory || path.hasPrefix(directory + "/")
    }
}
