import Foundation

/// Nodo "Shell": esegue uno script locale e ne restituisce l'output.
///
/// Come riceve l'input dal nodo a monte (entrambi i canali, sempre):
/// - su **stdin**, se `passInputAsStdin` è vero (default);
/// - nella variabile d'ambiente **`FLOW_INPUT`**.
///
/// Output prodotto:
/// ```json
/// { "text": "<stdout senza spazi ai bordi>", "stdout": "…", "stderr": "…", "exitCode": 0 }
/// ```
/// Il campo `text` è quello che il nodo successivo riceve su stdin.
public struct ShellExecutor: NodeExecutor {
    public let typeIdentifier = "shell"
    public let displayName = "Script shell"
    public let symbolName = "terminal"

    public static let defaultShell = "/bin/zsh"
    public static let defaultTimeout: TimeInterval = 60

    public init() {}

    public struct Parameters: Codable, Sendable {
        /// Script da eseguire, passato alla shell con `-c`.
        public var script: String
        /// Shell da usare, default `/bin/zsh`.
        public var shell: String?
        public var workingDirectory: String?
        /// Variabili d'ambiente aggiuntive per questo nodo.
        public var environment: [String: String]?
        /// Scrive l'input del nodo a monte sullo stdin dello script. Default `true`.
        public var passInputAsStdin: Bool?
        /// Timeout in secondi, default 60. `0` disattiva il timeout.
        public var timeoutSeconds: Double?
        /// Se vero, un exit code diverso da zero non fa fallire il nodo. Default `false`.
        public var allowNonZeroExit: Bool?
    }

    public var defaultParameters: [String: JSONValue] {
        [
            "script": .string("echo \"$FLOW_INPUT\""),
            "shell": .string(Self.defaultShell),
            "passInputAsStdin": .bool(true),
            "timeoutSeconds": .double(Self.defaultTimeout),
        ]
    }

    public func execute(
        node: WorkflowNode,
        input: NodeInput,
        context: ExecutionContext
    ) async throws -> JSONValue {
        let parameters: Parameters
        do {
            parameters = try JSONValue.object(node.parameters).decoded(as: Parameters.self)
        } catch {
            throw FlowOpsError.invalidParameters(
                nodeID: node.id,
                reason: "serve il parametro \"script\" (stringa)."
            )
        }

        let inputText = input.text
        var environment = context.environment
        environment["FLOW_INPUT"] = inputText
        environment["FLOW_RUN_ID"] = context.runID.uuidString
        environment["FLOW_NODE_ID"] = node.id
        environment["FLOW_WORKFLOW"] = context.workflowName
        if let extra = parameters.environment {
            environment.merge(extra) { _, new in new }
        }

        let timeout = parameters.timeoutSeconds ?? Self.defaultTimeout
        let invocation = ShellInvocation(
            executable: parameters.shell ?? Self.defaultShell,
            arguments: ["-c", parameters.script],
            workingDirectory: parameters.workingDirectory ?? context.workingDirectory,
            environment: environment,
            standardInput: (parameters.passInputAsStdin ?? true) ? inputText : nil,
            timeout: timeout > 0 ? timeout : nil
        )

        let result = try await ShellRunner.run(invocation)

        for line in Self.lines(of: result.standardOutput) {
            context.log(line, nodeID: node.id, stream: .standardOutput)
        }
        for line in Self.lines(of: result.standardError) {
            context.log(line, nodeID: node.id, stream: .standardError)
        }

        if result.didTimeout {
            throw FlowOpsError.nodeTimedOut(nodeID: node.id, seconds: timeout)
        }

        if result.exitCode != 0, parameters.allowNonZeroExit != true {
            throw FlowOpsError.shellFailed(
                nodeID: node.id,
                exitCode: result.exitCode,
                standardError: result.standardError
            )
        }

        return .object([
            "text": .string(result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)),
            "stdout": .string(result.standardOutput),
            "stderr": .string(result.standardError),
            "exitCode": .int(Int(result.exitCode)),
        ])
    }

    /// Spezza l'output in righe per la console, scartando l'ultima riga vuota.
    static func lines(of output: String) -> [String] {
        guard !output.isEmpty else { return [] }
        var lines = output.components(separatedBy: "\n")
        if lines.last?.isEmpty == true { lines.removeLast() }
        return lines
    }
}
