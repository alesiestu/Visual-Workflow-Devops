import FlowOpsCore
import SwiftUI

enum ScriptAgent: String, CaseIterable {
    case pi, claude, codex

    var title: String {
        switch self {
        case .pi: "Pi"
        case .claude: "Claude Code"
        case .codex: "Codex"
        }
    }

    static let defaultModel = "lmstudio/qwen/qwen3.5-9b"
    static var path: String {
        [NSHomeDirectory() + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin",
         ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
    }
    var executable: String? {
        Self.path.split(separator: ":").map { "\($0)/\(rawValue)" }
            .first(where: FileManager.default.isExecutableFile(atPath:))
    }

    func request(prompt: String, model: String) async throws -> ShellResult {
        guard let executable else { throw AgentError(message: "\(title) non trovato sul Mac.") }
        let instruction = "Aiuta in italiano con lo script del nodo. stdin riceve il testo a monte, stdout passa al nodo seguente. Se proponi codice restituisci l’intero script in un unico blocco Markdown delimitato da tre backtick."
        let args: [String]
        var input = prompt
        switch self {
        case .pi:
            let pair = model.split(separator: "/", maxSplits: 1)
            guard pair.count == 2 else { throw AgentError(message: "Seleziona un modello Pi nelle impostazioni.") }
            args = ["--print", "--provider", String(pair[0]), "--model", String(pair[1]),
                    "--no-tools", "--no-mcp", "--no-extensions", "--no-skills", "--no-context-files",
                    "--no-session", "--no-approve", "--offline", "--system-prompt", instruction]
        case .claude:
            args = ["--print", "--output-format", "text", "--tools", "", "--strict-mcp-config",
                    "--no-session-persistence", "--system-prompt", instruction]
        case .codex:
            args = ["exec", "--skip-git-repo-check", "--ephemeral", "--sandbox", "read-only", "--color", "never", "-"]
            input = instruction + "\n\n" + prompt
        }
        return try await ShellRunner.run(ShellInvocation(executable: executable, arguments: args,
            workingDirectory: NSTemporaryDirectory(), environment: ["PATH": Self.path], standardInput: input, timeout: 240))
    }
}

struct AgentError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct AgentSettings: View {
    @AppStorage("scriptAgent") private var agent = ScriptAgent.pi
    @AppStorage("scriptPiModel") private var model = ScriptAgent.defaultModel
    @State private var models: [String] = []
    @State private var status = ""
    @State private var refresh = UUID()

    var body: some View {
        Form {
            Picker("Agente per gli script", selection: $agent) {
                ForEach(ScriptAgent.allCases, id: \.self) { option in
                    let installed = option.executable != nil
                    Text(installed ? option.title : option.title + " · non installato")
                        .tag(option).disabled(!installed)
                }
            }
            if agent == .pi {
                Picker("Modello Pi", selection: $model) {
                    ForEach(Array(Set(models + [model])).sorted(), id: \.self) { Text($0).tag($0) }
                }
                if !status.isEmpty { Text(status).font(.caption).foregroundStyle(.secondary) }
            }
            Button("Aggiorna disponibilità") { refresh = UUID() }
        }
        .padding(20)
        .frame(width: 480)
        .task(id: refresh) {
            guard let pi = ScriptAgent.pi.executable else { return }
            status = "Lettura dei modelli da Pi…"
            do {
                let result = try await ShellRunner.run(ShellInvocation(executable: pi,
                    arguments: ["--list-models", "--offline", "--no-extensions", "--no-mcp", "--no-approve"],
                    workingDirectory: NSTemporaryDirectory(), environment: ["PATH": ScriptAgent.path, "NO_COLOR": "1"], timeout: 30))
                try Task.checkCancellation()
                guard result.exitCode == 0 else { throw AgentError(message: String(result.standardError.suffix(400))) }
                models = result.standardOutput.split(whereSeparator: \.isNewline).compactMap { row in
                    let fields = row.split(whereSeparator: \.isWhitespace)
                    guard fields.count >= 6, fields[0] != "provider" else { return nil }
                    return "\(fields[0])/\(fields[1])"
                }
                status = models.isEmpty ? "Pi non ha elencato modelli disponibili." : ""
            } catch {
                if !Task.isCancelled { status = "Modelli Pi non disponibili. " + error.localizedDescription }
            }
        }
    }
}
