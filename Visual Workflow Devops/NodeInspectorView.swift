import FlowOpsCore
import SwiftUI

/// Pannello di destra: i parametri di ciò che è selezionato sul canvas.
struct NodeInspectorView: View {
    let document: WorkflowDocument

    /// Nodo di cui è aperto l'editor a tutta finestra.
    @State private var scriptAEditor: ScriptEditing?

    struct ScriptEditing: Identifiable {
        let id: String
    }

    /// Interpreti proposti dal menu rapido accanto al campo.
    static let interpretiComuni = [
        "/bin/zsh",
        "/bin/bash",
        "/bin/sh",
        "/usr/bin/python3",
    ]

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
        .frame(minWidth: 280, idealWidth: 360, maxWidth: 560)
        .background(.background)
        .sheet(item: $scriptAEditor) { editing in
            ScriptSheet(document: document, nodeID: editing.id)
        }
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
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                TextField("Nome", text: nameBinding(node))
                    .textFieldStyle(.roundedBorder)
                    .font(.body.weight(.medium))

                HStack(spacing: 6) {
                    Text(node.id)
                        .textSelection(.enabled)
                    Text("·")
                    Text(node.type)
                    Spacer()
                }
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
            }
            .padding(14)

            Divider()

            switch node.type {
            case "shell":
                shellParameters(node)
            case "trigger.manual":
                triggerParameters(node)
                Spacer()
            default:
                Text("I parametri di questo tipo di nodo si modificano a mano nel file.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(14)
                Spacer()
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
            .padding(14)
        }
    }

    // MARK: - Nodo shell

    private func shellParameters(_ node: WorkflowNode) -> some View {
        let script = parametroTesto(node, "script")

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Script")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(script.wrappedValue.split(separator: "\n", omittingEmptySubsequences: false).count) righe")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                Button {
                    scriptAEditor = ScriptEditing(id: node.id)
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(.borderless)
                .help("Scrivi lo script in una finestra grande")
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 6)

            ScriptEditorView(text: script)
                .frame(minHeight: 150, maxHeight: .infinity)
                .overlay(Rectangle().strokeBorder(.separator), alignment: .top)
                .overlay(Rectangle().strokeBorder(.separator), alignment: .bottom)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if ShellExecutor.hasShebang(script.wrappedValue) {
                        Label(
                            "Lo script dichiara il proprio interprete nella prima riga: userà quello.",
                            systemImage: "info.circle"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    } else {
                        campo("Interprete") {
                            HStack(spacing: 4) {
                                TextField(
                                    ShellExecutor.defaultShell,
                                    text: parametroTesto(node, "shell")
                                )
                                .textFieldStyle(.roundedBorder)

                                Menu {
                                    ForEach(Self.interpretiComuni, id: \.self) { interprete in
                                        Button(interprete) {
                                            document.updateNode(node.id) {
                                                $0.parameters["shell"] = .string(interprete)
                                            }
                                        }
                                    }
                                } label: {
                                    Image(systemName: "chevron.up.chevron.down")
                                }
                                .menuStyle(.borderlessButton)
                                .menuIndicator(.hidden)
                                .frame(width: 22)
                                .help("Interpreti usati di frequente")
                            }
                        }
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
                .padding(14)
            }
            .frame(maxHeight: 230)
        }
    }

    @ViewBuilder
    private func triggerParameters(_ node: WorkflowNode) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            campo("Payload iniziale") {
                TextField("vuoto", text: parametroTesto(node, "payload"))
                    .textFieldStyle(.roundedBorder)
            }
            Text("Il payload diventa l'input del primo nodo collegato.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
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

// MARK: - Editor a tutta finestra

/// Lo stesso script, in grande: per quando il pannello laterale sta stretto.
struct ScriptSheet: View {
    let document: WorkflowDocument
    let nodeID: String

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "terminal")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(node?.name ?? nodeID)
                        .font(.headline)
                    Text(interprete)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Fine") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(14)

            Divider()

            ScriptEditorView(text: scriptBinding, fontSize: 13)

            Divider()

            HStack {
                Text(
                    "Le variabili del nodo sono FLOW_INPUT, FLOW_NODE_ID, FLOW_RUN_ID e FLOW_WORKFLOW. "
                        + "Con uno shebang in prima riga lo script usa il proprio interprete."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(12)
        }
        // Dimensione esplicita: con i soli minimi lo sheet si stringe attorno
        // alla text view, che non ha una dimensione propria da dichiarare.
        .frame(width: 900, height: 640)
        .onDisappear { document.save() }
    }

    private var node: WorkflowNode? {
        document.workflow.nodes.first { $0.id == nodeID }
    }

    private var interprete: String {
        guard let node else { return "" }
        let script = node.parameters["script"]?.plainText ?? ""
        if ShellExecutor.hasShebang(script) {
            return String(script.split(separator: "\n").first ?? "")
        }
        return node.parameters["shell"]?.stringValue ?? ShellExecutor.defaultShell
    }

    private var scriptBinding: Binding<String> {
        Binding(
            get: { node?.parameters["script"]?.plainText ?? "" },
            set: { nuovo in
                document.editNode(nodeID) { $0.parameters["script"] = .string(nuovo) }
            }
        )
    }
}
