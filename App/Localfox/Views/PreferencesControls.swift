import SwiftUI

struct PreferencesCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    /// Clipped, so a row's square hover fill follows the card's rounded corners
    /// and the hairline is drawn over it rather than under.
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Metrics.cardRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.background)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
    }
}

/// A titled group of rows in a card, the preferences twin of `DetailCard`.
struct PreferencesSection<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Theme.primaryText)
                .padding(.leading, 2)
            PreferencesCard(content: content)
        }
    }
}

struct PreferenceDivider: View {
    var body: some View {
        Divider()
            .padding(.horizontal, Theme.Metrics.rowPaddingH)
    }
}

struct PreferenceRow<Control: View>: View {
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey?
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(Theme.primaryText)
                if let subtitle {
                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control()
                .fixedSize()
                .accessibilityLabel(Text(title))
        }
        .padding(.horizontal, Theme.Metrics.rowPaddingH)
        .padding(.vertical, 10)
    }
}

struct PreferenceSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle("", isOn: $isOn)
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
    }
}

struct SegmentedControl<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    var isEnabled = true

    var body: some View {
        Picker("", selection: $selection) {
            ForEach(options, id: \.value) { option in
                Text(option.label).tag(option.value)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .disabled(!isEnabled)
    }
}
