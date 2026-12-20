import Foundation
import LocalfoxKit

/// What the dashboard sidebar has selected.
enum DashboardScope: Hashable {
    case all
    case running
    case attention
    case shared
    /// The helper and certificate, which have no service to sit under.
    case setup
    case project(UUID)
    case worktree(String)
}

/// A sheet only the dashboard can host: one presented from the popover closes
/// with it when the window resigns key.
enum DashboardSheet: String, Identifiable {
    case general
    case proxy
    case agents
    case about
    case project
    case route

    var id: String { rawValue }
}

/// One table row.
struct ServiceListing: Identifiable {
    let project: Project
    let service: Service
    var checkout: WorktreeCheckout?

    var id: UUID { service.id }
}

@MainActor
extension AppState {
    /// Every service the table can show for this search, before the sidebar
    /// narrows it. The sidebar counts from the same list.
    func listings(matching query: String = "") -> [ServiceListing] {
        listings(in: sections(matching: query))
    }

    func listings(in sections: [ProjectListSection]) -> [ServiceListing] {
        sections.flatMap(\.rows).flatMap { section in
            section.project.services.map { ServiceListing(project: section.project, service: $0) }
                + section.worktrees.flatMap { checkout in
                    checkout.services.map { ServiceListing(project: section.project, service: $0, checkout: checkout) }
                }
        }
    }

    func includes(_ listing: ServiceListing, in scope: DashboardScope, searching: Bool = false) -> Bool {
        let status = status(of: listing.service)
        // An idle worktree stays out of sight until it is asked for, as in the popover.
        if let checkout = listing.checkout, scope != .worktree(checkout.id), !searching, status == .stopped,
           !showsRows(of: checkout), selectedServiceID != listing.id {
            return false
        }
        switch scope {
        case .all: return true
        case .running: return status.isRunning
        case .attention: return needsAttention(listing.service)
        case .shared: return tunnel(of: listing.service) != .off
        case .setup: return false
        case let .project(id): return listing.project.id == id
        case let .worktree(id): return listing.checkout?.id == id
        }
    }

    func needsAttention(_ service: Service) -> Bool {
        if case .failed = tunnel(of: service) { return true }
        switch status(of: service) {
        case .failed: return true
        case .running: return lastResponses.entries[service.id]?.statusClass == .serverError
        default: return false
        }
    }

    var setupReason: String {
        switch helper {
        case .notRegistered: "Install the Localfox helper to enable local HTTPS."
        case .requiresApproval: "Approve the Localfox helper in System Settings to enable local HTTPS."
        case .enabledButUnreachable: "The Localfox helper is not responding."
        case .versionMismatch: "The installed helper needs an update."
        case .ready(_, false): "The local HTTPS proxy is stopped."
        case .ready: "Local HTTPS needs a trusted certificate."
        }
    }
}
