import Foundation

/// Il workflow validato e messo in ordine di esecuzione.
///
/// Costruirlo è il momento in cui si scoprono gli errori strutturali:
/// id duplicati, connessioni verso nodi inesistenti, cicli.
public struct WorkflowGraph: Sendable {
    public let workflow: Workflow
    public let nodesByID: [String: WorkflowNode]
    /// Nodi a monte, nell'ordine in cui le connessioni sono dichiarate.
    public let incoming: [String: [String]]
    /// Nodi a valle, nell'ordine in cui le connessioni sono dichiarate.
    public let outgoing: [String: [String]]
    /// Ordine topologico: rispetta le dipendenze e, a pari merito, l'ordine di dichiarazione.
    public let executionOrder: [String]

    public init(workflow: Workflow) throws {
        self.workflow = workflow

        var nodesByID: [String: WorkflowNode] = [:]
        for node in workflow.nodes {
            guard nodesByID[node.id] == nil else {
                throw FlowOpsError.duplicateNodeID(node.id)
            }
            nodesByID[node.id] = node
        }
        self.nodesByID = nodesByID

        var incoming: [String: [String]] = [:]
        var outgoing: [String: [String]] = [:]
        for connection in workflow.connections {
            guard nodesByID[connection.from] != nil else {
                throw FlowOpsError.unknownNodeReference(
                    connectionFrom: connection.from,
                    connectionTo: connection.to,
                    missing: connection.from
                )
            }
            guard nodesByID[connection.to] != nil else {
                throw FlowOpsError.unknownNodeReference(
                    connectionFrom: connection.from,
                    connectionTo: connection.to,
                    missing: connection.to
                )
            }
            outgoing[connection.from, default: []].append(connection.to)
            incoming[connection.to, default: []].append(connection.from)
        }
        self.incoming = incoming
        self.outgoing = outgoing

        // Ordinamento topologico (Kahn), mantenendo l'ordine di dichiarazione dei nodi.
        let declarationOrder = workflow.nodes.map(\.id)
        var remainingInDegree: [String: Int] = [:]
        for id in declarationOrder {
            remainingInDegree[id] = incoming[id, default: []].count
        }

        var order: [String] = []
        var ready = declarationOrder.filter { remainingInDegree[$0] == 0 }
        while !ready.isEmpty {
            let current = ready.removeFirst()
            order.append(current)
            for next in outgoing[current, default: []] {
                let degree = (remainingInDegree[next] ?? 0) - 1
                remainingInDegree[next] = degree
                if degree == 0 {
                    ready.append(next)
                    // Mantiene l'ordine di dichiarazione fra i nodi pronti.
                    ready.sort { lhs, rhs in
                        (declarationOrder.firstIndex(of: lhs) ?? 0) < (declarationOrder.firstIndex(of: rhs) ?? 0)
                    }
                }
            }
        }

        if order.count != declarationOrder.count {
            let stuck = declarationOrder.filter { !order.contains($0) }
            throw FlowOpsError.cycleDetected(stuck)
        }
        self.executionOrder = order
    }

    public func node(_ id: String) -> WorkflowNode? {
        nodesByID[id]
    }

    /// Tutti i nodi raggiungibili a valle di `nodeID`: quando un nodo fallisce, questi vengono saltati.
    public func descendants(of nodeID: String) -> Set<String> {
        var result: Set<String> = []
        var stack = outgoing[nodeID, default: []]
        while let current = stack.popLast() {
            guard result.insert(current).inserted else { continue }
            stack.append(contentsOf: outgoing[current, default: []])
        }
        return result
    }
}
