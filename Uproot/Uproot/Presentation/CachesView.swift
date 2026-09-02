import SwiftUI

private struct SafetySlice: Equatable {
    let level: SafetyLevel
    let size: Int64
}

struct CachesView: View {
    @Bindable var model: AppModel
    private var caches: CachesViewModel { model.cachesModel }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            digest
                .padding(12)
            Divider()
            groupList
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            CachesActionBar(model: model)
        }
        .navigationTitle("Cache Cleaner")
        .navigationSubtitle(caches.isScanning ? String(localized: "Scanning your disk") : "")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Rescan") { caches.scan() }
                    .disabled(caches.isScanning)
            }
        }
    }

    private var digest: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(caches.report.map { Format.bytes($0.totalSize) } ?? "—")
                    .font(.title2.weight(.semibold).monospacedDigit())
                Text("total cache found")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            safetyBar(caches.report)
            if let report = caches.report {
                safetyLegend(report)
            }
        }
    }

    private func slices(_ report: CacheReport) -> [SafetySlice] {
        [
            SafetySlice(level: .safe, size: report.safeSize),
            SafetySlice(level: .caution, size: report.cautionSize),
            SafetySlice(level: .risky, size: report.riskySize),
        ].filter { $0.size > 0 }
    }

    private func safetyBar(_ report: CacheReport?) -> some View {
        let present = slices(report ?? CacheReport())
        let sum = present.reduce(Int64(0)) { $0 + $1.size }
        return GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.secondary.opacity(0.15))
                HStack(spacing: 0) {
                    ForEach(SafetyLevel.allCases, id: \.self) { level in
                        let size = present.first { $0.level == level }?.size ?? 0
                        let width = sum > 0 ? proxy.size.width * CGFloat(size) / CGFloat(sum) : 0
                        Rectangle()
                            .fill(level.tint)
                            .frame(width: max(width - 1, 0))
                            .padding(.trailing, width > 1 ? 1 : 0)
                    }
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 6)
        .animation(reduceMotion ? nil : .smooth, value: present)
    }

    private func safetyLegend(_ report: CacheReport) -> some View {
        HStack(spacing: 14) {
            ForEach(slices(report), id: \.level) { slice in
                HStack(spacing: 4) {
                    Circle()
                        .fill(slice.level.tint)
                        .frame(width: 7, height: 7)
                    Text(slice.level.displayLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(Format.bytes(slice.size))
                        .font(.caption2.monospacedDigit())
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth, value: slices(report))
    }

    @ViewBuilder
    private var groupList: some View {
        if let error = caches.scanError {
            ContentUnavailableView("Scan failed", systemImage: "exclamationmark.triangle", description: Text(error))
        } else if caches.groups.isEmpty {
            VStack {
                Spacer()
                if caches.isScanning {
                    ProgressView()
                    Text("Scanning your disk. Categories appear as they finish.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.top, 6)
                } else {
                    Text("No cache entries found.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(caches.groups) { group in
                        CacheGroupView(model: model, group: group)
                    }
                }
                .padding(12)
                .animation(reduceMotion ? nil : .smooth, value: caches.groups)
                .animation(reduceMotion ? nil : .smooth, value: caches.expanded)
            }
            .scrollEdgeEffectStyle(.soft, for: .bottom)
        }
    }
}

private struct CacheGroupView: View {
    @Bindable var model: AppModel
    let group: CacheGroup
    private var caches: CachesViewModel { model.cachesModel }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                caches.toggleExpanded(group.category)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: caches.expanded.contains(group.category) ? "chevron.down" : "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(group.label)
                        .font(.subheadline.weight(.semibold))
                    Text("\(group.entries.count) items")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(Format.bytes(group.totalSize))
                        .font(.caption.monospacedDigit())
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if caches.expanded.contains(group.category) {
                ForEach(group.entries) { entry in
                    CacheEntryRow(model: model, entry: entry)
                }
            }
        }
    }
}

private struct CacheEntryRow: View {
    @Bindable var model: AppModel
    let entry: CacheEntry
    private var caches: CachesViewModel { model.cachesModel }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Toggle("", isOn: Binding(
                get: { caches.checked.contains(entry.path) },
                set: { caches.toggleCheck(entry.path, to: $0) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            SafetyBadge(safety: entry.safety)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.policy.abbreviate(entry.path))
                    .font(.callout.monospaced())
                    .lineLimit(1)
                    .truncationMode(.head)
                    .help(entry.path)
                Text(entry.orphan ? String(localized: "orphan · \(entry.description)") : entry.description)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 1) {
                Text(Format.bytes(entry.size))
                    .font(.caption.monospacedDigit())
                Text(entry.stale ? String(localized: "\(Format.day(entry.lastAccess)) · unused") : Format.day(entry.lastAccess))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 18)
        .padding(.vertical, 2)
    }
}

private struct CachesActionBar: View {
    @Bindable var model: AppModel
    private var caches: CachesViewModel { model.cachesModel }

    @State private var confirmEntries: [CacheEntry] = []
    @State private var confirmPresented = false
    @State private var showDeleteDialog = false

    var body: some View {
        GlassEffectContainer {
            HStack(spacing: 12) {
                Button("Select all safe") { caches.selectAll { $0.safety == .safe } }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                Button("Select all") { caches.selectAll { _ in true } }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                Button("Deselect all") { caches.selectAll { _ in false } }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(Format.bytes(caches.checkedTotal))
                        .font(.headline.monospacedDigit())
                        .lineLimit(1)
                    Text(
                        caches.checked.isEmpty
                            ? String(localized: "nothing selected")
                            : String(localized: "\(caches.checked.count) items")
                    )
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .fixedSize()
                Button(deleteTitle) { startDelete() }
                    .buttonStyle(.glassProminent)
                    .tint(.red)
                    .disabled(caches.checked.isEmpty || model.deletion.isRunning)
                    .fixedSize()
            }
            .padding(14)
            .glassEffect(.regular, in: .rect(cornerRadius: 18))
            .confirmationDialog(
                "Delete the selected items?",
                isPresented: $showDeleteDialog,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) { launchDelete() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\(String(localized: "\(caches.checked.count) items")), \(Format.bytes(caches.checkedTotal)). Everything goes to the Trash first.")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .sheet(isPresented: $confirmPresented) {
            CacheConfirmSheet(model: model, entries: confirmEntries) {
                confirmPresented = false
                launchDelete()
            } onCancel: {
                confirmPresented = false
            }
        }
    }

    private var deleteTitle: String {
        caches.checked.isEmpty
            ? String(localized: "Delete Selected")
            : String(localized: "Delete Selected (\(Format.bytes(caches.checkedTotal)))")
    }

    private func startDelete() {
        let unsafe = caches.unsafePicked
        if unsafe.isEmpty {
            showDeleteDialog = true
            return
        }
        confirmEntries = unsafe
        confirmPresented = true
    }

    private func launchDelete() {
        let paths = Array(caches.checked)
        guard !paths.isEmpty else { return }
        model.deletion.run(
            paths: paths,
            title: String(localized: "Removing caches"),
            message: String(localized: "\(paths.count) items. Everything goes to the Trash first."),
            onFinished: { [weak cachesModel = model.cachesModel] report in
                cachesModel?.dropDeleted(report)
            }
        )
    }
}

private struct CacheConfirmSheet: View {
    @Bindable var model: AppModel
    let entries: [CacheEntry]
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Check this before deleting")
                .font(.headline)
            Text(summary)
                .font(.callout)
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(entries.prefix(40)) { entry in
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                SafetyBadge(safety: entry.safety)
                                Text(model.policy.abbreviate(entry.path))
                                    .font(.caption.monospaced())
                                    .lineLimit(1)
                                    .truncationMode(.head)
                            }
                            Text(entry.description)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 260)
            GlassEffectContainer {
                HStack {
                    Spacer()
                    Button("Cancel", action: onCancel)
                        .buttonStyle(.glass)
                        .keyboardShortcut(.cancelAction)
                    Button("Delete anyway", action: onConfirm)
                        .buttonStyle(.glassProminent)
                        .tint(.red)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private var summary: String {
        let risky = entries.filter { $0.safety == .risky }.count
        if risky > 0 {
            return String(localized: "\(entries.count) of the selected items are not safe to remove blindly. \(risky) will make macOS rebuild something.")
        }
        return String(localized: "\(entries.count) of the selected items may make an app redownload or rebuild data.")
    }
}
