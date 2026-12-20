import Foundation
import LocalfoxKit
import Observation
import ServiceManagement

@MainActor
@Observable
final class HelperClient {
    private(set) var state: HelperState
    private(set) var lastError: String?

    @ObservationIgnored private var connection: ManagedXPCConnection?
    @ObservationIgnored private var connectionID: UUID?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var hasAutoReinstalled = false

    init() {
        state = Self.registeredState(for: SMAppService.daemon(plistName: HelperIdentity.plistName).status)
    }

    #if DEBUG
    /// Snapshot only. Never registers or connects, so a fixture can claim a
    /// helper this machine has not approved.
    init(fixture state: HelperState) {
        self.state = state
    }
    #endif

    func install() async {
        if let blocker = HelperIdentity.registrationBlocker() {
            assignError(blocker.message)
            await refresh()
            assignError(blocker.message)
            return
        }
        var failureMessage: String?
        do {
            try service.register()
            assignError(nil)
        } catch where Self.isAlreadyRegistered(error) {
            // A registration left behind by a differently signed build: deleting
            // the app does not remove it, and launchd then kills the new helper
            // for a launch constraint recorded from the old signature. Only
            // Reinstall clears it, and this state offers no Reinstall button.
            await reinstall()
            return
        } catch {
            // swiftlint:disable:next line_length
            failureMessage = String(localized: "Localfox could not register its helper. Move Localfox to Applications, then try again. \(error.localizedDescription)", comment: "Error when SMAppService.register fails; placeholder is the system error")
            assignError(failureMessage)
        }
        await refresh()
        // The same leftover, when macOS accepted the registration without
        // complaint and still reports nothing registered.
        if failureMessage == nil, state == .notRegistered {
            await reinstall()
            return
        }
        if let failureMessage { assignError(failureMessage) }
    }

    func uninstall() async {
        var failureMessage: String?
        do {
            try await service.unregister()
            assignError(nil)
        } catch {
            // swiftlint:disable:next line_length
            failureMessage = String(localized: "Localfox could not remove its helper. Quit and reopen Localfox, then try again. \(error.localizedDescription)", comment: "Error when SMAppService.unregister fails; placeholder is the system error")
            assignError(failureMessage)
        }
        tearDownConnection()
        await refresh()
        if let failureMessage { assignError(failureMessage) }
    }

    func reinstall() async {
        if let blocker = HelperIdentity.registrationBlocker() {
            assignError(blocker.message)
            await refresh()
            assignError(blocker.message)
            return
        }
        let failureMessage = await reregister()
        assignError(failureMessage)
        await refresh()
        if let failureMessage { assignError(failureMessage) }
    }

    /// Returns the failure message, or nil when launchd accepted the new registration.
    private func reregister() async -> String? {
        do {
            try await service.unregister()
            tearDownConnection()
            try service.register()
            return nil
        } catch {
            // swiftlint:disable:next line_length
            return String(localized: "Localfox could not reinstall its helper. Open Login Items in System Settings, remove any pending Localfox approval, then try again. \(error.localizedDescription)", comment: "Error when unregistering and re-registering the helper fails; placeholder is the system error")
        }
    }

    func openApproval() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// Every caller shares one check. The popover and the dashboard both refresh
    /// as they appear, and two checks over one connection tear down each other's
    /// pings. The task is unstructured so a popover closing mid-check cannot
    /// cancel a helper replacement halfway.
    func refresh() async {
        if let refreshTask { return await refreshTask.value }
        let task = Task {
            await performRefresh()
            refreshTask = nil
        }
        refreshTask = task
        await task.value
    }

