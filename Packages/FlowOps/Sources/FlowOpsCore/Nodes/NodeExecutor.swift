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
        guard let primary else { return "" }
        if let text = primary["text"] { return text.plainText }
        return primary.plainText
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

    private let emit: @Sendable (ExecutionEvent) -> Void

    public init(
        runID: UUID,
        workflowName: String,
        environment: [String: String] = [:],
        workingDirectory: String? = nil,
        emit: @escaping @Sendable (ExecutionEvent) -> Void = { _ in }
    ) {
        self.runID = runID
        self.workflowName = workflowName
        self.environment = environment
        self.workingDirectory = workingDirectory
        self.emit = emit
    }

    /// Manda una riga alla console.
    public func log(_ line: String, nodeID: String, stream: LogStream = .standardOutput) {
        emit(.nodeOutput(nodeID: nodeID, stream: stream, line: line, timestamp: Date()))
    }
}
