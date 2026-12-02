import SwiftUI

struct LiveKeyboardView: View {
    @ObservedObject var model: RemoteModel
    let sessionID: UUID?
    let onCancel: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("Cancel", action: onCancel).foregroundStyle(.cyan).font(.subheadline).padding(.vertical, 4)
                Spacer()
                if model.liveEnterPending { ProgressView().controlSize(.small).accessibilityLabel("Finishing typing") }
            }
            NativeComposer(onChange: { text, marked in
                guard let sessionID, model.keyboardSession?.id == sessionID else { return }
                model.updateLiveText(text, marked: marked)
            }, text: model.liveDraft, autofocus: sessionID != nil, onSubmit: {
                if let sessionID, model.keyboardSession?.id == sessionID { model.submitLiveText() }
            })
                .frame(maxWidth: .infinity).frame(height: 40)
                .disabled(sessionID == nil || model.liveEnterPending || model.liveError != nil)
            if sessionID == nil {
                Text(model.keyboardStatus).font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("liveKeyboardStatus")
            }
            if let error = model.liveError { Text(error).font(.caption).foregroundStyle(.red).accessibilityIdentifier("liveKeyboardError") }
        }
        .padding(12).background(Color(white: 0.15), in: RoundedRectangle(cornerRadius: 14)).tint(.cyan)
        .accessibilityElement(children: .contain).accessibilityIdentifier("tvKeyboardPanel")
        .onDisappear {
            if let sessionID, model.keyboardSession?.id == sessionID { model.closeLiveKeyboard() }
        }
    }
}
