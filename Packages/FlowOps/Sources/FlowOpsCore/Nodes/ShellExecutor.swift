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
        /// Usa il `PATH` della shell di login al posto di quello scarno che
        /// eredita un'app lanciata dal Finder. Default `true`.
        public var useLoginPath: Bool?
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

        let nodeID = node.id
        let inputText = input.text

        // L'ambiente si costruisce a strati, dal più generale al più
        // specifico: PATH della shell di login, variabili dichiarate nelle
        // impostazioni, output degli altri nodi, variabili del nodo.
        var environment: [String: String] = [:]
        // Gli output dei nodi già eseguiti, uno per variabile: FLOW_OUT_<TAG>.
        environment.merge(context.outputVariables) { _, nuovo in nuovo }
        // Il PATH di un'app lanciata dal Finder non è quello del terminale:
        // senza questo, `python3` è quello di sistema e brew o conda spariscono.
        if parameters.useLoginPath ?? true,
           let loginPath = await LoginShellEnvironment.shared.path() {
            environment["PATH"] = loginPath
        }

        // Le variabili della run (quelle delle impostazioni) possono riferirsi
        // a quelle di sistema: `PATH=/mio/bin:$PATH` deve tenersi il resto.
        if !context.environment.isEmpty {
            var base = ProcessInfo.processInfo.environment
            base.merge(environment) { _, nuovo in nuovo }
            environment.merge(
                EnvironmentFile.expand(context.environment, with: base)
            ) { _, nuovo in nuovo }
        }

        environment["FLOW_INPUT"] = inputText
        environment["FLOW_RUN_ID"] = context.runID.uuidString
        environment["FLOW_NODE_ID"] = node.id
        environment["FLOW_WORKFLOW"] = context.workflowName
        if let extra = parameters.environment {
            environment.merge(extra) { _, new in new }
        }

        let timeout = parameters.timeoutSeconds ?? context.defaultTimeout

        // Uno script che comincia con uno shebang è uno script a sé: lo si
        // scrive in un file eseguibile e lo lancia il suo interprete, non la
        // shell del nodo. Così `#!/usr/bin/env python3` fa quello che dice.
        var temporaryScript: URL?
        defer {
            if let temporaryScript {
                try? FileManager.default.removeItem(at: temporaryScript)
            }
        }

        let invocation: ShellInvocation
        if Self.hasShebang(parameters.script) {
            let url = try Self.writeTemporaryScript(parameters.script, nodeID: node.id)
            temporaryScript = url
            invocation = ShellInvocation(
                executable: url.path,
                arguments: [],
                workingDirectory: parameters.workingDirectory ?? context.workingDirectory,
                environment: environment,
                standardInput: (parameters.passInputAsStdin ?? true) ? inputText : nil,
                timeout: timeout > 0 ? timeout : nil,
                onLine: { stream, riga in
                    context.log(riga, nodeID: nodeID, stream: stream)
                }
            )
        } else {
            invocation = ShellInvocation(
                executable: parameters.shell ?? Self.defaultShell,
                arguments: ["-c", parameters.script],
                workingDirectory: parameters.workingDirectory ?? context.workingDirectory,
                environment: environment,
                standardInput: (parameters.passInputAsStdin ?? true) ? inputText : nil,
                timeout: timeout > 0 ? timeout : nil,
                onLine: { stream, riga in
                    context.log(riga, nodeID: nodeID, stream: stream)
                }
            )
        }

        let result = try await ShellRunner.run(invocation)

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

        // Oltre al testo, ogni nodo consegna un JSON: quello stampato dallo
        // script, o quello costruito dalle sue righe.
        let (json, origine) = StructuredOutput.from(standardOutput: result.standardOutput)

        return .object([
            "text": .string(result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)),
            "stdout": .string(result.standardOutput),
            "stderr": .string(result.standardError),
            "exitCode": .int(Int(result.exitCode)),
            "json": json,
            "jsonSource": .string(origine.rawValue),
        ])
    }

    /// Lo script dichiara il proprio interprete?
    public static func hasShebang(_ script: String) -> Bool {
        script.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("#!")
    }

    /// Scrive lo script in un file eseguibile temporaneo.
    private static func writeTemporaryScript(_ script: String, nodeID: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("flowops-\(UUID().uuidString).script")
        do {
            // Lo shebang deve stare sulla prima riga: via gli spazi davanti.
            let contenuto = script.hasPrefix("#!")
                ? script
                : String(script.drop(while: { $0.isWhitespace }))
            try contenuto.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o700],
                ofItemAtPath: url.path
            )
        } catch {
            throw FlowOpsError.invalidParameters(
                nodeID: nodeID,
                reason: "non riesco a preparare lo script: \(error.localizedDescription)"
            )
        }
        return url
    }

    /// Spezza l'output in righe per la console, scartando l'ultima riga vuota.
    static func lines(of output: String) -> [String] {
        guard !output.isEmpty else { return [] }
        var lines = output.components(separatedBy: "\n")
        if lines.last?.isEmpty == true { lines.removeLast() }
        return lines
    }
}
