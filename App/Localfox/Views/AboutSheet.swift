import SwiftUI

struct AboutSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 10) {
            AppIconView(size: 72)
            Text(AppInfo.name).font(.title2.bold())
            Text(AppInfo.fullVersionLabel).foregroundStyle(.secondary)
            Text(AppInfo.summary)
            Text("Made by \(AppInfo.author)").font(.callout).foregroundStyle(.secondary)
            Link("View on GitHub", destination: AppInfo.repositoryURL)
            if Updater.shared.isAvailable {
                Button("Check for Updates…") { state.checkForUpdates() }
                    .disabled(!Updater.shared.canCheckForUpdates)
            }
            Divider().padding(.vertical, 4)
            Button("Done") { dismiss() }
                .keyboardShortcut(.defaultAction)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(20)
        .frame(width: 360)
        .background(Theme.toolbarBackground)
        .onExitCommand { dismiss() }
        .themedSurface(state.appearance.colorScheme)
    }
}
