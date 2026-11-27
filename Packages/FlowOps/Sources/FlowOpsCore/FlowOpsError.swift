import Foundation

/// Errori del motore. Tutti i messaggi sono in italiano perché finiscono nella console dell'app.
public enum FlowOpsError: Error, LocalizedError, Sendable, Equatable {
    /// Due nodi dichiarano lo stesso id.
    case duplicateNodeID(String)
    /// Una connessione punta a un nodo che non esiste.
    case unknownNodeReference(connectionFrom: String, connectionTo: String, missing: String)
    /// Il grafo contiene un ciclo: i nodi elencati non sono ordinabili.
    case cycleDetected([String])
    /// Nessun esecutore registrato per quel tipo di nodo.
    case unknownNodeType(nodeID: String, type: String)
    /// I parametri del nodo non sono validi o mancano.
    case invalidParameters(nodeID: String, reason: String)
    /// Il processo non è partito (eseguibile inesistente, permessi, ecc.).
    case processLaunchFailed(executable: String, reason: String)
    /// Lo script è terminato con exit code diverso da zero.
    case shellFailed(nodeID: String, exitCode: Int32, standardError: String)
    /// Lo script ha superato il timeout ed è stato terminato.
    case nodeTimedOut(nodeID: String, seconds: Double)

    public var errorDescription: String? {
        switch self {
        case .duplicateNodeID(let id):
            return "Id nodo duplicato: \"\(id)\"."
        case .unknownNodeReference(let from, let to, let missing):
            return "La connessione \(from) → \(to) fa riferimento al nodo inesistente \"\(missing)\"."
        case .cycleDetected(let nodes):
            return "Il workflow contiene un ciclo tra i nodi: \(nodes.joined(separator: ", "))."
        case .unknownNodeType(let nodeID, let type):
            return "Il nodo \"\(nodeID)\" usa il tipo \"\(type)\", che non è registrato."
        case .invalidParameters(let nodeID, let reason):
            return "Parametri non validi per il nodo \"\(nodeID)\": \(reason)"
        case .processLaunchFailed(let executable, let reason):
            return "Impossibile avviare \"\(executable)\": \(reason)"
        case .shellFailed(let nodeID, let exitCode, let standardError):
            let detail = standardError.trimmingCharacters(in: .whitespacesAndNewlines)
            let suffix = detail.isEmpty ? "" : " — \(detail)"
            return "Il nodo \"\(nodeID)\" è terminato con exit code \(exitCode)\(suffix)"
        case .nodeTimedOut(let nodeID, let seconds):
            return "Il nodo \"\(nodeID)\" ha superato il timeout di \(seconds)s ed è stato terminato."
        }
    }
}
