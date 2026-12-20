import SwiftUI

/// The popover's search box. Ported from Portfox's.
struct SearchField: View {
    @Binding var text: String
    let prompt: LocalizedStringKey
    /// Takes the keyboard as soon as the field appears.
    var focusesOnAppear = false
    /// False under `ImageRenderer`, where a `TextField` renders as its
    /// placeholder block, so snapshots draw its contents flat.
    var isLive = true
    /// Bumped by the owner to take the keyboard, for Command-F.
    var focusRequest = 0
    var showsShortcut = false

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
            if isLive {
                TextField(text: $text, prompt: Text(prompt).foregroundStyle(Theme.secondaryText)) {
                    Text(prompt)
                }
                    .textFieldStyle(.plain)
                    .font(.body)
                    .foregroundStyle(Theme.primaryText)
                    .focused($isFocused)
                    .accessibilityLabel(Text(prompt))
                    .onAppear { if focusesOnAppear { isFocused = true } }
                    .onKeyPress(.escape) {
                        guard !text.isEmpty else { return .ignored }
                        text = ""
                        return .handled
                    }
            } else {
                Group {
                    if text.isEmpty {
                        Text(prompt)
                    } else {
                        Text(text)
                    }
                }
                    .font(.body)
                    .foregroundStyle(text.isEmpty ? Theme.secondaryText : Theme.primaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !text.isEmpty {
                IconButton(symbol: "xmark.circle.fill", help: "Clear search") {
                    text = ""
                    isFocused = true
                }
            } else if showsShortcut && !isFocused {
                Text("⌘F")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .accessibilityHidden(true)
            }
        }
        .onChange(of: focusRequest) { isFocused = true }
        .padding(.horizontal, 9)
        .frame(height: Theme.Metrics.searchHeight)
        .background {
            let shape = RoundedRectangle(cornerRadius: Theme.Metrics.controlRadius, style: .continuous)
            shape.fill(Theme.card)
                .overlay(shape.strokeBorder(isFocused ? Theme.accent.opacity(0.65) : .clear, lineWidth: 2))
        }
    }
}
