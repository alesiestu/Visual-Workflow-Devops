import Foundation

/// Flusso di cui si nutre la console: il motore emette un evento per ogni cosa che accade.
///
/// La CLI li stampa, l'app li mostrerà nel pannello "Execution logs".
public enum ExecutionEvent: Sendable {
    case runStarted(runID: UUID, workflowName: String, timestamp: Date)
    case nodeStarted(nodeID: String, nodeName: String, timestamp: Date)
    case nodeOutput(nodeID: String, stream: LogStream, line: String, timestamp: Date)
    case nodeFinished(
        nodeID: String,
        nodeName: String,
        status: NodeRunStatus,
        message: String?,
        duration: TimeInterval,
        timestamp: Date
    )
    case runFinished(runID: UUID, status: RunStatus, duration: TimeInterval, timestamp: Date)
}

public enum LogStream: String, Sendable, Codable {
    case standardOutput
    case standardError
}

public enum NodeRunStatus: String, Sendable, Codable {
    case success
    case failure
    /// Saltato perché un nodo a monte è fallito.
    case skipped
    case cancelled
}

public enum RunStatus: String, Sendable, Codable {
    case success
    case failure
    case cancelled
}

extension ExecutionEvent {
    public var timestamp: Date {
        switch self {
        case .runStarted(_, _, let timestamp): return timestamp
        case .nodeStarted(_, _, let timestamp): return timestamp
        case .nodeOutput(_, _, _, let timestamp): return timestamp
        case .nodeFinished(_, _, _, _, _, let timestamp): return timestamp
        case .runFinished(_, _, _, let timestamp): return timestamp
        }
    }
}
