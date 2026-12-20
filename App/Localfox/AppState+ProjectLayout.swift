import Foundation
import LocalfoxKit

struct ProjectListSection: Identifiable {
    typealias Row = (project: Project, worktrees: [WorktreeCheckout])

    let id: ProjectLayout.Section
    let group: ProjectLayout.Group?
    let rows: [Row]

    /// The dashboard table always uses all rows, even when the sidebar is collapsed.
    var visibleRows: [Row] { group?.isCollapsed == true ? [] : rows }
}

@MainActor
extension AppState {
    /// Filtering preserves project order and keeps a project's heading for a matching worktree.
    func sections(matching query: String = "") -> [ProjectListSection] {
        let layout = preferences.projectLayout
        let needle = query.trimmingCharacters(in: .whitespaces)
        let port: (Service) -> Int? = { self.status(of: $0).port }
        return layout.sections(for: projects).compactMap { section in
            var group = section.group
            if !needle.isEmpty { group?.isCollapsed = false }
            let showAll = needle.isEmpty || group?.name.localizedCaseInsensitiveContains(needle) == true
            let rows: [ProjectListSection.Row] = section.projects.compactMap { project in
                let trees = worktrees.checkouts(for: project.id)
                if showAll { return (project, trees) }
                let matches = trees.compactMap { $0.matching(needle, port: port) }
                if let shown = [project].matching(needle, port: port).first { return (shown, matches) }
                guard !matches.isEmpty else { return nil }
                var heading = project
                heading.services = []
                return (heading, matches)
            }
            guard !rows.isEmpty || (needle.isEmpty && group != nil) else { return nil }
            return ProjectListSection(id: section.id, group: group, rows: rows)
        }
    }

    func toggleGroup(_ id: UUID) {
        guard let index = preferences.projectLayout.groups.firstIndex(where: { $0.id == id }) else { return }
        preferences.projectLayout.groups[index].isCollapsed.toggle()
    }

    func isPinned(_ project: Project) -> Bool {
        preferences.projectLayout.pinned.contains(project.id)
    }

    func togglePin(_ project: Project) {
        if isPinned(project) {
            preferences.projectLayout.pinned.remove(project.id)
        } else {
            preferences.projectLayout.pinned.insert(project.id)
        }
    }
}