    private func performRefresh() async {
        switch service.status {
        case .notRegistered, .notFound:
            tearDownConnection()
            assignState(.notRegistered)
        case .requiresApproval:
            tearDownConnection()
            assignState(.requiresApproval)
        case .enabled:
            await connectToCurrentHelper()
            if !state.canServe { await reinstallOnce() }
        @unknown default:
            tearDownConnection()
            assignState(.notRegistered)
            assignError(String(
                localized: "macOS returned an unknown helper status. Update macOS, then reopen Localfox.",
                comment: "Error when SMAppService returns an unrecognized status value"
            ))
        }
    }

    private func connectToCurrentHelper() async {
        do {
            var response = try await ping()
            let expectedVersion = Self.appVersion
            if response.version != expectedVersion, let replaced = await replaceOutdatedHelper() {
                response = replaced
            }
            guard response.version == expectedVersion else {
                assignState(.versionMismatch(expected: expectedVersion, found: response.version))
                return
            }
            assignState(.ready(version: response.version, caddyRunning: response.caddyRunning))
        } catch {
            assignState(.enabledButUnreachable)
            // The XPC rejection reason is the single most useful diagnostic
            // here, and discarding it leaves the wall saying "Not responding"
            // with nothing to act on.
            assignError(Self.unreachableMessage(error))
        }
    }

    /// What Reinstall Helper does, done once per launch without the click.
    ///
    /// After an update launchd keeps the old helper running, and when it cannot
    /// be retired (it refuses the new app, or its replacement never answers)
    /// re-registering is the only thing that swaps it.
    private func reinstallOnce() async {
        guard !hasAutoReinstalled, HelperIdentity.registrationBlocker() == nil else { return }
        hasAutoReinstalled = true
        if let failureMessage = await reregister() {
            assignError(failureMessage)
            return
        }
        await performRefresh()
    }

    func ping() async throws -> (version: String, caddyRunning: Bool) {
        try await call(operation: .checkHelper) { proxy, reply in
            proxy.ping { version, caddyRunning in
                reply.resume(returning: (version, caddyRunning))
            }
        }
    }

    /// Swaps the helper launchd kept serving across an upgrade for the one in this bundle.
    ///
    /// Returns nil when the helper predates `retire` or the new one never answers,
    /// which leaves the version mismatch and Reinstall Helper as the way out.
    private func replaceOutdatedHelper() async -> (version: String, caddyRunning: Bool)? {
        do {
            try await call(operation: .replaceOutdatedHelper) { proxy, reply in
                proxy.retire { message in
                    reply.resumeHelperResult(message)
                }
            }
        } catch {
            return nil
        }

        // The old process keeps answering until it exits, and launchd throttles
        // a relaunch to its 10 second ThrottleInterval, so poll past that.
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        while ContinuousClock.now < deadline {
            // A fresh connection each time, so a handler from the exiting
            // process cannot mark the new one unreachable after it answers.
            tearDownConnection()
            try? await Task.sleep(for: .milliseconds(250))
            if let response = try? await ping(), response.version == Self.appVersion {
                return response
            }
        }
        return nil
    }

    func setRoutes(_ routes: [ProxyRoute], recordsRequests: Bool) async throws {
        let encodedRoutes: Data
        do {
            encodedRoutes = try JSONEncoder().encode(routes)
        } catch {
            throw HelperClientError.request(String(
                localized: "Localfox could not prepare the proxy routes. Remove and re-add the affected service, then try again.",
                comment: "Error when encoding proxy routes before sending them to the helper fails"
            ))
        }

        try await call(operation: .updateProxyRoutes) { proxy, reply in
            proxy.setRoutes(encodedRoutes, recordsRequests: recordsRequests) { message in
                reply.resumeHelperResult(message)
            }
        }
        if case let .ready(version, _) = state {
            assignState(.ready(version: version, caddyRunning: true))
        }
    }

    func setUpstream(routeID: String, port: Int) async throws {
        try await call(operation: .updateServicePort) { proxy, reply in
            proxy.setUpstream(routeID: routeID, port: port) { message in
                reply.resumeHelperResult(message)
            }
        }
    }

