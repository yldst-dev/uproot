import SwiftUI

struct AccessSheetView: View {
    @Bindable var model: AppModel
    @State private var checking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Grant Full Disk Access")
                .font(.headline)
            Text(bodyText)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let error = model.accessOpenError {
                Text("Could not open System Settings — \(error). Open it yourself: System Settings, Privacy & Security, Full Disk Access.")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            steps
            GlassEffectContainer {
                HStack {
                    Spacer()
                    Button(checking ? String(localized: "Checking") : String(localized: "Check again")) {
                        checking = true
                        model.refreshAccess()
                        checking = false
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(checking)
                    Button("Close") { model.accessSheetPresented = false }
                        .buttonStyle(.glass)
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private var bodyText: String {
        if model.access.granted {
            return String(localized: "macOS is letting Uproot read and remove sandbox containers.")
        }
        return String(localized: "macOS keeps ~/Library/Containers and mail data away from apps that were not granted this. It cannot be turned on from here, so the setting is where you switch it on.")
    }

    @ViewBuilder
    private var steps: some View {
        if model.access.granted {
            Label("Access is on. Sandbox containers can be removed now.", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.callout)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(stepTexts.enumerated()), id: \.offset) { index, text in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: "\(index + 1).")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(text)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var stepTexts: [String] {
        var steps = [
            String(localized: "System Settings is open on the Full Disk Access list."),
            String(localized: "Press the + button and add Uproot."),
            String(localized: "Turn its switch on."),
            String(localized: "Quit Uproot and start it again."),
        ]
        let executable = model.access.executable
        if !executable.isEmpty {
            steps.insert(String(localized: "If the app is not listed, add it from \(executable)."), at: 2)
        }
        return steps
    }
}
