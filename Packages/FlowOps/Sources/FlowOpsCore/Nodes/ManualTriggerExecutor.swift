import Foundation

/// Nodo "Manual Trigger": punto d'ingresso del workflow.
///
/// Non fa niente di speciale: restituisce il payload scritto nei parametri,
/// così si può far partire una catena con un valore iniziale.
public struct ManualTriggerExecutor: NodeExecutor {
    public let typeIdentifier = "trigger.manual"
    public let displayName = "Avvio manuale"
    public let symbolName = "play.circle"

    public init() {}

    public var defaultParameters: [String: JSONValue] {
        ["payload": .null]
    }

    public func execute(
        node: WorkflowNode,
        input: NodeInput,
        context: ExecutionContext
    ) async throws -> JSONValue {
        let payload = node.parameters["payload"] ?? .null
        if !payload.isNull {
            context.log("payload: \(payload.plainText)", nodeID: node.id)
        }
        return .object([
            "text": .string(payload.plainText),
            "payload": payload,
            "runID": .string(context.runID.uuidString),
        ])
    }
}