    func stopProxy() async throws {
        try await call(operation: .stopProxy) { proxy, reply in
            proxy.stopProxy { message in
                reply.resumeHelperResult(message)
            }
        }
    }

    func regenerateRootCA(fingerprint: String) async throws {
        try await call(operation: .replaceExpiredCertificate) { proxy, reply in
            proxy.regenerateRootCA(fingerprint) { reply.resumeHelperResult($0) }
        }
    }

    func exportRootCA() async throws -> Data? {
        try await call(operation: .readCertificate) { proxy, reply in
            proxy.exportRootCA { data, message in
                if let message {
                    reply.resume(throwing: HelperClientError.helper(operation: .readCertificate, message: message))
                } else {
                    reply.resume(returning: data)
                }
            }
        }
    }

    func caddyLog(lines: Int) async throws -> String {
        try await call(operation: .readProxyLog) { proxy, reply in
            proxy.caddyLog(lines: lines) { log in
                reply.resume(returning: log)
            }
        }
    }

    func accessLog(host: String, lines: Int) async throws -> String {
        try await call(operation: .readRequestLog) { proxy, reply in
            proxy.accessLog(host: host, lines: lines) { log in
                reply.resume(returning: log)
            }
        }
    }

    func disconnect() {
        tearDownConnection()
    }

    private var service: SMAppService {
        SMAppService.daemon(plistName: HelperIdentity.plistName)
    }

    /// `invoke` is `@Sendable` so that neither it nor the reply block it installs
    /// inherits this class's main actor isolation. `NSXPCConnection` runs both on
    /// its own queue, and a main actor isolated closure called from there traps
    /// in `dispatch_assert_queue` and takes the app down with it.
    private func call<Value>(
        operation: HelperOperation,
        invoke: @Sendable (LocalfoxHelperProtocol, OneShotContinuation<Value>) -> Void
    ) async throws -> Value {
        do {
            let value: Value = try await withCheckedThrowingContinuation { continuation in
                let reply = OneShotContinuation(continuation, operation: operation)
                let proxyObject = activeConnection.remoteObjectProxyWithErrorHandler { @Sendable error in
                    reply.resume(throwing: HelperClientError.transport(operation: operation, underlying: error))
                }
                guard let proxy = proxyObject as? LocalfoxHelperProtocol else {
                    reply.resume(throwing: HelperClientError.invalidProxy(operation: operation))
                    return
                }
                invoke(proxy, reply)
            }
            assignError(nil)
            return value
        } catch {
            assignError(Self.message(for: error))
            throw error
        }
    }

    private var activeConnection: NSXPCConnection {
        if let connection { return connection.value }

        let xpcConnection = NSXPCConnection(
            machServiceName: HelperIdentity.machServiceName,
            options: .privileged
        )
        let id = UUID()
        xpcConnection.remoteObjectInterface = NSXPCInterface(with: LocalfoxHelperProtocol.self)
        xpcConnection.invalidationHandler = { [weak self] in
            Task { @MainActor [weak self] in
                self?.connectionEnded(id: id, wasInterrupted: false)
            }
        }
        xpcConnection.interruptionHandler = { [weak self] in
            Task { @MainActor [weak self] in
                self?.connectionEnded(id: id, wasInterrupted: true)
            }
        }
        xpcConnection.resume()
        connection = ManagedXPCConnection(xpcConnection)
        connectionID = id
        return xpcConnection
    }

    private func connectionEnded(id: UUID, wasInterrupted: Bool) {
        guard connectionID == id else { return }
        connection?.value.invalidationHandler = nil
        connection?.value.interruptionHandler = nil
        if wasInterrupted {
            connection?.value.invalidate()
        }
        connection = nil
        connectionID = nil
        if service.status == .enabled {
            assignState(.enabledButUnreachable)
            // swiftlint:disable:next line_length
            assignError(String(localized: "The privileged helper stopped responding. Reinstall the helper, then approve Localfox in Login Items if macOS asks.", comment: "Error when the XPC connection to the helper is interrupted or invalidated"))
        }
    }

