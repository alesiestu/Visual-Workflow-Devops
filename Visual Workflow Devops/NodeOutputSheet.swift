import FlowOpsCore
import SwiftUI

/// L'output di un nodo, in grande e mentre succede.
///
/// La console in basso mescola le righe di tutti i nodi: qui si guarda un
/// nodo solo, con stdout e stderr distinti, e le righe compaiono mentre lo
/// script le stampa.
struct NodeOutputSheet: View {
    let nodeID: String
    let nodeName: String
    let runner: WorkflowRunner

    @Environment(\.dismiss) private var dismiss
    @State private var soloErrori = false

    private var righe: [WorkflowRunner.LogLine] {
        let tutte = runner.lines(for: nodeID)
        return soloErrori ? tutte.filter { $0.kind == .error || $0.kind == .failure } : tutte
    }

    private var inEsecuzione: Bool {
        runner.runningNodeID == nodeID
    }

    private var risultato: NodeResult? {
        runner.report?.result(for: nodeID)
    }

    var body: some View {
        VStack(spacing: 0) {
            intestazione

            Divider()

            if righe.isEmpty {
                VStack(spacing: 6) {
                    Spacer()
                    Text(inEsecuzione ? "In esecuzione: le righe compaiono qui mentre arrivano." : "Questo nodo non ha stampato niente.")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                corpo
            }

            Divider()

            piede
        }
        .frame(width: 860, height: 560)
    }

    private var intestazione: some View {
        HStack(spacing: 10) {
            Image(systemName: "text.viewfinder")
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 1) {
                Text(nodeName)
                    .font(.headline)
                Text(nodeID)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }

            Spacer()

            stato

            Button("Fine") { dismiss() }
                .keyboardShortcut(.defaultAction)
        }
        .padding(14)
    }

    @ViewBuilder
    private var stato: some View {
        if inEsecuzione {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("in esecuzione")
                    .foregroundStyle(.blue)
            }
            .font(.callout)
        } else if let risultato {
            Label(
                descrizione(risultato.status) + String(format: " · %.2fs", risultato.duration),
                systemImage: simbolo(risultato.status)
            )
            .font(.callout)
            .foregroundStyle(colore(risultato.status))
        }
    }

    private var corpo: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(righe) { riga in
                        HStack(alignment: .top, spacing: 8) {
                            Text(riga.time, format: .dateTime.hour().minute().second())
                                .foregroundStyle(.tertiary)
                            Text(riga.text)
                                .foregroundStyle(colore(riga.kind))
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .font(.caption.monospaced())
                        .id(riga.id)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(.background.secondary)
            .onChange(of: righe.count) { _, _ in
                // Mentre gira si resta in fondo, come in un terminale.
                if let ultima = righe.last?.id {
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(ultima, anchor: .bottom)
                    }
                }
            }
        }
    }

    private var piede: some View {
        HStack(spacing: 12) {
            Text("\(righe.count) righe")
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle("Solo errori", isOn: $soloErrori)
                .toggleStyle(.checkbox)
                .font(.caption)

            Spacer()

            if let messaggio = risultato?.message {
                Text(messaggio)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(1)
            }

            Button("Copia tutto", systemImage: "doc.on.doc") {
                copia(righe.map(\.text).joined(separator: "\n"))
            }
            .font(.caption)
        }
        .padding(12)
    }

    // MARK: - Aspetto

    private func colore(_ kind: WorkflowRunner.LogLine.Kind) -> Color {
        switch kind {
        case .error, .failure: .red
        case .success: .green
        case .skipped: .orange
        case .info: .secondary
        case .output: .primary
        }
    }

    private func colore(_ stato: NodeRunStatus) -> Color {
        switch stato {
        case .success: .green
        case .failure: .red
        case .skipped, .cancelled: .orange
        }
    }

    private func simbolo(_ stato: NodeRunStatus) -> String {
        switch stato {
        case .success: "checkmark.circle.fill"
        case .failure: "xmark.circle.fill"
        case .skipped: "minus.circle"
        case .cancelled: "stop.circle"
        }
    }

    private func descrizione(_ stato: NodeRunStatus) -> String {
        switch stato {
        case .success: "riuscito"
        case .failure: "fallito"
        case .skipped: "saltato"
        case .cancelled: "annullato"
        }
    }

    private func copia(_ testo: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(testo, forType: .string)
    }
}
