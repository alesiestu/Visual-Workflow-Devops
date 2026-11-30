import FlowOpsCore
import SwiftUI

/// Il workflow aperto: canvas a sinistra, inspector a destra, console sotto.
struct WorkflowDetailView: View {
    /// Oggetti @Observable: la vista si aggiorna sulle proprietà che legge.
    let runner: WorkflowRunner
    let library: WorkflowLibrary

    @State private var document: WorkflowDocument
    @State private var logExpanded = false
    @State private var pan: CGSize = .zero
    @State private var zoom: CGFloat = 1
    @State private var viewportSize: CGSize = .zero
    /// Cosa mostra il pannello in basso: i log dell'ultima run o lo storico.
    @State private var pannelloInferiore = PannelloInferiore.log
    /// Nodo di cui si sta guardando l'output.
    @State private var nodoOutput: NodoSelezionato?
    /// Finché è falso la vista si inquadra da sola sui nodi: aprire un workflow
    /// e vedere il canvas vuoto perché i nodi stanno altrove non aiuta nessuno.
    @State private var vistaMossaDallUtente = false

    init(file: WorkflowFile, runner: WorkflowRunner, library: WorkflowLibrary) {
        self.runner = runner
        self.library = library
        _document = State(initialValue: WorkflowDocument(file: file))
    }

    var body: some View {
        VStack(spacing: 0) {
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
                        vistaMossaDallUtente: { vistaMossaDallUtente = true },
                        mostraOutput: { nodoOutput = NodoSelezionato(id: $0) }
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

                NodeInspectorView(
                    document: document,
                    report: isMine ? runner.report : nil,
                    canRun: graph != nil && !runner.isRunning,
                    runWorkflow: runWorkflow
                )
            }
            .frame(minHeight: 240)
            .layoutPriority(1)

                if logExpanded {
                    Group {
                        switch pannelloInferiore {
                        case .log: console
                        case .storico: storico
                        }
                    }
                    .frame(minHeight: 80, idealHeight: 180)
                }
            }
            Divider()
            HStack(spacing: 10) {
                Button {
                    logExpanded.toggle()
                } label: {
                    Label(
                        pannelloInferiore == .log ? "Log di esecuzione" : "Storico",
                        systemImage: logExpanded ? "chevron.down" : "chevron.up"
                    )
                }
                .buttonStyle(.borderless)

                if logExpanded {
                    Picker("", selection: $pannelloInferiore) {
                        ForEach(PannelloInferiore.allCases, id: \.self) { voce in
                            Text(voce.titolo).tag(voce)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 180)
                }

                Spacer()

                if !runner.history.isEmpty {
                    Text("\(runner.history.count) esecuzioni")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)
        }
        .onChange(of: document.workflow.nodes.count) { _, _ in
            if !vistaMossaDallUtente { fitToContent() }
        }
        .onDeleteCommand { document.deleteSelection() }
        .sheet(item: $nodoOutput) { nodo in
            NodeOutputSheet(
                nodeID: nodo.id,
                nodeName: document.workflow.nodes.first { $0.id == nodo.id }?.name ?? nodo.id,
                runner: runner
            )
        }
        .onAppear {
            document.onSave = { file in library.replace(file) }
            // Le esecuzioni passate stanno su disco: si rileggono all'apertura.
            runner.loadHistory(for: document.file)
        }
        .toolbar {
            ToolbarItemGroup {
                addNodeMenu
                zoomControls
                Button("Centra avvio", systemImage: "scope") { centerStartGroup() }
                    .labelStyle(.titleAndIcon)
                    .help("Centra il gruppo collegato al nodo di avvio")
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

    private func runWorkflow() {
        document.save()
        runner.run(document.file)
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
                Button(action: runWorkflow) {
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
            TextField(
                "Nome del workflow",
                text: Binding(
                    get: { document.workflow.name },
                    set: { document.rinominaWorkflow($0) }
                )
            )
            .textFieldStyle(.plain)
            .font(.callout.weight(.semibold))
            .frame(maxWidth: 220)
            .help("Il nome del workflow: si modifica qui")

            Divider().frame(height: 14)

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

    // MARK: - Storico

    private var storico: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Storico delle esecuzioni")
                    .font(.callout.weight(.medium))
                Spacer()
                if let ultima = runner.history.first {
                    Text("ultima \(ultima.startedAt, format: .dateTime.hour().minute())")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Svuota", systemImage: "trash") {
                        runner.clearHistory(for: document.file)
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            Divider()

            if runner.history.isEmpty {
                VStack {
                    Spacer()
                    Text("Nessuna esecuzione ancora. Premi Run: da lì in poi resta qui quando, quanto e com'è andata.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(runner.history.enumerated()), id: \.element.id) { indice, riga in
                            rigaStorico(riga, numero: runner.history.count - indice)
                            Divider()
                        }
                    }
                }
            }
        }
        .background(.background)
    }

    private func rigaStorico(_ riga: RunRecord, numero: Int) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: simboloStorico(riga.status))
                .foregroundStyle(coloreStorico(riga.status))
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("#\(numero)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                    Text(riga.startedAt, format: .dateTime.day().month().hour().minute().second())
                        .font(.caption.monospacedDigit())
                    Text("· \(riga.successi)/\(riga.nodes.count) nodi")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let errore = riga.nodes.first(where: { $0.status == .failure })?.message {
                    Text(errore)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)

            Text(String(format: "%.2fs", riga.duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .contentShape(.rect)
    }

    private func simboloStorico(_ stato: RunStatus) -> String {
        switch stato {
        case .success: "checkmark.circle.fill"
        case .failure: "xmark.circle.fill"
        case .cancelled: "stop.circle.fill"
        }
    }

    private func coloreStorico(_ stato: RunStatus) -> Color {
        switch stato {
        case .success: .green
        case .failure: .red
        case .cancelled: .orange
        }
    }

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

    private func centerStartGroup() {
        let workflow = document.workflow
        guard let first = workflow.nodes.first(where: { $0.type == "trigger.manual" }) ?? workflow.nodes.first else { return }
        var neighbors: [String: [String]] = [:]
        for edge in workflow.connections {
            neighbors[edge.from, default: []].append(edge.to)
            neighbors[edge.to, default: []].append(edge.from)
        }
        var group: Set<String> = [first.id]
        var pending = [first.id]
        while let current = pending.popLast() {
            for neighbor in neighbors[current, default: []] where group.insert(neighbor).inserted {
                pending.append(neighbor)
            }
        }
        vistaMossaDallUtente = true
        fitToContent(workflow.nodes.filter { group.contains($0.id) })
    }

    /// Inquadra tutti i nodi nella vista.
    private func fitToContent(_ nodes: [WorkflowNode]? = nil) {
        let posizioni = (nodes ?? document.workflow.nodes).compactMap(\.position)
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
        let nuovoZoom = min(1, max(0.3, min(scalaX, scalaY)))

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


/// Le due facce del pannello in basso.
enum PannelloInferiore: String, CaseIterable {
    case log
    case storico

    var titolo: String {
        switch self {
        case .log: "Log"
        case .storico: "Storico"
        }
    }
}


/// Il nodo di cui è aperto l'output.
struct NodoSelezionato: Identifiable {
    let id: String
}