    private func tearDownConnection() {
        connection?.value.invalidationHandler = nil
        connection?.value.interruptionHandler = nil
        connection?.value.invalidate()
        connection = nil
        connectionID = nil
    }

    private func assignState(_ value: HelperState) {
        guard state != value else { return }
        state = value
    }

    private func assignError(_ value: String?) {
        guard lastError != value else { return }
        lastError = value
    }

    private static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
    }

    private static func registeredState(for status: SMAppService.Status) -> HelperState {
        switch status {
        case .notRegistered, .notFound: .notRegistered
        case .requiresApproval: .requiresApproval
        case .enabled: .enabledButUnreachable
        @unknown default: .notRegistered
        }
    }

    private static func isAlreadyRegistered(_ error: any Error) -> Bool {
        let error = error as NSError
        return error.domain == SMAppServiceErrorDomain && error.code == kSMErrorAlreadyRegistered
    }

    /// A registered-but-silent helper is almost always a stale copy launchd is
    /// still serving, or a build whose Team ID the helper refuses. Naming the
    /// likely cause beats repeating the XPC error on its own.
    private static func unreachableMessage(_ error: any Error) -> String {
        if let blocker = HelperIdentity.registrationBlocker() { return blocker.message }
        // swiftlint:disable:next line_length
        return String(localized: "The helper is registered but not answering. Use Reinstall Helper to replace the copy launchd is still holding. \(message(for: error))", comment: "Error when the helper is enabled in launchd but unreachable over XPC")
    }

    private static func message(for error: any Error) -> String {
        if let localizedError = error as? any LocalizedError,
           let description = localizedError.errorDescription {
            return description
        }
        return String(
            localized: "Localfox could not contact its privileged helper. Reinstall the helper, then try again.",
            comment: "Fallback error when contacting the privileged helper fails"
        )
    }
}

private enum HelperOperation: Sendable {
    case checkHelper, replaceOutdatedHelper, updateProxyRoutes, updateServicePort
    case stopProxy, replaceExpiredCertificate, readCertificate, readProxyLog, readRequestLog

    func helperError(_ message: String) -> String {
        switch self {
        case .checkHelper:
            String(localized: "The helper could not check the helper: \(message)\nCheck the Localfox diagnostics, then try again.")
        case .replaceOutdatedHelper:
            // swiftlint:disable:next line_length
            String(localized: "The helper could not replace the outdated helper: \(message)\nCheck the Localfox diagnostics, then try again.")
        case .updateProxyRoutes:
            String(localized: "The helper could not update proxy routes: \(message)\nCheck the Localfox diagnostics, then try again.")
        case .updateServicePort:
            String(localized: "The helper could not update the service port: \(message)\nCheck the Localfox diagnostics, then try again.")
        case .stopProxy:
            String(localized: "The helper could not stop the HTTPS proxy: \(message)\nCheck the Localfox diagnostics, then try again.")
        case .replaceExpiredCertificate:
            // swiftlint:disable:next line_length
            String(localized: "The helper could not replace the expired Localfox certificate: \(message)\nCheck the Localfox diagnostics, then try again.")
        case .readCertificate:
            // swiftlint:disable:next line_length
            String(localized: "The helper could not read the Localfox certificate: \(message)\nCheck the Localfox diagnostics, then try again.")
        case .readProxyLog:
            String(localized: "The helper could not read the proxy log: \(message)\nCheck the Localfox diagnostics, then try again.")
        case .readRequestLog:
            String(localized: "The helper could not read the request log: \(message)\nCheck the Localfox diagnostics, then try again.")
        }
    }

