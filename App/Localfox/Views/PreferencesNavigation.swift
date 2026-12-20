import SwiftUI

/// Categories stay independent of the live controls so navigation also renders in snapshots.
enum PreferencesCategory: String, CaseIterable, Identifiable {
    case general
    case appearance
    case proxy
    case sharing
    case agents

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: String(localized: "General", comment: "Preferences tab title")
        case .appearance: String(localized: "Appearance", comment: "Preferences tab title")
        case .proxy: String(localized: "Proxy", comment: "Preferences tab title")
        case .sharing: String(localized: "Sharing", comment: "Preferences tab title")
        case .agents: String(localized: "Agents", comment: "Preferences tab title")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintbrush"
        case .proxy: "arrow.triangle.branch"
        case .sharing: "network"
        case .agents: "terminal"
        }
    }
}

/// A toolbar shared by all settings pages, including the direct Agents shortcut.
struct PreferencesToolbar: View {
    @Binding var selection: PreferencesCategory

    var body: some View {
        HStack(spacing: 4) {
            ForEach(PreferencesCategory.allCases, id: \.self) { category in
                let selected = selection == category
                Button {
                    selection = category
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: category.symbol)
                            .font(.system(size: 19, weight: .medium))
                            .frame(height: 23)
                        Text(category.title)
                            .font(.system(size: 12, weight: selected ? .medium : .regular))
                            .lineLimit(1)
                    }
                    .foregroundStyle(selected ? Theme.accentText : Theme.primaryText)
                    .frame(maxWidth: 90)
                    .frame(height: 52)
                    .background(selected ? Theme.cardHover : .clear, in: RoundedRectangle.row)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
        .background(Theme.toolbarBackground)
    }
}
