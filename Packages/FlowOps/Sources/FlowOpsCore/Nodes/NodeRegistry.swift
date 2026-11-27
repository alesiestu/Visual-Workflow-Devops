import Foundation

/// Elenco dei tipi di nodo disponibili. È la "Node Library" della sidebar.
public struct NodeRegistry: Sendable {
    private var executors: [String: any NodeExecutor]

    public init(executors: [any NodeExecutor] = []) {
        self.executors = Dictionary(
            executors.map { ($0.typeIdentifier, $0) },
            uniquingKeysWith: { _, last in last }
        )
    }

    public mutating func register(_ executor: any NodeExecutor) {
        executors[executor.typeIdentifier] = executor
    }

    public func executor(for type: String) -> (any NodeExecutor)? {
        executors[type]
    }

    public var registeredTypes: [String] {
        executors.keys.sorted()
    }

    /// I nodi già implementati. Gli altri (SSH, HTTP, Condition, …) si aggiungeranno qui.
    public static var standard: NodeRegistry {
        NodeRegistry(executors: [
            ManualTriggerExecutor(),
            ShellExecutor(),
        ])
    }
}
