import Foundation

/// A user's presentation of the project store. Pinning temporarily overrides membership.
public struct ProjectLayout: Codable, Equatable, Sendable {
    public struct Group: Identifiable, Codable, Equatable, Sendable {
        public let id: UUID
        public var name: String
        public var isCollapsed = false

        public init(id: UUID = UUID(), name: String) {
            self.id = id
            self.name = name
        }
    }

    public enum Section: Hashable, Sendable {
        case pinned
        case ungrouped
        case group(UUID)
    }

    public struct SectionContent: Identifiable, Sendable {
        public let id: Section
        public let group: Group?
        public let projects: [Project]
    }

    public var groups: [Group] = []
    public var pinned: Set<UUID>
    private var order: [UUID] = []
    private var membership: [UUID: UUID] = [:]

    public init(pinned: Set<UUID> = []) {
        self.pinned = pinned
    }

    public func section(for id: UUID) -> Section {
        if pinned.contains(id) { return .pinned }
        if let group = membership[id] { return .group(group) }
        return .ungrouped
    }

    /// Keep newly added projects in store order until the user positions them.
    private func ordered(_ projects: [Project]) -> [Project] {
        guard !order.isEmpty else { return projects }
        let known = Dictionary(projects.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let positioned = Set(order)
        return order.compactMap { known[$0] } + projects.filter { !positioned.contains($0.id) }
    }

    public func sections(for projects: [Project]) -> [SectionContent] {
        let bySection = Dictionary(grouping: ordered(projects)) { section(for: $0.id) }
        let sections: [(Section, Group?)] = [(.pinned, nil), (.ungrouped, nil)] + groups.map { (.group($0.id), $0) }
        return sections.map { id, group in SectionContent(id: id, group: group, projects: bySection[id] ?? []) }
    }

    public mutating func moveProject(
        _ id: UUID, to destination: Section, relativeTo target: UUID? = nil, below: Bool = false, in projects: [Project]
    ) {
        guard id != target, projects.contains(where: { $0.id == id }) else { return }
        if case let .group(groupID) = destination {
            guard let index = groups.firstIndex(where: { $0.id == groupID }) else { return }
            groups[index].isCollapsed = false
            membership[id] = groupID
        } else if destination == .ungrouped {
            membership[id] = nil
        }
        if destination == .pinned { pinned.insert(id) } else { pinned.remove(id) }

        order = ordered(projects).map(\.id).filter { $0 != id }
        let index = target.flatMap { order.firstIndex(of: $0) }
        order.insert(id, at: index.map { below ? $0 + 1 : $0 } ?? order.endIndex)
    }

    public mutating func moveGroup(_ id: UUID, relativeTo target: UUID, below: Bool) {
        guard id != target, let source = groups.firstIndex(where: { $0.id == id }),
            let destination = groups.firstIndex(where: { $0.id == target })
        else { return }
        let group = groups.remove(at: source)
        let index = destination - (source < destination ? 1 : 0)
        groups.insert(group, at: below ? index + 1 : index)
    }

    public mutating func removeGroup(_ id: UUID) {
        groups.removeAll { $0.id == id }
        membership = membership.filter { $0.value != id }
    }

    public mutating func removeProject(_ id: UUID) {
        pinned.remove(id)
        membership[id] = nil
        order.removeAll { $0 == id }
    }
}
