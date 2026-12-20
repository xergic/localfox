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
        case .stopped: "Stopped"
        case .starting: "Starting"
        case .stillStarting: "Still starting"
        case let .running(_, port, _): ":\(port)"
        case .stopping: "Stopping"
        case .waiting: "Waiting"
        case .failed: "Failed"
        }
    }

    /// A word in every state, for a place where the port has its own row.
    var title: String {
        isRunning ? "Running" : label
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
