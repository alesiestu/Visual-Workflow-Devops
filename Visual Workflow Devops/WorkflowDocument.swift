import Foundation
import FlowOpsCore
import Observation

/// Il workflow aperto nell'editor: modifiche, selezione e salvataggio su file.
///
/// Il file `.flowops.json` resta la verità: ogni modifica conclusa viene
/// scritta su disco, così quello che vedi sul canvas è quello che esegue il
/// motore e quello che finisce in git.
@Observable
final class WorkflowDocument {

    enum Selection: Hashable {
        case node(String)
        case connection(Connection)
    }

    private(set) var file: WorkflowFile
    private var chats: [String: NodeChat] = [:]

    func chat(for id: String) -> NodeChat {
        if let existing = chats[id] { return existing }
        let chat = NodeChat()
        chats[id] = chat
        return chat
    }

    var selection: Selection?
    private(set) var saveError: String?

    /// Chiamata dopo ogni salvataggio, per tenere allineata la sidebar.
    var onSave: ((WorkflowFile) -> Void)?

    var workflow: Workflow { file.workflow }
    var url: URL { file.url }

    init(file: WorkflowFile) {
        self.file = file
        assignMissingPositions()
    }

    var selectedNode: WorkflowNode? {
        guard case .node(let id) = selection else { return nil }
        return workflow.nodes.first { $0.id == id }
    }

    // MARK: - Modifiche

    /// Sposta un nodo. Durante il trascinamento `save` è falso: si salva al rilascio.
    func move(nodeID: String, to position: CanvasPoint, save shouldSave: Bool = true) {
        guard let index = file.workflow.nodes.firstIndex(where: { $0.id == nodeID }) else { return }
        file.workflow.nodes[index].position = position
        if shouldSave { save() }
    }

    func updateNode(_ nodeID: String, transform: (inout WorkflowNode) -> Void) {
        guard let index = file.workflow.nodes.firstIndex(where: { $0.id == nodeID }) else { return }
        transform(&file.workflow.nodes[index])
        save()
    }

    /// Come `updateNode`, ma il salvataggio aspetta la fine della digitazione:
    /// l'inspector scrive a ogni carattere, il disco no.
    func editNode(_ nodeID: String, transform: (inout WorkflowNode) -> Void) {
        guard let index = file.workflow.nodes.firstIndex(where: { $0.id == nodeID }) else { return }
        transform(&file.workflow.nodes[index])
        saveSoon()
    }

