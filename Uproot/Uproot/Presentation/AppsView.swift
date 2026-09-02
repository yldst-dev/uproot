import AppKit
import SwiftUI

struct AppsView: View {
    @Bindable var model: AppModel

    var body: some View {
        @Bindable var appsModel = model.appsModel
        HStack(spacing: 0) {
            AppListPane(model: model)
                .frame(minWidth: 280, idealWidth: 340, maxWidth: 440)
            Divider()
            ManifestPane(model: model)
                .frame(minWidth: 320, maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            AppsActionBar(model: model)
        }
        .navigationTitle("App Cleaner")
        .navigationSubtitle(
            model.appsModel.isLoading
                ? String(localized: "Reading /Applications")
                : String(localized: "deletes go to the Trash first")
        )
        .searchable(text: $appsModel.filter, placement: .toolbar, prompt: "Filter by name or bundle ID")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                sortMenu
            }
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort by", selection: Binding(
                get: { model.appsModel.sortKey },
                set: { model.appsModel.setSort($0) }
            )) {
                ForEach(SortKey.allCases, id: \.self) { key in
                    Text(key.title).tag(key)
                }
            }
            Button(
                model.appsModel.sortDirection == .ascending
                    ? String(localized: "Descending")
                    : String(localized: "Ascending")
            ) {
                model.appsModel.setSort(model.appsModel.sortKey)
            }
        } label: {
            Label("Sort", systemImage: model.appsModel.sortDirection == .ascending ? "arrow.up" : "arrow.down")
        }
    }
}

private struct AppListPane: View {
    @Bindable var model: AppModel
    private var apps: AppsViewModel { model.appsModel }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Installed")
                    .font(.headline)
                Spacer()
                if !apps.selected.isEmpty {
                    Text("\(apps.selected.count) selected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("\(apps.visibleApps.count) of \(apps.apps.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let error = apps.loadError {
                ContentUnavailableView(
                    "Could not read applications",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error)
                )
                .frame(maxHeight: .infinity)
            } else if apps.isLoading, apps.apps.isEmpty {
                VStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                appList
            }
        }
        .padding([.horizontal, .top], 12)
    }

    private var appList: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(apps.visibleApps) { app in
                    AppRow(app: app, selected: apps.isSelected(app.path), icons: model.icons) {
                        apps.toggleApp(app.path)
                    }
                }
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .bottom)
    }
}

private struct AppRow: View {
    let app: InstalledApp
    let selected: Bool
    let icons: IconStore
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 10) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                iconView
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name)
                        .font(.body)
                        .lineLimit(1)
                    Text(app.bundleID)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(Format.bytes(app.size))
                        .font(.caption.monospacedDigit())
                    Text(Format.day(app.installedAt))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(selected ? Color.accentColor.opacity(0.12) : .clear)
        )
        .help("\(app.path)\nadded \(Format.day(app.installedAt))")
        .task(id: app.path) {
            await icons.load(bundleID: app.bundleID, path: app.path)
        }
    }

    private var iconView: some View {
        Group {
            if let image = icons.image(for: app.bundleID) {
                Image(nsImage: image)
                    .resizable()
            } else {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.secondary.opacity(0.15))
            }
        }
        .frame(width: 30, height: 30)
    }
}

private struct ManifestPane: View {
    @Bindable var model: AppModel
    private var apps: AppsViewModel { model.appsModel }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Manifest")
                    .font(.headline)
                if apps.isScanning {
                    ProgressView()
                        .controlSize(.small)
                }
                Spacer()
                Button("Select all") { apps.setAllChecks(true) }
                    .buttonStyle(.link)
                Button("Clear") { apps.setAllChecks(false) }
                    .buttonStyle(.link)
            }
            content
        }
        .padding([.horizontal, .top], 12)
    }

    @ViewBuilder
    private var content: some View {
        if let error = apps.scanError {
            placeholder("Scan failed", Text(error))
        } else if apps.results.isEmpty {
            placeholder(
                "Pick an app on the left.",
                Text("Everything it left behind shows up here first. Nothing is removed until you press the button below.")
            )
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(apps.results, id: \.bundleID) { result in
                        ManifestGroup(model: model, result: result)
                    }
                }
                .padding(.bottom, 8)
                .animation(reduceMotion ? nil : .smooth, value: apps.results)
            }
            .scrollEdgeEffectStyle(.soft, for: .bottom)
        }
    }

    private func placeholder(_ lead: LocalizedStringKey, _ body: Text) -> some View {
        VStack {
            Spacer()
            Text(lead)
                .font(.body.weight(.semibold))
            body
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

private struct ManifestGroup: View {
    @Bindable var model: AppModel
    let result: ScanResult
    private var apps: AppsViewModel { model.appsModel }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(result.appName)
                    .font(.subheadline.weight(.semibold))
                Text(result.bundleID)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Spacer()
                Text(Format.bytes(result.residuals.reduce(0) { $0 + $1.size }))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if result.residuals.isEmpty {
                Text("No leftover files found.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(result.residuals) { file in
                    ManifestRow(model: model, file: file, tokens: tokens)
                }
            }
        }
    }

    private var tokens: [String] {
        [result.bundleID.lowercased(), result.appName.lowercased()].filter { $0.count >= 3 }
    }
}

