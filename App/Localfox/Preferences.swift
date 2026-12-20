import Foundation
import LocalfoxKit
import Observation
import OSLog

/// The settings Localfox keeps for itself.
///
/// `UserDefaults` rather than the project store, because none of these is a fact
/// about a project: two are properties of the user's stack, one is whether they
/// have read a warning, and none should travel with a copied project directory.
///
/// One object rather than one per area. Each setting is a `Flag`, so a new one
/// costs a line rather than a class, and the views already read them side by
/// side.
@MainActor
@Observable
final class Preferences {
    /// A `Bool` backed by `UserDefaults`.
    ///
    /// The registered default is what makes this more than a stored property:
    /// `bool(forKey:)` answers false for an absent key, so a setting that ought
    /// to default on would be off for everyone who never opens preferences.
    struct Flag {
        let key: String
        let defaultsTo: Bool
    }

    private enum Key {
        static let rewriteHost = Flag(key: "sharing.rewriteHostHeader", defaultsTo: true)
        // The old warningAccepted key was set by confirming one share, even without opting out.
        static let warnsBeforeSharing = Flag(key: "sharing.warnBeforeSharing", defaultsTo: true)
        static let recordsRequests = Flag(key: "proxy.recordsRequests", defaultsTo: true)
        static let sharesUsageData = Flag(key: "telemetry.sharesUsageData", defaultsTo: true)
        static let notifiesCrashes = Flag(key: "notifications.crashes", defaultsTo: true)
        static let showsVersions = Flag(key: "appearance.showsVersions", defaultsTo: true)
        static let compactRows = Flag(key: "appearance.compactRows", defaultsTo: false)
    }

    private let defaults: UserDefaults

    /// Sends the origin `Host: localhost:<port>` instead of the public name.
    ///
    /// On by default because Vite and Next reject an unknown host outright. Off
    /// is what an app that builds absolute URLs from the header needs: Django's
    /// `ALLOWED_HOSTS`, and any OAuth callback, want the real public name.
    var rewritesHostHeader: Bool { didSet { write(rewritesHostHeader, Key.rewriteHost, oldValue) } }

    /// Ask before every share unless the preference is explicitly switched off.
    var warnsBeforeSharing: Bool { didSet { write(warnsBeforeSharing, Key.warnsBeforeSharing, oldValue) } }

    /// Writes one JSON line per request to the proxy's access log.
    var recordsRequests: Bool { didSet { write(recordsRequests, Key.recordsRequests, oldValue) } }

    /// Sends anonymous usage counts. Applying a change is `Telemetry.setEnabled`.
    var sharesUsageData: Bool { didSet { write(sharesUsageData, Key.sharesUsageData, oldValue) } }

    /// A banner when a service stops without being asked to.
    var notifiesCrashes: Bool { didSet { write(notifiesCrashes, Key.notifiesCrashes, oldValue) } }

    var showsVersions: Bool { didSet { write(showsVersions, Key.showsVersions, oldValue) } }

    /// One line per service in the popover and the dashboard sidebar.
    var compactRows: Bool { didSet { write(compactRows, Key.compactRows, oldValue) } }

    var projectLayout: ProjectLayout {
        didSet {
            guard projectLayout != oldValue else { return }
            do {
                defaults.set(try JSONEncoder().encode(projectLayout), forKey: Self.layoutKey)
            } catch {
                Logger().error("Could not save project layout: \(error.localizedDescription)")
            }
        }
    }
    private static let layoutKey = "projects.layout"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        for flag in [Key.rewriteHost, Key.warnsBeforeSharing, Key.recordsRequests,
                     Key.sharesUsageData, Key.notifiesCrashes, Key.compactRows, Key.showsVersions] {
            defaults.register(defaults: [flag.key: flag.defaultsTo])
        }
        rewritesHostHeader = defaults.bool(forKey: Key.rewriteHost.key)
        warnsBeforeSharing = defaults.bool(forKey: Key.warnsBeforeSharing.key)
        recordsRequests = defaults.bool(forKey: Key.recordsRequests.key)
        sharesUsageData = defaults.bool(forKey: Key.sharesUsageData.key)
        notifiesCrashes = defaults.bool(forKey: Key.notifiesCrashes.key)
        showsVersions = defaults.bool(forKey: Key.showsVersions.key)
        compactRows = defaults.bool(forKey: Key.compactRows.key)
        projectLayout = Self.readLayout(from: defaults)
    }

    private static func readLayout(from defaults: UserDefaults) -> ProjectLayout {
        if let data = defaults.data(forKey: layoutKey) {
            do {
                return try JSONDecoder().decode(ProjectLayout.self, from: data)
            } catch {
                Logger().error("Could not load project layout: \(error.localizedDescription)")
            }
        }
        let pinned = defaults.stringArray(forKey: "projects.pinned") ?? []
        return ProjectLayout(pinned: Set(pinned.compactMap(UUID.init(uuidString:))))
    }

    private func write(_ value: Bool, _ flag: Flag, _ oldValue: Bool) {
        guard value != oldValue else { return }
        defaults.set(value, forKey: flag.key)
    }
}
