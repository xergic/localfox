import LocalfoxKit
import SwiftUI

extension ServiceStatus {
    var tint: Color {
        switch self {
        case .running: Theme.success
        case .starting, .stillStarting, .stopping: Theme.accentText
        case .failed: Theme.danger
        case .stopped: Theme.secondaryText
        case .waiting: Theme.secondaryText
        }
    }

    var label: String {
        switch self {
        case .stopped: String(localized: "Stopped", comment: "Service status label")
        case .starting: String(localized: "Starting", comment: "Service status label")
        case .stillStarting: String(localized: "Still starting", comment: "Service status label for a slow start")
        case let .running(_, port, _): ":\(port)"
        case .stopping: String(localized: "Stopping", comment: "Service status label")
        case .waiting: String(localized: "Waiting", comment: "Service status label for a port route waiting for its port")
        case .failed: String(localized: "Failed", comment: "Service status label")
        }
    }

    /// A word in every state, for a place where the port has its own row.
    var title: String {
        isRunning ? String(localized: "Running", comment: "Service status label") : label
    }

    /// Beside the label of a status that has no port to show.
    var symbol: String? {
        switch self {
        case .stopped: "stop.fill"
        case .waiting: "clock"
        case .failed: "exclamationmark.triangle"
        case .starting, .stillStarting, .running, .stopping: nil
        }
    }

    var isWaiting: Bool {
        if case .waiting = self { return true }
        return false
    }
}
