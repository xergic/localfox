import Foundation
import Testing
@testable import LocalfoxKit

@Suite("project organization")
struct ProjectLayoutTests {
    private let app = Project(name: "App", directory: nil)
    private let docs = Project(name: "Docs", directory: nil)
    private let api = Project(name: "API", directory: nil)
    private var projects: [Project] { [app, docs, api] }

    @Test("existing pins stay first, new projects append, and each project appears once")
    func ordering() {
        var layout = ProjectLayout(pinned: [docs.id])
        #expect(layout.sections(for: projects).flatMap(\.projects) == [docs, app, api])
        layout.moveProject(api.id, to: .ungrouped, relativeTo: app.id, in: projects)
        let added = Project(name: "Tools", directory: nil)
        #expect(layout.sections(for: projects + [added]).flatMap(\.projects) == [docs, api, app, added])
        layout.moveProject(app.id, to: .pinned, relativeTo: docs.id, in: projects)
        #expect(layout.sections(for: projects).flatMap(\.projects) == [app, docs, api])
        layout.removeProject(app.id)
        #expect(layout.sections(for: [api, docs]).flatMap(\.projects) == [docs, api])
        #expect(!layout.pinned.contains(app.id))
    }

    @Test("moving groups and members survives a relaunch, collapse never removes dashboard results")
    func groups() throws {
        var layout = ProjectLayout()
        let work = ProjectLayout.Group(name: "Work")
        let personal = ProjectLayout.Group(name: "Personal")
        layout.groups = [work, personal]
        layout.moveProject(app.id, to: .group(work.id), in: projects)
        layout.moveProject(docs.id, to: .group(personal.id), in: projects)
        layout.moveProject(api.id, to: .group(work.id), relativeTo: app.id, in: projects)
        layout.moveGroup(personal.id, relativeTo: work.id, below: false)
        layout.groups[1].isCollapsed = true
        let restored = try JSONDecoder().decode(ProjectLayout.self, from: JSONEncoder().encode(layout))
        #expect(restored == layout)
        #expect(restored.sections(for: projects).flatMap(\.projects) == [docs, api, app])
        layout.moveProject(docs.id, to: .group(work.id), in: projects)
        #expect(!layout.groups[1].isCollapsed)
        #expect(layout.sections(for: projects).last?.projects == [api, app, docs])
    }

    @Test("dropping above and below a row works in either direction and self-drops do nothing")
    func dropPositions() {
        var layout = ProjectLayout()
        layout.moveProject(app.id, to: .ungrouped, relativeTo: docs.id, below: true, in: projects)
        #expect(layout.sections(for: projects).flatMap(\.projects) == [docs, app, api])
        layout.moveProject(api.id, to: .ungrouped, relativeTo: docs.id, below: true, in: projects)
        layout.moveProject(docs.id, to: .ungrouped, relativeTo: docs.id, below: true, in: projects)
        #expect(layout.sections(for: projects).flatMap(\.projects) == [docs, api, app])

        let first = ProjectLayout.Group(name: "First")
        let second = ProjectLayout.Group(name: "Second")
        let last = ProjectLayout.Group(name: "Last")
        layout.groups = [first, second, last]
        layout.moveGroup(first.id, relativeTo: last.id, below: true)
        #expect(layout.groups == [second, last, first])
        layout.moveGroup(first.id, relativeTo: second.id, below: false)
        #expect(layout.groups == [first, second, last])
    }

    @Test("unpin restores membership and removing a group keeps the projects")
    func unpin() {
        var layout = ProjectLayout()
        let group = ProjectLayout.Group(name: "Team")
        layout.groups = [group]
        layout.moveProject(api.id, to: .group(group.id), in: projects)
        layout.pinned.insert(api.id)
        #expect(layout.sections(for: projects).flatMap(\.projects) == [api, app, docs])
        layout.pinned.remove(api.id)
        #expect(layout.section(for: api.id) == .group(group.id))
        layout.removeGroup(group.id)
        #expect(layout.section(for: api.id) == .ungrouped)
        #expect(layout.sections(for: projects).flatMap(\.projects) == projects)
    }
}
