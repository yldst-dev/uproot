import SwiftUI

struct DeletionSheetView: View {
    @Bindable var model: AppModel
    private var deletion: DeletionController { model.deletion }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(deletion.title)
                .font(.headline)
            progressSection
            resultList
            actions
        }
        .padding(20)
        .frame(width: 540)
    }

    @ViewBuilder
    private var progressSection: some View {
        if deletion.stage == .running {
            Text(progressLine)
                .font(.callout)
                .foregroundStyle(.secondary)
            ProgressView(value: deletion.progress)
                .progressViewStyle(.linear)
        } else {
            Text(deletion.message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var progressLine: String {
        if deletion.phaseLabel.isEmpty {
            return String(localized: "\(deletion.done) of \(deletion.total)")
        }
        return String(localized: "\(deletion.done) of \(deletion.total) · \(deletion.phaseLabel)")
    }

    private var resultList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(deletion.items.enumerated()), id: \.offset) { index, item in
                        resultRow(item)
                            .id(index)
                    }
                    if let log = deletion.report?.logFile, !log.isEmpty {
                        Text("log: \(model.policy.abbreviate(log))")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .id("log")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 220)
            .onChange(of: deletion.items.count) {
                let target = deletion.items.count - 1
                guard target >= 0 else { return }
                if reduceMotion {
                    proxy.scrollTo(target, anchor: .bottom)
                } else {
                    withAnimation(.smooth) {
                        proxy.scrollTo(target, anchor: .bottom)
                    }
                }
            }
        }
    }

    private func resultRow(_ item: DeletionOutcome) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: item.succeeded ? "checkmark.circle" : "xmark.circle")
                    .font(.caption)
                    .foregroundStyle(item.succeeded ? Color.green : Color.red)
                Text(model.policy.abbreviate(item.path))
                    .font(.caption.monospaced())
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            if !item.succeeded {
                Text(item.error)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .padding(.leading, 18)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var actions: some View {
        GlassEffectContainer {
            HStack {
                Spacer()
                if deletion.stage == .running {
                    Button(
                        deletion.stopping ? String(localized: "Stopping") : String(localized: "Stop")
                    ) { deletion.stop() }
                        .buttonStyle(.glass)
                        .disabled(deletion.stopping)
                } else {
                    if deletion.stage == .finished, !deletion.trashBlocked.isEmpty {
                        Button("Delete \(deletion.trashBlocked.count) permanently") {
                            deletion.retryPermanently()
                        }
                        .buttonStyle(.glassProminent)
                        .tint(.red)
                        .help("These items cannot go to the Trash. This removes them permanently.")
                    }
                    Button("Done") {
                        Task { await model.refreshAfterDelete() }
                    }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
    }
}
