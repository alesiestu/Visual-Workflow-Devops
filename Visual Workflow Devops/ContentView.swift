import AppKit
import FlowOpsCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var library = WorkflowLibrary()
    @State private var runners = WorkflowRunners()
    @State private var selection: URL?
    @State private var isImporting = false
    @State private var daCestinare: WorkflowFile?

    private struct WorkflowGroup: Identifiable, Codable {
        var id = UUID()
        var name: String
        var files: Set<URL> = []
    }

    @AppStorage("workflowSidebarGroups") private var groupData = Data()
    @State private var namingGroup = false
    @State private var newName = ""
    @State private var collapsed: Set<UUID> = []

    private var groups: [WorkflowGroup] {
        (try? JSONDecoder().decode([WorkflowGroup].self, from: groupData)) ?? []
    }

    private func updateGroups(_ edit: (inout [WorkflowGroup]) -> Void) {
        var updated = groups
        edit(&updated)
        if let data = try? JSONEncoder().encode(updated) { groupData = data }
    }

    private func move(_ file: URL, to destination: UUID?) {
        updateGroups { groups in
            for index in groups.indices {
                groups[index].files.remove(file)
                if groups[index].id == destination { groups[index].files.insert(file) }
            }
        }
        if let destination { collapsed.remove(destination) }
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 320)
        } detail: {
            if let file = library.file(withID: selection) {
                // .id lega il documento al file: cambiando workflow si riparte pulito.
                WorkflowDetailView(file: file, runner: runners.runner(for: file.id), library: library)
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
        .alert("Nuova sezione", isPresented: $namingGroup) {
            TextField("Nome della sezione", text: $newName)
            Button("Crea") {
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                updateGroups { $0.append(WorkflowGroup(name: name)) }
            }
            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Annulla", role: .cancel) {}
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
        .confirmationDialog(
            "Spostare \"\(daCestinare?.workflow.name ?? "")\" nel cestino?",
            isPresented: Binding(get: { daCestinare != nil }, set: { if !$0 { daCestinare = nil } }),
            presenting: daCestinare
        ) { file in
            Button("Sposta nel cestino", role: .destructive) {
                if selection == file.id { selection = nil }
                library.moveToTrash(file)
                if library.file(withID: file.id) == nil { move(file.id, to: nil) }
                daCestinare = nil
                if selection == nil { selection = library.files.first?.id }
            }
            Button("Annulla", role: .cancel) { daCestinare = nil }
        } message: { file in
            Text("Il file \(file.url.lastPathComponent) finisce nel cestino: puoi recuperarlo da lì.")
        }
    }

    // MARK: - Barra laterale

    private func workflowRow(_ file: WorkflowFile) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(file.workflow.name)
                Text("\(file.workflow.nodes.count) nodi")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            // Mentre gira, la riga lo dice: più workflow possono girare insieme.
            if runners.isRunning(file.id) {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
            }
        }
        .tag(file.id)
        .contextMenu {
            Menu("Sposta nella sezione") {
                Button("Generale") { move(file.id, to: nil) }
                ForEach(groups) { group in
                    Button(group.name) { move(file.id, to: group.id) }
                }
            }
            Button("Mostra nel Finder", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
            }
            Divider()
            Button("Sposta nel cestino", systemImage: "trash", role: .destructive) {
                daCestinare = file
            }
        }
    }

    private var sidebar: some View {
        List(selection: $selection) {
            Section {
                ForEach(library.files.filter { file in !groups.contains { $0.files.contains(file.id) } }) { file in
                    workflowRow(file)
                }
            } header: {
                Text(groups.isEmpty ? "Workflow" : "Generale")
            }
            ForEach(groups) { group in
                    HStack {
                        Button {
                            if collapsed.contains(group.id) { collapsed.remove(group.id) }
                            else { collapsed.insert(group.id) }
                        } label: {
                            Label(group.name, systemImage: collapsed.contains(group.id) ? "chevron.right" : "chevron.down")
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        Menu {
                            Button("Elimina sezione", role: .destructive) {
                                updateGroups { $0.removeAll { $0.id == group.id } }
                            }
                        } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .accessibilityLabel("Opzioni " + group.name)
                    }
                    .selectionDisabled()
                    if !collapsed.contains(group.id) {
                        ForEach(library.files.filter { group.files.contains($0.id) }) { file in
                            workflowRow(file)
                        }
                    }
            }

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
        .safeAreaInset(edge: .top) {
            Button("Nuova sezione", systemImage: "folder.badge.plus") {
                newName = ""
                namingGroup = true
            }
            .buttonStyle(.borderless)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 4) {
                Button {
                    if let nuovo = library.createWorkflow() {
                        selection = nuovo.id
                    }
                } label: {
                    Label("Nuovo", systemImage: "plus")
                }
                .fixedSize()
                .help("Crea un workflow nuovo")

                Button {
                    isImporting = true
                } label: {
                    Label("Apri…", systemImage: "folder")
                        .labelStyle(.iconOnly)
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
