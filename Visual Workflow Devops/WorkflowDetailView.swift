import FlowOpsCore
import SwiftUI

/// Il workflow aperto: canvas a sinistra, inspector a destra, console sotto.
struct WorkflowDetailView: View {
    /// Oggetti @Observable: la vista si aggiorna sulle proprietà che legge.
    let runner: WorkflowRunner
    let library: WorkflowLibrary

    @State private var document: WorkflowDocument
    @State private var pan: CGSize = .zero
    @State private var zoom: CGFloat = 1
    @State private var viewportSize: CGSize = .zero
    /// Finché è falso la vista si inquadra da sola sui nodi: aprire un workflow
    /// e vedere il canvas vuoto perché i nodi stanno altrove non aiuta nessuno.
    @State private var vistaMossaDallUtente = false

    init(file: WorkflowFile, runner: WorkflowRunner, library: WorkflowLibrary) {
        self.runner = runner
        self.library = library
        _document = State(initialValue: WorkflowDocument(file: file))
    }

    var body: some View {
        VSplitView {
            HSplitView {
                VStack(spacing: 0) {
                    infoBar
                    Divider()
                    CanvasView(
                        document: document,
                        runner: runner,
                        showsRunState: isMine,
                        pan: $pan,
                        zoom: $zoom,
                        vistaMossaDallUtente: { vistaMossaDallUtente = true }
                    )
                    .onGeometryChange(for: CGSize.self) { proxy in
                        proxy.size
                    } action: { nuova in
                        viewportSize = nuova
                        // Finché la vista non l'hai mossa tu, resta inquadrata
                        // sui nodi: anche durante il layout iniziale, che passa
                        // per dimensioni intermedie, e quando ridimensioni.
                        if !vistaMossaDallUtente {
                            fitToContent()
                        }
                    }
                }
                .frame(minWidth: 360)

                NodeInspectorView(document: document)
            }
            .frame(minHeight: 240)

            console
                .frame(minHeight: 130)
        }
        .onDeleteCommand { document.deleteSelection() }
        .onAppear {
            document.onSave = { file in library.replace(file) }
        }
        .toolbar {
            ToolbarItemGroup {
                addNodeMenu
                zoomControls
            }
            ToolbarItem(placement: .primaryAction) {
                runButton
            }
        }
        .navigationTitle(document.workflow.name)
        .navigationSubtitle(document.url.lastPathComponent)
    }

    // MARK: - Toolbar

    private var addNodeMenu: some View {
        Menu {
            ForEach(NodeRegistry.standard.allExecutors, id: \.typeIdentifier) { executor in
                Button {
                    document.addNode(ofType: executor.typeIdentifier, at: centerOfViewport())
                } label: {
                    Label(executor.displayName, systemImage: executor.symbolName)
                }
            }
        } label: {
            Label("Aggiungi nodo", systemImage: "plus")
        }
        .help("Aggiunge un nodo al centro della vista")
    }

    private var zoomControls: some View {
        ControlGroup {
            Button {
                vistaMossaDallUtente = true
                zoom = max(0.3, zoom - 0.15)
            } label: {
                Image(systemName: "minus.magnifyingglass")
            }
            Button {
                vistaMossaDallUtente = true
                zoom = min(2.5, zoom + 0.15)
            } label: {
                Image(systemName: "plus.magnifyingglass")
            }
            Button {
                // Torna a seguire i nodi, anche se poi ridimensioni la finestra.
                vistaMossaDallUtente = false
                fitToContent()
            } label: {
                Image(systemName: "arrow.up.left.and.down.right.magnifyingglass")
            }
            .help("Inquadra tutti i nodi")
        }
    }

