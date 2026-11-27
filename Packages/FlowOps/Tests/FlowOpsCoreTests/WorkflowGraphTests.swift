import Foundation
import Testing

@testable import FlowOpsCore

@Suite("Validazione e ordinamento del grafo")
struct WorkflowGraphTests {

    @Test("L'ordine di esecuzione rispetta le connessioni")
    func executionOrderFollowsConnections() throws {
        // Nodi dichiarati in ordine sparso: l'ordine deve venire dalle connessioni.
        let workflow = Workflow(
            name: "Fuori ordine",
            nodes: [
                WorkflowNode(id: "c", type: "shell", name: "Terzo"),
                WorkflowNode(id: "a", type: "trigger.manual", name: "Primo"),
                WorkflowNode(id: "b", type: "shell", name: "Secondo"),
            ],
            connections: [
                Connection(from: "a", to: "b"),
                Connection(from: "b", to: "c"),
            ]
        )

        let graph = try WorkflowGraph(workflow: workflow)
        #expect(graph.executionOrder == ["a", "b", "c"])
        #expect(graph.incoming["c"] == ["b"])
        #expect(graph.outgoing["a"] == ["b"])
    }

    @Test("I nodi a valle di un nodo sono tutti raggiungibili")
    func descendants() throws {
        let workflow = Workflow(
            name: "Diramazione",
            nodes: [
                WorkflowNode(id: "trigger", type: "trigger.manual", name: "Avvio"),
                WorkflowNode(id: "ramoA", type: "shell", name: "Ramo A"),
                WorkflowNode(id: "ramoB", type: "shell", name: "Ramo B"),
                WorkflowNode(id: "coda", type: "shell", name: "Coda"),
            ],
            connections: [
                Connection(from: "trigger", to: "ramoA"),
                Connection(from: "trigger", to: "ramoB"),
                Connection(from: "ramoA", to: "coda"),
            ]
        )

        let graph = try WorkflowGraph(workflow: workflow)
        #expect(graph.descendants(of: "trigger") == ["ramoA", "ramoB", "coda"])
        #expect(graph.descendants(of: "ramoA") == ["coda"])
        #expect(graph.descendants(of: "ramoB").isEmpty)
    }

    @Test("Id duplicati vengono rifiutati")
    func duplicateIDs() {
        let workflow = Workflow(
            name: "Doppioni",
            nodes: [
                WorkflowNode(id: "a", type: "shell", name: "Uno"),
                WorkflowNode(id: "a", type: "shell", name: "Due"),
            ],
            connections: []
        )

        #expect(throws: FlowOpsError.duplicateNodeID("a")) {
            _ = try WorkflowGraph(workflow: workflow)
        }
    }

    @Test("Una connessione verso un nodo inesistente viene rifiutata")
    func brokenConnection() {
        let workflow = Workflow(
            name: "Connessione rotta",
            nodes: [WorkflowNode(id: "a", type: "shell", name: "Uno")],
            connections: [Connection(from: "a", to: "fantasma")]
        )

        #expect(
            throws: FlowOpsError.unknownNodeReference(
                connectionFrom: "a",
                connectionTo: "fantasma",
                missing: "fantasma"
            )
        ) {
            _ = try WorkflowGraph(workflow: workflow)
        }
    }

    @Test("Un ciclo viene rilevato")
    func cycle() {
        let workflow = Workflow(
            name: "Ciclo",
            nodes: [
                WorkflowNode(id: "a", type: "shell", name: "A"),
                WorkflowNode(id: "b", type: "shell", name: "B"),
            ],
            connections: [
                Connection(from: "a", to: "b"),
                Connection(from: "b", to: "a"),
            ]
        )

        #expect(throws: FlowOpsError.cycleDetected(["a", "b"])) {
            _ = try WorkflowGraph(workflow: workflow)
        }
    }
}
