import Foundation

/// Esito completo di una esecuzione: è ciò che finirà nello storico delle run.
public struct ExecutionReport: Sendable, Codable, Identifiable {
    public let id: UUID
    public let workflowName: String
    public let status: RunStatus
    public let startedAt: Date
    public let finishedAt: Date
    public let nodes: [NodeResult]

    public var duration: TimeInterval { finishedAt.timeIntervalSince(startedAt) }

    public init(
        id: UUID,
        workflowName: String,
        status: RunStatus,
        startedAt: Date,
        finishedAt: Date,
        nodes: [NodeResult]
    ) {
        self.id = id
        self.workflowName = workflowName
        self.status = status
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.nodes = nodes
    }

    public func result(for nodeID: String) -> NodeResult? {
        nodes.first { $0.nodeID == nodeID }
    }

    /// Output dell'ultimo nodo eseguito con successo: comodo nei test e nella CLI.
    public var lastOutput: JSONValue? {
        nodes.last { $0.status == .success }?.output
    }
}

/// Esito di un singolo nodo.
public struct NodeResult: Sendable, Codable {
    public let nodeID: String
    public let nodeName: String
    public let nodeType: String
    public let status: NodeRunStatus
    public let inputText: String?
    public let output: JSONValue?
    /// Messaggio d'errore leggibile, presente solo se `status == .failure`.
    public let message: String?
    public let startedAt: Date
    public let finishedAt: Date

    public var duration: TimeInterval { finishedAt.timeIntervalSince(startedAt) }

    public init(
        nodeID: String,
        nodeName: String,
        nodeType: String,
        status: NodeRunStatus,
        inputText: String? = nil,
        output: JSONValue?,
        message: String?,
        startedAt: Date,
        finishedAt: Date
    ) {
        self.nodeID = nodeID
        self.nodeName = nodeName
        self.nodeType = nodeType
        self.status = status
        self.inputText = inputText
        self.output = output
        self.message = message
        self.startedAt = startedAt
        self.finishedAt = finishedAt
    }
}
