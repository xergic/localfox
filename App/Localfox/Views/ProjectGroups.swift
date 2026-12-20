import LocalfoxKit
import SwiftUI
import UniformTypeIdentifiers

struct ProjectGroupHeader: View {
    let group: ProjectLayout.Group
    let count: Int
    var searching = false

    @Environment(AppState.self) private var state

    var body: some View {
        let collapsed = group.isCollapsed
        Button {
            state.toggleGroup(group.id)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 11)
                Image(systemName: "folder")
                    .foregroundStyle(Theme.accentText)
                Text(group.name)
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(String(count)).monospacedDigit()
            }
            .font(.system(size: 12))
            .foregroundStyle(Theme.secondaryText)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(AppControlStyle())
        .disabled(searching)
        .accessibilityLabel(group.name)
        .accessibilityValue(collapsed ? "Collapsed" : "Expanded")
    }
}

enum SidebarDrag: Codable, Transferable {
    case project(UUID)
    case group(UUID)

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "net.kandera.localfox.sidebar-item"))
            .visibility(.ownProcess)
    }
}

/// A project dropped on a header joins that section. The two halves of a row
/// insert before or after it, including at the end of the last group.
struct SidebarDrop: ViewModifier {
    let section: ProjectLayout.Section
    var projectID: UUID?

    @Environment(AppState.self) private var state
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .background(targeted ? Theme.accent.opacity(0.16) : .clear, in: .row)
            .dropDestination(for: SidebarDrag.self) { items, point in
                guard let item = items.first else { return false }
                switch item {
                case let .project(id):
                    guard projectID != id else { return false }
                    state.preferences.projectLayout.moveProject(
                        id, to: section, relativeTo: projectID, below: point.y >= 15, in: state.projects
                    )
                case let .group(id):
                    guard case let .group(target) = section, id != target else { return false }
                    state.preferences.projectLayout.moveGroup(id, relativeTo: target, below: projectID != nil || point.y >= 14)
                }
                return true
            } isTargeted: {
                targeted = $0
            }
    }
}
