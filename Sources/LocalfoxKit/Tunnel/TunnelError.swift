import Foundation

/// Why a share did not open, in words the user can act on.
///
/// One type for all three tunnel kinds, because they land in the same
/// `TunnelStatus.failed` and the interface shows whichever came back.
public enum TunnelError: Error, Equatable, Sendable, LocalizedError {
    case binaryMissing(path: String)
    case spawnFailed(String)
    case noURL(log: String)
    case neverRegistered(log: String)
    case reported(String)
    case sshFailed(String)
    case sshUnreachable(url: URL, log: String)

    public var errorDescription: String? {
        switch self {
        case let .binaryMissing(path):
            String(
                localized: "The bundled cloudflared binary is missing at \(path). Run `make cloudflared` to fetch it.",
                comment: "Error when the bundled cloudflared executable is missing"
            )
        case let .spawnFailed(reason):
            String(
                localized: "cloudflared could not be started. \(reason)",
                comment: "Error when spawning cloudflared fails; placeholder is the underlying reason"
            )
        case let .noURL(log):
            String(
                localized: "cloudflared started but never printed a public URL.",
                comment: "Error when a quick Cloudflare tunnel fails to emit a public URL; raw log follows on a new line"
            ) + "\n\(log)"
        case let .neverRegistered(log):
            // swiftlint:disable:next line_length
            String(localized: "cloudflared never registered a tunnel connection, so the hostname you configured is not serving. Check that the tunnel token is current and that its public hostname is enabled in Cloudflare.", comment: "Error when a named Cloudflare tunnel never registers; raw log follows on a new line") + "\n\(log)"
        case let .reported(message):
            String(
                localized: "cloudflared failed: \(message)",
                comment: "Error when cloudflared reports a failure; placeholder is the message from cloudflared"
            )
        case let .sshFailed(message):
            String(
                localized: "The SSH tunnel failed. \(message)",
                comment: "Error when an SSH reverse tunnel fails; placeholder is the failure message"
            )
        case let .sshUnreachable(url, log):
            // swiftlint:disable:next line_length
            String(localized: "The SSH tunnel is connected but \(url.absoluteString) does not answer. The remote sshd needs `GatewayPorts yes` for a forward to listen on anything but its own loopback.", comment: "Error when an SSH tunnel connects but the public URL does not respond; raw log follows on a new line") + "\n\(log)"
        }
    }
}
