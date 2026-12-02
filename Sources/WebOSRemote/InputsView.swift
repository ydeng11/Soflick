import SwiftUI

struct InputsView: View {
    @ObservedObject var model: RemoteModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                if model.inputsLoading { ProgressView("Loading inputs…") }
                if let error = model.inputsError { Text(error).font(.footnote) }
                if model.inputs.isEmpty && !model.inputsLoading { Text("No inputs available. Try Refresh.") }
                ForEach(model.inputs) { input in
                    Button { model.switchInput(input); dismiss() } label: {
                        HStack {
                            Label(input.title, systemImage: "cable.connector")
                            Spacer()
                            Text(input.connected ? "Connected" : "Not connected").font(.caption).foregroundStyle(.secondary)
                        }
                    }.accessibilityIdentifier("input-" + input.id).disabled(!model.ready)
                }
            }
            .navigationTitle("Inputs").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("Refresh") { model.refreshInputs() }.disabled(model.inputsLoading || !model.ready) }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
