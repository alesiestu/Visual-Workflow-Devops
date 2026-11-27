import FlowOpsCore
import SwiftUI

/// Pannello di destra: i parametri di ciò che è selezionato sul canvas.
struct NodeInspectorView: View {
    let document: WorkflowDocument

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            Divider()

            switch document.selection {
            case .node(let id):
                if let node = document.workflow.nodes.first(where: { $0.id == id }) {
                    nodeForm(node)
                } else {
                    placeholder("Il nodo non esiste più.")
                }
            case .connection(let connection):
                connectionForm(connection)
            case nil:
                placeholder(
                    """
                    Seleziona un nodo per modificarne i parametri.

                    Doppio click sul canvas per aggiungere uno script.
                    Trascina dalla pallina a destra di un nodo per collegarlo a un altro.
                    """
                )
            }
        }
        .frame(minWidth: 240, idealWidth: 290, maxWidth: 380)
        .background(.background)
    }

    private var header: some View {
        HStack {
            Text(title)
                .font(.callout.weight(.semibold))
            Spacer()
            if document.saveError != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help(document.saveError ?? "")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var title: String {
        switch document.selection {
        case .node: return "Nodo"
        case .connection: return "Connessione"
        case nil: return "Inspector"
        }
    }

    private func placeholder(_ text: String) -> some View {
        VStack {
            Spacer()
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(20)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Nodo

    private func nodeForm(_ node: WorkflowNode) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                campo("Nome") {
                    TextField("Nome", text: nameBinding(node))
                        .textFieldStyle(.roundedBorder)
                }

                campo("Identificatore") {
                    Text(node.id)
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                campo("Tipo") {
                    Text(node.type)
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                }

                Divider()

                switch node.type {
                case "shell":
                    shellParameters(node)
                case "trigger.manual":
                    triggerParameters(node)
                default:
                    Text("I parametri di questo tipo di nodo si modificano a mano nel file.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider()

                HStack {
                    Button("Duplica", systemImage: "plus.square.on.square") {
                        document.duplicateNode(node.id)
                    }
                    Spacer()
                    Button("Elimina", systemImage: "trash", role: .destructive) {
                        document.deleteSelection()
                    }
                }
                .buttonStyle(.bordered)
            }
            .padding(14)
        }
    }

    @ViewBuilder
    private func shellParameters(_ node: WorkflowNode) -> some View {
        campo("Script") {
            TextEditor(text: parametroTesto(node, "script"))
                .font(.caption.monospaced())
                .frame(minHeight: 120)
                .padding(4)
                .background(.background.secondary, in: .rect(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(.separator)
                )
        }

        campo("Shell") {
            TextField(
                ShellExecutor.defaultShell,
                text: parametroTesto(node, "shell")
            )
            .textFieldStyle(.roundedBorder)
        }

        campo("Cartella di lavoro") {
            TextField(
                "cartella del file workflow",
                text: parametroTesto(node, "workingDirectory")
            )
            .textFieldStyle(.roundedBorder)
        }

        campo("Timeout (secondi, 0 = nessuno)") {
            TextField(
                "60",
                value: parametroNumero(node, "timeoutSeconds", default: ShellExecutor.defaultTimeout),
                format: .number
            )
            .textFieldStyle(.roundedBorder)
        }

        Toggle(
            "Passa l'input su stdin",
            isOn: parametroBooleano(node, "passInputAsStdin", default: true)
        )

        Toggle(
            "Tollera exit code diverso da zero",
            isOn: parametroBooleano(node, "allowNonZeroExit", default: false)
        )
    }

    @ViewBuilder
    private func triggerParameters(_ node: WorkflowNode) -> some View {
        campo("Payload iniziale") {
            TextField("vuoto", text: parametroTesto(node, "payload"))
                .textFieldStyle(.roundedBorder)
        }
        Text("Il payload diventa l'input del primo nodo collegato.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    // MARK: - Connessione

    private func connectionForm(_ connection: Connection) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(connection.from).font(.callout.monospaced())
                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                Text(connection.to).font(.callout.monospaced())
            }

            Text("L'uscita di \(connection.from) diventa l'input di \(connection.to), su stdin e in FLOW_INPUT.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button("Elimina connessione", systemImage: "trash", role: .destructive) {
                document.deleteSelection()
            }
            .buttonStyle(.bordered)

            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Pezzi

    private func campo<Content: View>(
        _ label: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            content()
        }
    }

    // MARK: - Binding verso i parametri

    private func nameBinding(_ node: WorkflowNode) -> Binding<String> {
        Binding(
            get: { node.name },
            set: { nuovo in document.editNode(node.id) { $0.name = nuovo } }
        )
    }

    private func parametroTesto(_ node: WorkflowNode, _ key: String) -> Binding<String> {
        Binding(
            get: { node.parameters[key]?.plainText ?? "" },
            set: { nuovo in
                document.editNode(node.id) { nodo in
                    if nuovo.isEmpty {
                        nodo.parameters.removeValue(forKey: key)
                    } else {
                        nodo.parameters[key] = .string(nuovo)
                    }
                }
            }
        )
    }

    private func parametroNumero(
        _ node: WorkflowNode,
        _ key: String,
        default valorePredefinito: Double
    ) -> Binding<Double> {
        Binding(
            get: { node.parameters[key]?.doubleValue ?? valorePredefinito },
            set: { nuovo in
                document.editNode(node.id) { $0.parameters[key] = .double(nuovo) }
            }
        )
    }

    private func parametroBooleano(
        _ node: WorkflowNode,
        _ key: String,
        default valorePredefinito: Bool
    ) -> Binding<Bool> {
        Binding(
            get: { node.parameters[key]?.boolValue ?? valorePredefinito },
            set: { nuovo in
                document.updateNode(node.id) { $0.parameters[key] = .bool(nuovo) }
            }
        )
    }
}
