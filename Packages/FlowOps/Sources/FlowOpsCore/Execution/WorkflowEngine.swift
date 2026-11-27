import Foundation

/// Il motore: valida il grafo, esegue i nodi in ordine topologico e passa
/// l'output di ogni nodo ai nodi a valle.
///
/// Regole, volutamente poche:
/// - un nodo riceve gli output dei nodi a monte, nell'ordine delle connessioni;
/// - se un nodo fallisce, i nodi a valle vengono saltati (`skipped`), i rami
///   indipendenti proseguono;
/// - la run è `failure` se almeno un nodo è fallito.
public struct WorkflowEngine: Sendable {
    public let registry: NodeRegistry

    public init(registry: NodeRegistry = .standard) {
        self.registry = registry
    }

    /// Esegue il workflow.
    ///
    /// - Throws: solo errori strutturali del workflow (`FlowOpsError`): id duplicati,
    ///   connessioni rotte, cicli. I fallimenti dei nodi finiscono nel report.
    @discardableResult
    public func run(
        _ workflow: Workflow,
        environment: [String: String] = [:],
        workingDirectory: String? = nil,
        defaultTimeout: TimeInterval = 60,
        onEvent: @escaping @Sendable (ExecutionEvent) -> Void = { _ in }
    ) async throws -> ExecutionReport {
        let graph = try WorkflowGraph(workflow: workflow)
        let runID = UUID()
        let startedAt = Date()

        onEvent(.runStarted(runID: runID, workflowName: workflow.name, timestamp: startedAt))

        var outputs: [String: JSONValue] = [:]
        var toSkip: Set<String> = []
        var results: [NodeResult] = []
        var wasCancelled = false

        for nodeID in graph.executionOrder {
            guard let node = graph.node(nodeID) else { continue }

            if wasCancelled || Task.isCancelled {
                wasCancelled = true
                let result = Self.makeResult(
                    node: node,
                    status: .cancelled,
                    output: nil,
                    message: "Annullato: la run è stata interrotta.",
                    startedAt: Date()
                )
                results.append(result)
                onEvent(
                    .nodeFinished(
                        nodeID: node.id,
                        nodeName: node.name,
                        status: .cancelled,
                        message: result.message,
                        duration: 0,
                        timestamp: result.finishedAt
                    )
                )
                continue
            }

            if toSkip.contains(nodeID) {
                let result = Self.makeResult(
                    node: node,
                    status: .skipped,
                    output: nil,
                    message: "Saltato: un nodo a monte è fallito.",
                    startedAt: Date()
                )
                results.append(result)
                onEvent(
                    .nodeFinished(
                        nodeID: node.id,
                        nodeName: node.name,
                        status: .skipped,
                        message: result.message,
                        duration: 0,
                        timestamp: result.finishedAt
                    )
                )
                continue
            }

            let nodeStartedAt = Date()
            onEvent(.nodeStarted(nodeID: node.id, nodeName: node.name, timestamp: nodeStartedAt))

            guard let executor = registry.executor(for: node.type) else {
                let error = FlowOpsError.unknownNodeType(nodeID: node.id, type: node.type)
                results.append(
                    Self.makeResult(
                        node: node,
                        status: .failure,
                        output: nil,
                        message: error.localizedDescription,
                        startedAt: nodeStartedAt
                    )
                )
                toSkip.formUnion(graph.descendants(of: node.id))
                onEvent(
                    .nodeFinished(
                        nodeID: node.id,
                        nodeName: node.name,
                        status: .failure,
                        message: error.localizedDescription,
                        duration: Date().timeIntervalSince(nodeStartedAt),
                        timestamp: Date()
                    )
                )
                continue
            }

            let input = NodeInput(
                values: graph.incoming[node.id, default: []].compactMap { outputs[$0] }
            )

            // Il contesto si rifà a ogni nodo: porta con sé gli output di
            // quelli già eseguiti, così un nodo può riprenderli per nome.
            let context = ExecutionContext(
                runID: runID,
                workflowName: workflow.name,
                environment: environment,
                workingDirectory: workingDirectory,
                defaultTimeout: defaultTimeout,
                outputs: outputs,
                emit: onEvent
            )

            do {
                let output = try await executor.execute(node: node, input: input, context: context)
                outputs[node.id] = output
                let finishedAt = Date()
                results.append(
                    NodeResult(
                        nodeID: node.id,
                        nodeName: node.name,
                        nodeType: node.type,
                        status: .success,
                        inputText: input.text,
                        output: output,
                        message: nil,
                        startedAt: nodeStartedAt,
                        finishedAt: finishedAt
                    )
                )
                onEvent(
                    .nodeFinished(
                        nodeID: node.id,
                        nodeName: node.name,
                        status: .success,
                        message: nil,
                        duration: finishedAt.timeIntervalSince(nodeStartedAt),
                        timestamp: finishedAt
                    )
                )
            } catch is CancellationError {
                wasCancelled = true
                let finishedAt = Date()
                results.append(
                    NodeResult(
                        nodeID: node.id,
                        nodeName: node.name,
                        nodeType: node.type,
                        status: .cancelled,
                        inputText: input.text,
                        output: nil,
                        message: "Esecuzione annullata.",
                        startedAt: nodeStartedAt,
                        finishedAt: finishedAt
                    )
                )
                onEvent(
                    .nodeFinished(
                        nodeID: node.id,
                        nodeName: node.name,
                        status: .cancelled,
                        message: "Esecuzione annullata.",
                        duration: finishedAt.timeIntervalSince(nodeStartedAt),
                        timestamp: finishedAt
                    )
                )
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                let finishedAt = Date()
                results.append(
                    NodeResult(
                        nodeID: node.id,
                        nodeName: node.name,
                        nodeType: node.type,
                        status: .failure,
                        inputText: input.text,
                        output: nil,
                        message: message,
                        startedAt: nodeStartedAt,
                        finishedAt: finishedAt
                    )
                )
                toSkip.formUnion(graph.descendants(of: node.id))
                onEvent(
                    .nodeFinished(
                        nodeID: node.id,
                        nodeName: node.name,
                        status: .failure,
                        message: message,
                        duration: finishedAt.timeIntervalSince(nodeStartedAt),
                        timestamp: finishedAt
                    )
                )
            }
        }

        let finishedAt = Date()
        let status: RunStatus
        if wasCancelled {
            status = .cancelled
        } else if results.contains(where: { $0.status == .failure || $0.status == .skipped }) {
            status = .failure
        } else {
            status = .success
        }

        onEvent(
            .runFinished(
                runID: runID,
                status: status,
                duration: finishedAt.timeIntervalSince(startedAt),
                timestamp: finishedAt
            )
        )

        return ExecutionReport(
            id: runID,
            workflowName: workflow.name,
            status: status,
            startedAt: startedAt,
            finishedAt: finishedAt,
            nodes: results
        )
    }

    private static func makeResult(
        node: WorkflowNode,
        status: NodeRunStatus,
        output: JSONValue?,
        message: String?,
        startedAt: Date
    ) -> NodeResult {
        NodeResult(
            nodeID: node.id,
            nodeName: node.name,
            nodeType: node.type,
            status: status,
            output: output,
            message: message,
            startedAt: startedAt,
            finishedAt: Date()
        )
    }
}