private struct ManifestRow: View {
    @Bindable var model: AppModel
    let file: ResidualFile
    let tokens: [String]
    private var apps: AppsViewModel { model.appsModel }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Toggle("", isOn: Binding(
                get: { apps.checked.contains(file.path) },
                set: { apps.toggleCheck(file.path, to: $0) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(file.protected)
            CategoryTag(category: file.category)
            pathText
                .lineLimit(1)
                .truncationMode(.head)
                .help(file.path)
            if file.protected {
                flag("protected", systemImage: "lock.fill", tint: .red)
            } else if file.needsRoot {
                flag("needs admin", systemImage: "person.badge.key", tint: .orange)
            }
            Spacer(minLength: 8)
            Text(Format.bytes(file.size))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .opacity(file.protected ? 0.55 : 1)
    }

    private var pathText: some View {
        let shown = model.policy.abbreviate(file.path)
        let (dir, leaf) = PathHighlighter.split(shown)
        var text = AttributedString(dir)
        text.foregroundColor = .secondary
        let highlighted = text + PathHighlighter.leaf(leaf, tokens: tokens)
        return Text(highlighted)
            .font(.callout.monospaced())
    }

    private func flag(_ label: LocalizedStringKey, systemImage: String, tint: Color) -> some View {
        Label(label, systemImage: systemImage)
            .font(.caption2)
            .foregroundStyle(tint)
            .labelStyle(.titleAndIcon)
    }
}

private struct AppsActionBar: View {
    @Bindable var model: AppModel
    private var apps: AppsViewModel { model.appsModel }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var runningApps: [(name: String, bundleID: String)] = []
    @State private var showRunningDialog = false
    @State private var showDeleteDialog = false

    var body: some View {
        GlassEffectContainer {
            VStack(alignment: .leading, spacing: 8) {
                meter
                HStack(alignment: .center, spacing: 12) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        legend
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(Format.bytes(apps.checkedTotal))
                            .font(.headline.monospacedDigit())
                            .lineLimit(1)
                        Text(selectionSummary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .fixedSize()
                    Button("Delete Selected") { showDeleteDialog = true }
                        .buttonStyle(.glassProminent)
                        .tint(.red)
                        .disabled(apps.checked.isEmpty || model.deletion.isRunning)
                        .fixedSize()
                }
            }
            .padding(14)
            .glassEffect(.regular, in: .rect(cornerRadius: 18))
            .confirmationDialog(
                "Delete the selected items?",
                isPresented: $showDeleteDialog,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) { startDelete() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\(selectionSummary), \(Format.bytes(apps.checkedTotal)). Everything goes to the Trash first.")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .confirmationDialog(
            "Some selected apps are still running",
            isPresented: $showRunningDialog,
            titleVisibility: .visible
        ) {
            Button("Quit and continue", role: .destructive) {
                let ids = runningApps.map(\.bundleID)
                Task {
                    await apps.quitRunningApps(ids)
                    launchDelete()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(runningApps.map(\.name).formatted(.list(type: .and))) must quit before deletion.")
        }
    }

    private var selectionSummary: String {
        let count = apps.checked.count
        guard count > 0 else { return String(localized: "nothing selected") }
        return String(localized: "\(count) items across \(apps.results.count) apps")
    }

    private var meter: some View {
        let totals = apps.categoryTotals
        let sum = totals.reduce(Int64(0)) { $0 + $1.size }
        return GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.secondary.opacity(0.15))
                HStack(spacing: 0) {
                    ForEach(ResidualCategory.meterOrder, id: \.self) { category in
                        let size = totals.first { $0.category == category }?.size ?? 0
                        let width = sum > 0 ? proxy.size.width * CGFloat(size) / CGFloat(sum) : 0
                        Rectangle()
                            .fill(category.tint)
                            .frame(width: max(width - 1, 0))
                            .padding(.trailing, width > 1 ? 1 : 0)
                    }
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 6)
        .animation(reduceMotion ? nil : .smooth, value: totals)
    }

    private var legend: some View {
        HStack(spacing: 10) {
            ForEach(apps.categoryTotals, id: \.category) { slice in
                HStack(spacing: 4) {
                    Circle()
                        .fill(slice.category.tint)
                        .frame(width: 7, height: 7)
                    Text(slice.category.shortLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(Format.bytes(slice.size))
                        .font(.caption2.monospacedDigit())
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth, value: apps.categoryTotals)
    }

    private func startDelete() {
        let running = apps.runningCheckedApps
        if !running.isEmpty {
            runningApps = running
            showRunningDialog = true
            return
        }
        launchDelete()
    }

    private func launchDelete() {
        let files = Array(apps.checked)
        guard !files.isEmpty else { return }
        model.deletion.run(
            paths: files,
            title: String(localized: "Removing"),
            message: String(localized: "\(files.count) items. Everything goes to the Trash first."),
            onFinished: { [weak appsModel = model.appsModel] report in
                appsModel?.dropDeleted(report)
            }
        )
    }
}