    private var runButton: some View {
        Group {
            if runner.isRunning {
                Button(role: .destructive) {
                    runner.stop()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .help("Interrompe la run e termina il processo in corso")
            } else {
                Button {
                    // Le modifiche in sospeso vanno su disco prima di eseguire.
                    document.save()
                    runner.run(document.file)
                } label: {
                    Label("Run", systemImage: "play.fill")
                }
                .disabled(graph == nil)
                .keyboardShortcut("r", modifiers: .command)
                .help("Esegue il workflow")
            }
        }
    }

    // MARK: - Barra informativa

    private var infoBar: some View {
        HStack(spacing: 10) {
            if let graph {
                Image(systemName: "arrow.triangle.branch")
                    .foregroundStyle(.secondary)
                Text(graph.executionOrder.joined(separator: "  →  "))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else if let graphError {
                Label(graphError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }

            Spacer(minLength: 12)
            statusChip
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var statusChip: some View {
        Group {
            if runner.isRunning {
                Label("In esecuzione", systemImage: "circle.dotted")
                    .foregroundStyle(.blue)
            } else if isMine, let status = runner.report?.status {
                switch status {
                case .success:
                    Label("Success", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                case .failure:
                    Label("Failure", systemImage: "xmark.circle.fill")
                        .foregroundStyle(.red)
                case .cancelled:
                    Label("Interrotto", systemImage: "stop.circle.fill")
                        .foregroundStyle(.orange)
                }
            } else {
                Label("Mai eseguito", systemImage: "circle")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption.weight(.medium))
        .labelStyle(.titleAndIcon)
        .fixedSize()
    }

    // MARK: - Console

    private var console: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Log di esecuzione")
                    .font(.callout.weight(.medium))
                Spacer()
                if !lines.isEmpty {
                    Button("Pulisci", systemImage: "trash") {
                        runner.clear()
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            Divider()

            if lines.isEmpty {
                VStack {
                    Spacer()
                    Text("Premi Run per eseguire il workflow.")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(lines) { line in
                                logRow(line)
                                    .id(line.id)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onChange(of: lines.count) { _, _ in
                        if let last = lines.last?.id {
                            proxy.scrollTo(last, anchor: .bottom)
                        }
                    }
                }
            }
        }
        .background(.background)
    }

    private func logRow(_ line: WorkflowRunner.LogLine) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(line.time, format: .dateTime.hour().minute().second())
                .foregroundStyle(.tertiary)

            Text(line.nodeID ?? "run")
                .foregroundStyle(.secondary)
                .frame(width: 96, alignment: .leading)
                .lineLimit(1)

            Text(line.text)
                .foregroundStyle(color(for: line.kind))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption.monospaced())
    }

    private func color(for kind: WorkflowRunner.LogLine.Kind) -> Color {
        switch kind {
        case .info: return .secondary
        case .output: return .primary
        case .error, .failure: return .red
        case .success: return .green
        case .skipped: return .orange
        }
    }

    // MARK: - Vista

    /// Centro del canvas visibile, in coordinate del workflow.
    private func centerOfViewport() -> CanvasPoint {
        let larghezza = viewportSize.width > 0 ? viewportSize.width : 600
        let altezza = viewportSize.height > 0 ? viewportSize.height : 360
        return CanvasPoint(
            x: (-pan.width + larghezza / 2) / zoom - CanvasView.cardSize.width / 2,
            y: (-pan.height + altezza / 2) / zoom - CanvasView.cardSize.height / 2
        )
    }

    /// Inquadra tutti i nodi nella vista.
    private func fitToContent() {
        let posizioni = document.workflow.nodes.compactMap(\.position)
        guard !posizioni.isEmpty, viewportSize.width > 0 else {
            zoom = 1
            pan = .zero
            return
        }

        let minX = posizioni.map(\.x).min() ?? 0
        let minY = posizioni.map(\.y).min() ?? 0
        let maxX = (posizioni.map(\.x).max() ?? 0) + CanvasView.cardSize.width
        let maxY = (posizioni.map(\.y).max() ?? 0) + CanvasView.cardSize.height

        let margine: CGFloat = 50
        let scalaX = (viewportSize.width - margine * 2) / max(1, maxX - minX)
        let scalaY = (viewportSize.height - margine * 2) / max(1, maxY - minY)
        guard scalaX > 0, scalaY > 0 else { return }
        let nuovoZoom = min(1.4, max(0.3, min(scalaX, scalaY)))

        zoom = nuovoZoom
        pan = CGSize(
            width: -minX * nuovoZoom + (viewportSize.width - (maxX - minX) * nuovoZoom) / 2,
            height: -minY * nuovoZoom + (viewportSize.height - (maxY - minY) * nuovoZoom) / 2
        )
    }

    // MARK: - Dati derivati

    private var isMine: Bool {
        runner.lastRunWorkflowID == document.url
    }

    private var lines: [WorkflowRunner.LogLine] {
        isMine ? runner.lines : []
    }

    private var graph: WorkflowGraph? {
        try? WorkflowGraph(workflow: document.workflow)
    }

    private var graphError: String? {
        do {
            _ = try WorkflowGraph(workflow: document.workflow)
            return nil
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
