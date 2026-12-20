import Foundation

public enum PackageManager: String, Codable, Sendable, CaseIterable {
    case pnpm
    case bun
    case yarn
    case npm

    static let lockfileNames = ["pnpm-lock.yaml", "bun.lock", "bun.lockb", "yarn.lock", "package-lock.json"]
}

public struct PackageManagerResolution: Hashable, Sendable {
    public let packageManager: PackageManager
    public let reason: String

    public init(packageManager: PackageManager, reason: String) {
        self.packageManager = packageManager
        self.reason = reason
    }
}

public struct PackageManagerDetector: Sendable {
    private let fileSystem: any FileSystemReading

    public init(fileSystem: any FileSystemReading = RealFileSystem()) {
        self.fileSystem = fileSystem
    }

    public func resolve(in directory: URL) -> PackageManagerResolution {
        let ancestors = ancestors(of: directory)
        for ancestor in ancestors {
            if let field = packageManagerField(in: ancestor),
               let manager = declaredManager(field) {
                return PackageManagerResolution(packageManager: manager, reason: "packageManager: \(field)")
            }
        }

        for ancestor in ancestors {
            guard let entries = try? fileSystem.contentsOfDirectory(at: ancestor) else { continue }
            for lockfile in PackageManager.lockfileNames where entries.contains(lockfile) {
                return PackageManagerResolution(packageManager: manager(for: lockfile), reason: lockfile)
            }
        }
        return PackageManagerResolution(
            packageManager: .npm,
            reason: String(
                localized: "default",
                comment: "Package manager detection reason shown in Add Project when no lockfile is found"
            )
        )
    }

    /// Independent repositories can use different managers under the same parent.
    func manager(for child: DirectoryContext, fallback: PackageManager) -> PackageManager {
        if let field = child.packageManagerField, let declared = declaredManager(field) { return declared }
        if let lockfile = PackageManager.lockfileNames.first(where: child.lockfiles.contains) {
            return manager(for: lockfile)
        }
        return fallback
    }

    private func declaredManager(_ field: String) -> PackageManager? {
        PackageManager(rawValue: String(field.prefix { $0 != "@" }))
    }

    public func detect(in directory: URL) -> PackageManagerResolution {
        resolve(in: directory)
    }

    private func packageManagerField(in directory: URL) -> String? {
        guard let data = try? fileSystem.data(at: directory.appendingPathComponent("package.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return json["packageManager"] as? String
    }

    /// Visible to tests so the root stop condition can be checked directly.
    ///
    /// Stops at "/" rather than trusting the parent to repeat itself. A URL that
    /// came from `NSOpenPanel` keeps its `NSURL` bridge, whose
    /// `deletingLastPathComponent` answers "/.." at the root and grows a new
    /// "/.." on every turn, so the parent is never equal and the walk never ends.
    func ancestors(of directory: URL) -> [URL] {
        var result: [URL] = []
        var current = directory.standardizedFileURL
        while true {
            result.append(current)
            guard current.path != "/" else { return result }
            let parent = current.deletingLastPathComponent()
            guard parent.path != current.path else { return result }
            current = parent
        }
    }

    private func manager(for lockfile: String) -> PackageManager {
        switch lockfile {
        case "pnpm-lock.yaml": .pnpm
        case "bun.lock", "bun.lockb": .bun
        case "yarn.lock": .yarn
        default: .npm
        }
    }
}
