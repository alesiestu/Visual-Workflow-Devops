import FlowOpsCore
import SwiftUI

/// Il workflow selezionato: intestazione, nodi in ordine di esecuzione e console.
///
/// Nessun canvas: quello è il blocco 3. Qui conta poter premere Run e vedere
/// cosa succede.
struct WorkflowDetailView: View {
    let file: WorkflowFile
    /// Oggetto @Observable: la vista si aggiorna sulle proprietà che legge.
    let runner: WorkflowRunner

    var body: some View {
        VSplitView {
            VStack(alignment: .leading, spacing: 0) {
                header
                Divider()
                nodeList
            }
            .frame(minHeight: 180)

            console
                .frame(minHeight: 140)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if runner.isRunning {
                    Button(role: .destructive) {
                        runner.stop()
                    } label: {
                        Label("Stop", systemImage: "stop.fill")
                    }
                    .help("Interrompe la run e termina il processo in corso")
                } else {
                    Button {
                        runner.run(file)
                    } label: {
                        Label("Run", systemImage: "play.fill")
                    }
                    .disabled(graph == nil)
                    .keyboardShortcut("r", modifiers: .command)
                    .help("Esegue il workflow")
                }
            }
        }
        .navigationTitle(file.workflow.name)
        .navigationSubtitle(file.url.lastPathComponent)
    }

    // MARK: - Intestazione

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(file.workflow.name)
                    .font(.title2.weight(.semibold))
                Spacer()
                statusChip
            }

            if let graph {
                Text(graph.executionOrder.joined(separator: "  →  "))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else if let graphError {
                Label(graphError, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
            }
        }
        .padding(16)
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
        .font(.callout.weight(.medium))
        .labelStyle(.titleAndIcon)
    }

    // MARK: - Nodi

    private var nodeList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(orderedNodes, id: \.id) { node in
                    nodeRow(node)
                    Divider()
                }
            }
        }
    }

    private func nodeRow(_ node: WorkflowNode) -> some View {
        HStack(alignment: .top, spacing: 12) {
            stateIcon(for: node)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: symbolName(for: node.type))
                        .foregroundStyle(.secondary)
                    Text(node.name)
                        .fontWeight(.medium)
                    Text(node.type)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: .capsule)
                }

                if let script = node.parameters["script"]?.stringValue {
                    Text(script.split(separator: "\n").first.map(String.init) ?? script)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else if let payload = node.parameters["payload"], !payload.isNull {
                    Text("payload: \(payload.plainText)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if isMine, let result = runner.report?.result(for: node.id) {
                Text(String(format: "%.2fs", result.duration))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(.rect)
    }

    @ViewBuilder
    private func stateIcon(for node: WorkflowNode) -> some View {
        if runner.runningNodeID == node.id {
            ProgressView()
                .controlSize(.small)
        } else if isMine, let state = runner.state(of: node.id) {
            switch state {
            case .success:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .failure:
                Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
            case .skipped:
                Image(systemName: "minus.circle").foregroundStyle(.secondary)
            case .cancelled:
                Image(systemName: "stop.circle").foregroundStyle(.orange)
            }
        } else {
            Image(systemName: "circle").foregroundStyle(.tertiary)
        }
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
        .background(.background.secondary)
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

    // MARK: - Dati derivati

    /// I log mostrati sono solo quelli dell'ultima run di questo workflow.
    private var isMine: Bool {
        runner.lastRunWorkflowID == file.id
    }

    private var lines: [WorkflowRunner.LogLine] {
        isMine ? runner.lines : []
    }

    private var graph: WorkflowGraph? {
        try? WorkflowGraph(workflow: file.workflow)
    }

    private var graphError: String? {
        do {
            _ = try WorkflowGraph(workflow: file.workflow)
            return nil
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// I nodi in ordine di esecuzione; se il grafo non è valido, nell'ordine del file.
    private var orderedNodes: [WorkflowNode] {
        guard let graph else { return file.workflow.nodes }
        return graph.executionOrder.compactMap { graph.node($0) }
    }

    private func symbolName(for type: String) -> String {
        NodeRegistry.standard.executor(for: type)?.symbolName ?? "questionmark.square.dashed"
    }
}
