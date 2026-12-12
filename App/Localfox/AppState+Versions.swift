import Foundation
import LocalfoxKit

@MainActor
extension AppState {
    var versionDirectories: Set<URL> {
        guard preferences.showsVersions else { return [] }
        return Set(allServices.compactMap { $0.kind == .command ? $0.directory : nil })
    }

    func version(for service: Service) -> String? {
        guard preferences.showsVersions, service.kind == .command, let directory = service.directory else { return nil }
        return projectVersions[directory]
    }

    /// Resolve once per directory when a surface opens or its projects change.
    /// Search, log updates and hover should never trigger filesystem reads.
    func refreshVersions() async {
        let directories = versionDirectories
        guard !directories.isEmpty else {
            projectVersions = [:]
            return
        }
        let versions = await Task.detached(priority: .utility) {
            let resolver = ProjectResolver()
            var result: [URL: String] = [:]
            for directory in directories {
                if let version = resolver.resolve(serviceDirectory: directory)?.version, !version.isEmpty {
                    result[directory] = version
                }
            }
            return result
        }.value
        guard !Task.isCancelled, directories == versionDirectories else { return }
        projectVersions = versions
    }
}
