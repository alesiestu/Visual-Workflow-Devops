import AppKit
import FlowOpsCore
import SwiftUI

/// Pannello di destra: i parametri di ciò che è selezionato sul canvas.
struct NodeInspectorView: View {
    let document: WorkflowDocument
    let report: ExecutionReport?
    let canRun: Bool
    let runWorkflow: () -> Void

    /// Nodo di cui è aperto l'editor a tutta finestra.
    @State private var scriptAEditor: ScriptEditing?
    /// Script aperto in un editor esterno, con le modifiche che rientrano.
    @State private var sessioneEsterna = ExternalEditorSession()
    /// Nodo di cui si sta cambiando il tag.
    @State private var nodoDaRinominare: ScriptEditing?
    @State private var nuovoTag = ""
    @State private var erroreTag: String?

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
        .onChange(of: document.selection) { _, _ in
            // La sessione esterna vale per il nodo che era selezionato.
            sessioneEsterna.stop()
        }
        .onChange(of: scriptDelNodoSelezionato) { _, nuovo in
            // Modifiche fatte qui dentro: tienile allineate nel file esterno.
            if let nuovo { sessioneEsterna.aggiornaFile(con: nuovo) }
        }
        .onDisappear { sessioneEsterna.stop() }
        .alert(
            "Tag del nodo",
            isPresented: Binding(
                get: { nodoDaRinominare != nil },
                set: { if !$0 { nodoDaRinominare = nil } }
            ),
            presenting: nodoDaRinominare
        ) { nodo in
            TextField("tag", text: $nuovoTag)
            Button("Rinomina") {
                erroreTag = document.renameNode(nodo.id, to: nuovoTag)
                nodoDaRinominare = nil
            }
            Button("Annulla", role: .cancel) { nodoDaRinominare = nil }
        } message: { _ in
            Text(
                "Il tag identifica il nodo nelle connessioni e nella variabile "
                    + "FLOW_OUT_… con cui gli altri script ne leggono l'output."
            )
        }
        .alert(
            "Non posso rinominare",
            isPresented: Binding(get: { erroreTag != nil }, set: { if !$0 { erroreTag = nil } })
        ) {
            Button("Ho capito", role: .cancel) { erroreTag = nil }
        } message: {
            Text(erroreTag ?? "")
        }
    }

    private func copia(_ testo: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(testo, forType: .string)
    }

    private var scriptDelNodoSelezionato: String? {
        guard case .node(let id) = document.selection,
              let node = document.workflow.nodes.first(where: { $0.id == id })
        else { return nil }
        return node.parameters["script"]?.plainText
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


            }
            .padding(14)

            Divider()

            if node.type == "shell" {
                let result = report?.result(for: node.id)
                resultField("Input ricevuto", text: result?.inputText ?? "",
                            empty: result == nil ? "Esegui il workflow per vedere l’input" : "Nessun input")
                    .padding(14)
            }

            switch node.type {
            case "shell":
                shellParameters(node)
            case "trigger.manual":
                triggerParameters(node)
                outputSection(node)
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

    private func outputSection(_ node: WorkflowNode) -> some View {
        let result = report?.result(for: node.id)
        return VStack(alignment: .leading, spacing: 6) {
            resultField("Output prodotto", text: result?.output?.pipeText ?? "",
                        empty: result == nil ? "In attesa di esecuzione" : "Nessun output")
            if let message = result?.message {
                Text(verbatim: message).foregroundStyle(.red).textSelection(.enabled)
            }
            jsonSection(node, output: result?.output)
        }
        .padding(14)
    }

    /// Il JSON del nodo, voce per voce, con la variabile per riprenderla.
    @ViewBuilder
    private func jsonSection(_ node: WorkflowNode, output: JSONValue?) -> some View {
        if let json = output?["json"] {
            let base = ExecutionContext.outputVariableName(forNodeID: node.id)
            let voci = vociJSON(json, base: base)
            let daScript = output?["jsonSource"]?.stringValue == "script"

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("JSON del nodo").font(.caption.bold())
                    Text(daScript ? "costruito dallo script" : "righe dell'output")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Copia") { copia(json.jsonString(prettyPrinted: true)) }
                        .buttonStyle(.borderless)
                        .font(.caption2)
                }

                if voci.isEmpty {
                    Text("Nessuna voce.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(voci.prefix(12), id: \.variabile) { voce in
                            Button {
                                copia(voce.variabile)
                            } label: {
                                HStack(spacing: 6) {
                                    Text(voce.etichetta)
                                        .frame(minWidth: 18, alignment: .trailing)
                                        .foregroundStyle(.tertiary)
                                    Text(voce.valore)
                                        .lineLimit(1)
                                    Spacer(minLength: 8)
                                    Text(voce.variabile)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .font(.caption2.monospaced())
                            }
                            .buttonStyle(.plain)
                            .help("Copia \(voce.variabile)")
                        }
                        if voci.count > 12 {
                            Text("… e altre \(voci.count - 12) voci")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
    }

    private func vociJSON(
        _ json: JSONValue,
        base: String
    ) -> [(etichetta: String, valore: String, variabile: String)] {
        switch json {
        case .array(let elementi):
            // Si conta da 1, come le righe di un file.
            return elementi.enumerated().map { indice, elemento in
                ("\(indice + 1)", elemento.pipeText, "$\(base)_\(indice + 1)")
            }
        case .object(let campi):
            return campi.sorted { $0.key < $1.key }.map { chiave, valore in
                (chiave, valore.pipeText, "$\(base)_\(StructuredOutput.nomeVariabile(da: chiave))")
            }
        default:
            return []
        }
    }

    private func resultField(_ title: String, text: String, empty: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.caption.bold())
                Spacer()
                if !text.isEmpty {
                    Button("Copia") { copia(text) }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Copia " + title.lowercased())
                }
            }
            if text.isEmpty {
                Text(empty).font(.caption).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    Text(verbatim: text)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 70)
            }
        }
    }

    // MARK: - Nodo shell

    private func shellParameters(_ node: WorkflowNode) -> some View {
        let script = parametroTesto(node, "script")

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(node.parameters["shell"]?.stringValue == "/bin/bash" && !ShellExecutor.hasShebang(script.wrappedValue) ? "Script Bash" : "Script")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(script.wrappedValue.split(separator: "\n", omittingEmptySubsequences: false).count) righe")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)

                menuEditorEsterno(node, script: script.wrappedValue)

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

            if sessioneEsterna.isActive {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                    Text("Aperto in \(sessioneEsterna.applicationName ?? "un'altra app"): quello che salvi lì rientra qui.")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    Button("Chiudi") { sessioneEsterna.stop() }
                        .buttonStyle(.borderless)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
            } else if let errore = sessioneEsterna.errore {
                Label(errore, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 6)
            }

            NodeChatView(chat: document.chat(for: node.id), script: script,
                         interpreter: node.parameters["shell"]?.stringValue ?? ShellExecutor.defaultShell)

            ScriptEditorView(text: script)
                .id(node.id)
                .frame(minHeight: 150, maxHeight: .infinity)
                .clipped()
                .overlay(alignment: .top) { Divider() }
                .overlay(alignment: .bottom) { Divider() }

            HStack {
                Button(action: runWorkflow) {
                    Label("Esegui workflow", systemImage: "play.fill")
                }
                .disabled(!canRun)
                Text("⌘R")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)

            outputSection(node)
            DisclosureGroup("Opzioni avanzate") {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Button {
                        nuovoTag = node.id
                        nodoDaRinominare = ScriptEditing(id: node.id)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "tag")
                            Text(node.id)
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Il tag del nodo: click per cambiarlo")

                    Text("·")
                    Text(node.type)
                    Spacer()
                }
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)

                // Come si riprende l'output di questo nodo da un altro script.
                HStack(spacing: 6) {
                    Text("$" + ExecutionContext.outputVariableName(forNodeID: node.id))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    Button {
                        copia("$" + ExecutionContext.outputVariableName(forNodeID: node.id))
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .help("Copia la variabile che porta l'output di questo nodo")
                    Spacer()
                }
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

                    let precedenti = document.nodiPrecedenti(di: node.id)
                    if !precedenti.isEmpty {
                        Divider()
                        campo("Output degli altri nodi") {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(precedenti, id: \.id) { altro in
                                    Button {
                                        copia("$" + ExecutionContext.outputVariableName(forNodeID: altro.id))
                                    } label: {
                                        HStack(spacing: 6) {
                                            Text(altro.name)
                                                .lineLimit(1)
                                            Spacer(minLength: 8)
                                            Text("$" + ExecutionContext.outputVariableName(forNodeID: altro.id))
                                                .font(.caption2.monospaced())
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                            Image(systemName: "doc.on.doc")
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .help("Copia la variabile con l'output di \(altro.name)")
                                }
                            }
                            .font(.caption)
                        }
                    }
                }
                .padding(14)
            }
                .frame(maxHeight: 230)
            }
            .padding(12)
        }
    }

    /// Menu "apri in…": le app del Mac che sanno aprire questo tipo di script.
    private func menuEditorEsterno(_ node: WorkflowNode, script: String) -> some View {
        let estensione = ExternalEditorSession.estensione(
            script: script,
            interprete: node.parameters["shell"]?.stringValue
        )

        let preferita = ExternalEditorSession.applicazionePreferita(perEstensione: estensione)

        return Menu {
            ForEach(ExternalEditorSession.applicazioni(perEstensione: estensione), id: \.self) { app in
                Button(ExternalEditorSession.nome(diApplicazione: app)) {
                    apriFuori(node, script: script, estensione: estensione, app: app)
                }
            }
            Divider()
            Button("App predefinita di sistema") {
                apriFuori(node, script: script, estensione: estensione, app: nil)
            }
        } label: {
            Image(systemName: "arrow.up.forward.app")
        } primaryAction: {
            apriFuori(node, script: script, estensione: estensione, app: preferita)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 22)
        .help(
            preferita.map { "Apri in \(ExternalEditorSession.nome(diApplicazione: $0))" }
                ?? "Apri lo script in un editor esterno"
        )
    }

    private func apriFuori(
        _ node: WorkflowNode,
        script: String,
        estensione: String,
        app: URL?
    ) {
        sessioneEsterna.start(
            script: script,
            fileName: ExternalEditorSession.nomeFile(
                nodeID: node.id,
                nodeName: node.name,
                estensione: estensione
            ),
            application: app
        ) { nuovoScript in
            document.editNode(node.id) { $0.parameters["script"] = .string(nuovoScript) }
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
