import LocalfoxKit
import SwiftUI

/// The Command-K palette: every action of one service, filtered by typing.
struct QuickActions: View {
    let service: Service
    let dismiss: () -> Void

    @Environment(AppState.self) private var state
    @State private var query = ""
    @State private var index = 0
    @FocusState private var isFocused: Bool

    private var actions: [ServiceAction] {
        // Return should default to Open, never Stop, on a running service.
        let groups = state.actions(for: service)
        let all = state.status(of: service).canStart ? groups.flatMap { $0 } : groups.reversed().flatMap { $0 }
        return query.isEmpty ? all : all.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        let actions = actions
        ZStack(alignment: .top) {
            Color.black.opacity(0.18)
                .contentShape(Rectangle())
                .onTapGesture(perform: dismiss)
            card(actions)
                .frame(maxWidth: 360)
                .padding(.horizontal, 10)
                .padding(.top, 44)
                .padding(.bottom, 10)
        }
        .onExitCommand(perform: dismiss)
        .onChange(of: actions.map(\.id)) { index = 0 }
    }

    private func card(_ actions: [ServiceAction]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                ServiceIconView(type: service.framework, isPortRoute: service.kind == .portRoute)
                Text(service.name).font(.lfName)
                Text(state.status(of: service).port.map(String.init) ?? state.status(of: service).label)
                    .font(.lfCaption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondaryText)
                Spacer()
                Button(action: dismiss) {
                    Text("esc")
                        .font(.lfCaption)
                        .foregroundStyle(Theme.secondaryText)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(AppControlStyle())
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)

            field(actions)

            Divider().padding(.vertical, 2)

            if actions.isEmpty {
                Text("No matching actions")
                    .font(.lfDetail)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
            } else {
                ForEach(Array(actions.enumerated()), id: \.element.id) { position, action in
                    row(action, isChosen: position == index)
                        .onHover { if $0 { index = position } }
                        .accessibilityAddTraits(position == index ? .isSelected : [])
                }
            }
        }
        .padding(7)
        .background(Theme.toolbarBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.border))
        .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
    }

    private func field(_ actions: [ServiceAction]) -> some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondaryText)
            TextField("Find an action", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($isFocused)
                .onAppear { isFocused = true }
                .onKeyPress(.upArrow) { move(-1, count: actions.count) }
                .onKeyPress(.downArrow) { move(1, count: actions.count) }
                .onKeyPress(.return, phases: .down) { _ in
                    if actions.indices.contains(index) { run(actions[index]) }
                    return .handled
                }
                .onKeyPress(.escape) {
                    dismiss()
                    return .handled
                }
        }
        .padding(.horizontal, 9)
        .frame(height: 30)
    }

    private func row(_ action: ServiceAction, isChosen: Bool) -> some View {
        Button { run(action) } label: {
            HStack(spacing: 9) {
                Image(systemName: action.symbol).frame(width: 16)
                Text(action.title).font(.system(size: 13))
                Spacer()
                if let shortcut = action.shortcut {
                    Text(shortcut)
                        .font(.lfCaption)
                        .foregroundStyle(isChosen ? Theme.onAccent : Theme.secondaryText)
                }
            }
            .foregroundStyle(isChosen ? Theme.onAccent : Theme.primaryText)
            .padding(.horizontal, 9)
            .frame(height: 29)
            .background(isChosen ? Theme.selectedRow : .clear, in: .row)
            .contentShape(Rectangle())
        }
        .buttonStyle(AppControlStyle())
    }

    private func move(_ step: Int, count: Int) -> KeyPress.Result {
        guard count > 0 else { return .handled }
        index = (index + step + count) % count
        return .handled
    }

    private func run(_ action: ServiceAction) {
        dismiss()
        action.perform()
    }
}

/// "Actions ⌘K", which owns the shortcut.
struct QuickActionsButton: View {
    var isDisabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text("Actions")
                Text("⌘K")
                    .font(.lfCaption)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 4))
            }
            .font(.lfDetail)
            .foregroundStyle(Theme.primaryText)
            .frame(minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(AppControlStyle())
        .keyboardShortcut("k", modifiers: .command)
        .disabled(isDisabled)
        .help("Quick actions for the selected service")
    }
}
