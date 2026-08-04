import SwiftUI

struct RootView: View {
    @Bindable var model: AppModel

    var body: some View {
        @Bindable var deletion = model.deletion
        NavigationSplitView {
            sidebar
        } detail: {
            switch model.tab {
            case .apps:
                AppsView(model: model)
            case .caches:
                CachesView(model: model)
            }
        }
        .sheet(isPresented: $deletion.presented) {
            DeletionSheetView(model: model)
                .interactiveDismissDisabled(model.deletion.isRunning)
        }
        .sheet(isPresented: $model.accessSheetPresented) {
            AccessSheetView(model: model)
        }
        .task {
            model.refreshAccess()
            await model.appsModel.load()
            if model.tab == .caches {
                model.cachesModel.scanIfNeeded()
            }
        }
        .onChange(of: model.tab) { _, tab in
            if tab == .caches {
                model.cachesModel.scanIfNeeded()
            }
        }
    }

    private var sidebar: some View {
        List(selection: tabSelection) {
            Section("Cleaners") {
                ForEach(MainTab.allCases) { tab in
                    Label(tab.title, systemImage: tab.systemImage)
                        .tag(tab)
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 240)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !model.access.granted {
                accessBanner
                    .padding(10)
            }
        }
    }

    private var tabSelection: Binding<MainTab?> {
        Binding(
            get: { model.tab },
            set: { if let tab = $0 { model.tab = tab } }
        )
    }

    private var accessBanner: some View {
        Button {
            model.accessSheetPresented = true
            Task { await model.requestAccess() }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Full Disk Access is off")
                        .font(.caption.weight(.semibold))
                    Text("Click to turn it on")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
        .buttonStyle(.glass)
        .help("Opens the Full Disk Access list in System Settings.")
    }
}
