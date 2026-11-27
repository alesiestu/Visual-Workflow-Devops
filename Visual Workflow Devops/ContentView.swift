import AppKit
import FlowOpsCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var library = WorkflowLibrary()
    @State private var runner = WorkflowRunner()
    @State private var selection: URL?
    @State private var isImporting = false

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 320)
        } detail: {
            if let file = library.file(withID: selection) {
                // .id lega il documento al file: cambiando workflow si riparte pulito.
                WorkflowDetailView(file: file, runner: runner, library: library)
                    .id(file.id)
            } else {
                ContentUnavailableView(
                    "Nessun workflow selezionato",
                    systemImage: "square.on.square.dashed",
                    description: Text("Scegli un workflow nella barra laterale.")
                )
            }
        }
        .onAppear {
            if selection == nil { selection = library.files.first?.id }
        }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                selection = library.open(url)?.id ?? selection
            }
        }
    }

    // MARK: - Barra laterale

    private var sidebar: some View {
        List(selection: $selection) {
            Section("Workflow") {
                ForEach(library.files) { file in
                    Label {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(file.workflow.name)
                            Text("\(file.workflow.nodes.count) nodi")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                    }
                    .tag(file.id)
                }
            }

            Section("Libreria nodi") {
                ForEach(NodeRegistry.standard.allExecutors, id: \.typeIdentifier) { executor in
                    Label(executor.displayName, systemImage: executor.symbolName)
                        .foregroundStyle(.secondary)
                }
                Text("Gli altri nodi — SSH, HTTP, Condition, Loop — arrivano col blocco 5.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .selectionDisabled()

            if !library.problems.isEmpty {
                Section("Problemi") {
                    ForEach(library.problems, id: \.self) { problema in
                        Label(problema, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                .selectionDisabled()
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 8) {
                Button {
                    isImporting = true
                } label: {
                    Label("Apri…", systemImage: "folder")
                }
                .help("Apri un file .flowops.json")

                Spacer()

                Button {
                    NSWorkspace.shared.open(library.folder)
                } label: {
                    Image(systemName: "folder.badge.gearshape")
                }
                .help("Mostra la cartella dei workflow")

                Button {
                    library.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Ricarica dalla cartella")
            }
            .padding(8)
            .background(.bar)
        }
    }
}

#Preview {
    ContentView()
}