    /// Aggiunge un nodo della libreria, con i parametri di default del suo tipo.
    @discardableResult
    func addNode(ofType type: String, at position: CanvasPoint, after source: WorkflowNode? = nil) -> WorkflowNode? {
        guard let executor = NodeRegistry.standard.executor(for: type) else { return nil }

        var parameters = executor.defaultParameters
        if type == "shell" { parameters["shell"] = .string("/bin/bash") }
        if type == "shell", source?.type == "trigger.manual" || !workflow.nodes.contains(where: { $0.type == "shell" }) {
            parameters["script"] = .string(#"echo "Ciao""#)
        }
        let node = WorkflowNode(
            id: uniqueID(startingFrom: type.split(separator: ".").last.map(String.init) ?? "nodo"),
            type: type,
            name: executor.displayName,
            position: position,
            parameters: parameters
        )
        file.workflow.nodes.append(node)
        if let source { file.workflow.connections.append(Connection(from: source.id, to: node.id)) }
        selection = .node(node.id)
        save()
        return node
    }

    func rinominaWorkflow(_ nuovo: String) {
        file.workflow.name = nuovo
        saveSoon()
    }

    /// Cambia il tag di un nodo (il suo id) tenendo insieme le connessioni.
    /// Restituisce il motivo del rifiuto, o `nil` se è andata.
    @discardableResult
    func renameNode(_ vecchio: String, to nuovo: String) -> String? {
        let pulito = nuovo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pulito.isEmpty else { return "Il tag non può essere vuoto." }
        guard pulito != vecchio else { return nil }
        guard !workflow.nodes.contains(where: { $0.id == pulito }) else {
            return "Esiste già un nodo con il tag \"\(pulito)\"."
        }
        guard let index = file.workflow.nodes.firstIndex(where: { $0.id == vecchio }) else {
            return "Il nodo non esiste più."
        }

        chats[pulito] = chats.removeValue(forKey: vecchio)
        file.workflow.nodes[index].id = pulito
        for indice in file.workflow.connections.indices {
            if file.workflow.connections[indice].from == vecchio {
                file.workflow.connections[indice].from = pulito
            }
            if file.workflow.connections[indice].to == vecchio {
                file.workflow.connections[indice].to = pulito
            }
        }
        if selection == .node(vecchio) { selection = .node(pulito) }
        save()
        return nil
    }

    /// I nodi che il motore avrà già eseguito quando tocca a questo: sono
    /// quelli il cui output si può riprendere per nome.
    func nodiPrecedenti(di nodeID: String) -> [WorkflowNode] {
        guard let graph = try? WorkflowGraph(workflow: workflow),
              let posizione = graph.executionOrder.firstIndex(of: nodeID)
        else { return [] }
        return graph.executionOrder[..<posizione].compactMap { graph.node($0) }
    }

    func duplicateNode(_ nodeID: String) {
        guard let node = workflow.nodes.first(where: { $0.id == nodeID }) else { return }
        var copy = node
        copy.id = uniqueID(startingFrom: node.id)
        copy.position = CanvasPoint(
            x: (node.position?.x ?? 0) + 40,
            y: (node.position?.y ?? 0) + 40
        )
        file.workflow.nodes.append(copy)
        selection = .node(copy.id)
        save()
    }

    /// Elimina ciò che è selezionato: un nodo con le sue connessioni, o una connessione.
    func deleteSelection() {
        switch selection {
        case .node(let id):
            chats.removeValue(forKey: id)?.task?.cancel()
            file.workflow.nodes.removeAll { $0.id == id }
            file.workflow.connections.removeAll { $0.from == id || $0.to == id }
            selection = nil
            save()
        case .connection(let connection):
            file.workflow.connections.removeAll { $0 == connection }
            selection = nil
            save()
        case nil:
            break
        }
    }

    /// Collega due nodi, se il collegamento ha senso.
    @discardableResult
    func connect(from: String, to: String) -> Bool {
        guard from != to else { return false }
        guard workflow.nodes.contains(where: { $0.id == from }),
              workflow.nodes.contains(where: { $0.id == to })
        else { return false }
        guard !workflow.connections.contains(where: { $0.from == from && $0.to == to }) else {
            return false
        }

        // Rifiuta i cicli: il motore non saprebbe in che ordine eseguire.
        var candidato = file.workflow
        candidato.connections.append(Connection(from: from, to: to))
        guard (try? WorkflowGraph(workflow: candidato)) != nil else { return false }

        file.workflow = candidato
        save()
        return true
    }

    // MARK: - Salvataggio

    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    /// Salva poco dopo l'ultima modifica, per non scrivere a ogni tasto premuto.
    func saveSoon() {
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    func save() {
        pendingSave?.cancel()
        do {
            try file.workflow.write(to: file.url)
            saveError = nil
            onSave?(file)
        } catch {
            saveError = "Non riesco a salvare \(file.url.lastPathComponent): \(error.localizedDescription)"
        }
    }

    // MARK: - Posizioni

    /// I workflow scritti a mano possono non avere posizioni: le calcolo dal grafo,
    /// una colonna per livello di profondità.
    private func assignMissingPositions() {
        guard file.workflow.nodes.contains(where: { $0.position == nil }) else { return }
        guard let graph = try? WorkflowGraph(workflow: file.workflow) else {
            for index in file.workflow.nodes.indices where file.workflow.nodes[index].position == nil {
                file.workflow.nodes[index].position = CanvasPoint(x: 60, y: 60 + Double(index) * 120)
            }
            return
        }

        var depth: [String: Int] = [:]
        for nodeID in graph.executionOrder {
            let upstream = graph.incoming[nodeID, default: []]
            depth[nodeID] = upstream.isEmpty ? 0 : (upstream.compactMap { depth[$0] }.max() ?? 0) + 1
        }

        var usedRows: [Int: Int] = [:]
        for nodeID in graph.executionOrder {
            guard let index = file.workflow.nodes.firstIndex(where: { $0.id == nodeID }),
                  file.workflow.nodes[index].position == nil
            else { continue }
            let column = depth[nodeID] ?? 0
            let row = usedRows[column, default: 0]
            usedRows[column] = row + 1
            file.workflow.nodes[index].position = CanvasPoint(
                x: 60 + Double(column) * 220,
                y: 60 + Double(row) * 130
            )
        }
    }

    private func uniqueID(startingFrom base: String) -> String {
        let esistenti = Set(workflow.nodes.map(\.id))
        if !esistenti.contains(base) { return base }
        var contatore = 2
        while esistenti.contains("\(base)-\(contatore)") { contatore += 1 }
        return "\(base)-\(contatore)"
    }
}
