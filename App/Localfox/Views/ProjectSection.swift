import LocalfoxKit
import SwiftUI

/// A project heading and its services, in the popover.
struct ProjectSection: View {
    let project: Project
    var worktrees: [WorktreeCheckout] = []
    var forcesHover = false
    /// The arrow-key selection.
    var keyboardSelectionID: UUID?
    /// While searching, so a matching worktree row is not hidden behind its heading.
    var opensWorktrees = false

    @Environment(AppState.self) private var state
    @State private var isPickingIcon = false
    @State private var assets: [ProjectAsset] = []
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            heading

            ForEach(project.services) { service in
                ServiceRow(
                    service: service,
                    forcesHover: forcesHover,
                    isKeyboardSelected: service.id == keyboardSelectionID
                )
            }

            ForEach(worktrees) { checkout in
                WorktreeSection(
                    checkout: checkout,
                    forcesHover: forcesHover,
                    keyboardSelectionID: keyboardSelectionID,
                    forcesOpen: opensWorktrees
                )
            }
        }
    }

    private var heading: some View {
        HStack(spacing: 6) {
            ProjectIcon(project: project, size: 14)
            Text(project.name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
                .help(project.displayPath ?? project.name)
            if state.isPinned(project) {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.tertiaryText)
                    .help("Pinned to the top")
            }
            Spacer(minLength: 8)
        }
        .padding(Theme.Metrics.groupHeaderInsets)
        .overlay(alignment: .trailing) {
            if isHovering || forcesHover { headerActions }
        }
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .popover(isPresented: $isPickingIcon, arrowEdge: .bottom) {
            IconPickerView(
                projectName: project.name,
                projectDirectory: project.directory,
                assets: assets,
                currentPath: project.iconURL?.path
            ) { path in
                Task { await state.setIcon(path, for: project.id) }
            }
        }
    }

    private var headerActions: some View {
        HStack(spacing: 1) {
            if anyActive {
                IconButton(symbol: "stop.fill", tint: Theme.danger, help: "Stop all") {
                    Task { await state.stopAll(project.services) }
                }
            } else {
                IconButton(symbol: "play.fill", tint: Theme.success, help: "Start all") {
                    Task { await state.startAll(project.services) }
                }
            }
            IconButton(
                symbol: state.isPinned(project) ? "pin.slash" : "pin",
                help: state.isPinned(project) ? "Unpin" : "Pin to top"
            ) { state.togglePin(project) }
            IconButton(symbol: "photo", help: "Change icon") {
                assets = state.projectAssets(for: project)
                isPickingIcon = true
            }
            if state.hasIconOverride(project) {
                IconButton(symbol: "arrow.uturn.backward", help: "Use the default icon") {
                    Task { await state.setIcon(nil, for: project.id) }
                }
            }
            if let directory = project.directory {
                IconButton(symbol: "folder", help: "Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([directory])
                }
            }
        }
        // On the surface colour, so a long name running under the buttons is
        // covered rather than drawn through them.
        .padding(.leading, 6)
        .background(Theme.toolbarBackground)
        .padding(.trailing, Theme.Metrics.headerActionsInset)
    }

    private var anyActive: Bool {
        project.services.contains { state.status(of: $0).canStop }
    }
}

/// The project's own icon, or a folder.
struct ProjectIcon: View {
    let project: Project
    var size: CGFloat = 16
    var tint: Color = Theme.accentText

    @Environment(AppState.self) private var state

    var body: some View {
        if let image = state.iconPath(for: project).flatMap(ServiceIconView.loadImage) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
        } else {
            Image(systemName: "folder")
                .font(.system(size: size * 0.85))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
        }
    }
}
