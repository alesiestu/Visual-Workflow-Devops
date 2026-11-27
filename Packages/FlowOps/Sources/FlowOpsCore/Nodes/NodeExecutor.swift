import Foundation

/// Un tipo di nodo sa fare una cosa sola: prendere un input e produrre un output.
///
/// Tutto il resto (ordine, log, errori, salto dei rami a valle) è compito del motore.
public protocol NodeExecutor: Sendable {
    /// Valore che i file di workflow mettono in `type`, es. `shell`.
    var typeIdentifier: String { get }

    /// Nome del nodo nella libreria dell'interfaccia.
    var displayName: String { get }

    /// Nome di un simbolo SF da usare come icona.
    var symbolName: String { get }

    /// Esegue il nodo. Lanciare un errore significa "nodo fallito": il motore
    /// lo registra e salta i nodi a valle.
    func execute(
        node: WorkflowNode,
        input: NodeInput,
        context: ExecutionContext
    ) async throws -> JSONValue

    /// Parametri di default, usati quando si crea un nodo nuovo dalla libreria.
    var defaultParameters: [String: JSONValue] { get }
}

extension NodeExecutor {
    public var defaultParameters: [String: JSONValue] { [:] }
    public var displayName: String { typeIdentifier }
    public var symbolName: String { "square.dashed" }
}

/// Input di un nodo: gli output dei nodi a monte, nell'ordine delle connessioni.
public struct NodeInput: Sendable {
    public let values: [JSONValue]

    public init(values: [JSONValue]) {
        self.values = values
    }

    public static let empty = NodeInput(values: [])

    /// Output del primo nodo a monte.
    public var primary: JSONValue? { values.first }

    /// Testo da passare al processo figlio.
    ///
    /// Convenzione del progetto: se l'output a monte è un oggetto con il campo `text`,
    /// quel campo è la forma "da pipe"; altrimenti si usa il valore nudo.
    public var text: String {
        primary?.pipeText ?? ""
    }
}

/// Contesto passato ai nodi durante una run.
public struct ExecutionContext: Sendable {
    public let runID: UUID
    public let workflowName: String
    /// Variabili d'ambiente aggiuntive per i processi figli.
    public let environment: [String: String]
    /// Cartella di lavoro di default per i nodi che eseguono comandi.
    public let workingDirectory: String?
    /// Timeout per i nodi che non ne impostano uno proprio. `0` = nessun limite.
    public let defaultTimeout: TimeInterval
    /// Output dei nodi già eseguiti in questa run, per id del nodo: è quello
    /// che permette a un nodo di riprendere il risultato di un altro per nome,
    /// anche se non è il suo nodo a monte.
    public let outputs: [String: JSONValue]

    private let emit: @Sendable (ExecutionEvent) -> Void

    public init(
        runID: UUID,
        workflowName: String,
        environment: [String: String] = [:],
        workingDirectory: String? = nil,
        defaultTimeout: TimeInterval = 60,
        outputs: [String: JSONValue] = [:],
        emit: @escaping @Sendable (ExecutionEvent) -> Void = { _ in }
    ) {
        self.runID = runID
        self.workflowName = workflowName
        self.environment = environment
        self.workingDirectory = workingDirectory
        self.defaultTimeout = defaultTimeout
        self.outputs = outputs
        self.emit = emit
    }

    /// Manda una riga alla console.
    public func log(_ line: String, nodeID: String, stream: LogStream = .standardOutput) {
        emit(.nodeOutput(nodeID: nodeID, stream: stream, line: line, timestamp: Date()))
    }

    /// Nome della variabile d'ambiente che porta l'output di un nodo.
    ///
    /// L'id del nodo è il suo "tag": `uso-disco` diventa `FLOW_OUT_USO_DISCO`,
    /// e qualsiasi nodo a valle può leggerlo senza esserci collegato.
    public static func outputVariableName(forNodeID nodeID: String) -> String {
        let ammessi = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        var nome = String(
            nodeID.uppercased().map { ammessi.contains($0) ? $0 : "_" }
        )
        if nome.isEmpty { nome = "NODO" }
        if let primo = nome.first, primo.isNumber { nome = "_" + nome }
        return "FLOW_OUT_" + nome
    }

    /// Le variabili con gli output dei nodi già eseguiti in questa run.
    ///
    /// Per ogni nodo: il testo in `FLOW_OUT_<TAG>`, e il suo JSON aperto in
    /// `FLOW_OUT_<TAG>_1`, `_2`, … (o `_<CAMPO>`) più `_JSON` e `_COUNT`.
    public var outputVariables: [String: String] {
        var risultato: [String: String] = [:]
        for (nodeID, valore) in outputs {
            let base = Self.outputVariableName(forNodeID: nodeID)
            risultato[base] = valore.pipeText
            if let json = valore["json"] {
                risultato.merge(StructuredOutput.variables(base: base, json: json)) { _, nuovo in
                    nuovo
                }
            }
        }
        return risultato
    }
}
