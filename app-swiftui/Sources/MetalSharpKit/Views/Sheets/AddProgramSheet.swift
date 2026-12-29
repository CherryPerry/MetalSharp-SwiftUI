import SwiftUI

struct AddProgramSheet: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add Windows Program").font(.title2)
            Text("Choose an installer or program. It runs in the Wine runtime already installed by MetalSharp.")
                .foregroundStyle(.secondary)
            if model.adding {
                ProgressView("Adding \(model.addingName)…")
            } else {
                Button("Choose File…") { model.addProgram() }
            }
            HStack {
                Spacer()
                Button("Cancel") { model.adding = false }
            }
        }
        .padding(24)
        .frame(width: 420)
    }
}