    var invalidProxyError: String {
        switch self {
        case .checkHelper:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not check the helper because the helper returned an invalid connection. Reinstall the helper, then try again.")
        case .replaceOutdatedHelper:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not replace the outdated helper because the helper returned an invalid connection. Reinstall the helper, then try again.")
        case .updateProxyRoutes:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not update proxy routes because the helper returned an invalid connection. Reinstall the helper, then try again.")
        case .updateServicePort:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not update the service port because the helper returned an invalid connection. Reinstall the helper, then try again.")
        case .stopProxy:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not stop the HTTPS proxy because the helper returned an invalid connection. Reinstall the helper, then try again.")
        case .replaceExpiredCertificate:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not replace the expired Localfox certificate because the helper returned an invalid connection. Reinstall the helper, then try again.")
        case .readCertificate:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not read the Localfox certificate because the helper returned an invalid connection. Reinstall the helper, then try again.")
        case .readProxyLog:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not read the proxy log because the helper returned an invalid connection. Reinstall the helper, then try again.")
        case .readRequestLog:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not read the request log because the helper returned an invalid connection. Reinstall the helper, then try again.")
        }
    }

    func transportError(_ underlying: String) -> String {
        switch self {
        case .checkHelper:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not check the helper because the privileged helper stopped responding. Reinstall the helper, then try again. \(underlying)")
        case .replaceOutdatedHelper:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not replace the outdated helper because the privileged helper stopped responding. Reinstall the helper, then try again. \(underlying)")
        case .updateProxyRoutes:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not update proxy routes because the privileged helper stopped responding. Reinstall the helper, then try again. \(underlying)")
        case .updateServicePort:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not update the service port because the privileged helper stopped responding. Reinstall the helper, then try again. \(underlying)")
        case .stopProxy:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not stop the HTTPS proxy because the privileged helper stopped responding. Reinstall the helper, then try again. \(underlying)")
        case .replaceExpiredCertificate:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not replace the expired Localfox certificate because the privileged helper stopped responding. Reinstall the helper, then try again. \(underlying)")
        case .readCertificate:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not read the Localfox certificate because the privileged helper stopped responding. Reinstall the helper, then try again. \(underlying)")
        case .readProxyLog:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not read the proxy log because the privileged helper stopped responding. Reinstall the helper, then try again. \(underlying)")
        case .readRequestLog:
            // swiftlint:disable:next line_length
            String(localized: "Localfox could not read the request log because the privileged helper stopped responding. Reinstall the helper, then try again. \(underlying)")
        }
    }
}

private final class ManagedXPCConnection: @unchecked Sendable {
    let value: NSXPCConnection

    init(_ value: NSXPCConnection) {
        self.value = value
    }

    deinit {
        value.invalidationHandler = nil
        value.interruptionHandler = nil
        value.invalidate()
    }
}

private enum HelperClientError: LocalizedError {
    case helper(operation: HelperOperation, message: String)
    case invalidProxy(operation: HelperOperation)
    case request(String)
    case transport(operation: HelperOperation, underlying: any Error)

    var errorDescription: String? {
        switch self {
        case let .helper(operation, message): operation.helperError(message)
        case let .invalidProxy(operation): operation.invalidProxyError
        case let .request(message): message
        case let .transport(operation, underlying): operation.transportError(underlying.localizedDescription)
        }
    }
}

private final class OneShotContinuation<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, any Error>?
    private let operation: HelperOperation

    init(_ continuation: CheckedContinuation<Value, any Error>, operation: HelperOperation) {
        self.continuation = continuation
        self.operation = operation
    }

    func resume(returning value: sending Value) {
        take()?.resume(returning: value)
    }

    func resume(throwing error: any Error) {
        take()?.resume(throwing: error)
    }

    func resumeHelperResult(_ message: String?) where Value == Void {
        if let message {
            resume(throwing: HelperClientError.helper(operation: operation, message: message))
        } else {
            resume(returning: ())
        }
    }

    private func take() -> CheckedContinuation<Value, any Error>? {
        lock.withLock {
            defer { continuation = nil }
            return continuation
        }
    }
}
