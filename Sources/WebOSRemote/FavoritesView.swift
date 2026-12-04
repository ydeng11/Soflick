import SwiftUI

struct FavoritesView: View {
    @ObservedObject var model: RemoteModel
    @Environment(\.dismiss) private var dismiss
    var editingFavorites = true
    @State private var query = ""

    private var canUseAppList: Bool { editingFavorites ? model.ready : model.remoteControlsEnabled }
    private func refresh() {
        if editingFavorites { model.refreshApps() }
        else { model.performRemoteAction { model.refreshApps() } }
    }

    var body: some View {
        NavigationStack {
            List {
                if editingFavorites { Section {
                    if model.favoriteApps.isEmpty {
                        Text("Choose apps below to add shortcuts.").foregroundStyle(.secondary)
                    }
                    ForEach(model.favoriteApps) { app in
                        Text(app.title).accessibilityIdentifier("favorite-" + app.id)
                    }
                    .onMove(perform: model.moveFavorites)
                    .disabled(model.appsLoading)
                } header: { Text("Favorites") } footer: { Text("Drag the handles to reorder. Uncheck an app below to remove it.") } }

                if !model.wakeNotice.isEmpty && !editingFavorites { Text(model.wakeNotice).font(.footnote) }
                if model.appsLoading { ProgressView("Loading apps…") }
                if let error = model.appsError {
                    Section {
                        Text(error).font(.footnote)
                        Button("Retry") { refresh() }.disabled(!canUseAppList)
                    }
                }
                Section(model.demo ? "Demo apps" : "Installed apps") {
                    if model.installedApps.isEmpty && !model.appsLoading {
                        Text(model.ready ? "No installed apps are available. Try Refresh." : "Connect to your TV to discover its apps.")
                            .foregroundStyle(.secondary)
                    }
                    if !model.installedApps.isEmpty && model.appLibrary.search(query).isEmpty {
                        Text("No apps match your search.").foregroundStyle(.secondary)
                    }
                    ForEach(model.appLibrary.search(query)) { app in
                        let selected = model.appLibrary.favoriteIDs.contains(app.id)
                        Button {
                            if editingFavorites { model.setFavorite(app.id, selected: !selected) }
                            else { model.performRemoteAction { model.launch(app); dismiss() } }
                        } label: {
                            HStack {
                                Text(app.title).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: editingFavorites ? (selected ? "checkmark.circle.fill" : "circle") : "arrow.up.right")
                            }
                        }
                        .accessibilityLabel(app.title)
                        .accessibilityValue(editingFavorites ? (selected ? "Favorite" : "Not a favorite") : "Open app")
                        .accessibilityIdentifier((editingFavorites ? "choose-" : "launch-") + app.id)
                        .disabled(model.appsLoading || !canUseAppList)
                    }
                }
                if model.demo { Text("Sample apps for offline UI testing.").font(.footnote).foregroundStyle(.secondary) }
            }
            .environment(\.editMode, .constant(.active))
            .searchable(text: $query, prompt: "Search apps")
            .navigationTitle("Apps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { refresh() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                        .accessibilityLabel("Refresh apps").disabled(!canUseAppList || model.appsLoading)
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
