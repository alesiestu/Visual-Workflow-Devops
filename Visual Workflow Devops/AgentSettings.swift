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

struct AgentSettingsTab: View {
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
        .formStyle(.grouped)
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


/// Le impostazioni dell'app: l'agente che scrive gli script, e come vengono
/// eseguiti.
struct AgentSettings: View {
    var body: some View {
        TabView {
            AgentSettingsTab()
                .tabItem { Label("Agente", systemImage: "sparkles") }
            ExecutionSettingsTab()
                .tabItem { Label("Esecuzione", systemImage: "play.square") }
        }
        .frame(width: 580, height: 520)
    }
}

/// Quello che vale per tutti i nodi: quanto possono durare e con quale
/// ambiente partono.
struct ExecutionSettingsTab: View {
    @AppStorage(ExecutionSettings.timeoutKey) private var timeout = ExecutionSettings.defaultTimeout
    @AppStorage(ExecutionSettings.environmentKey) private var environmentText = ""

    /// Mostrano "Salvato" per un attimo dopo una modifica: con @AppStorage il
    /// salvataggio è immediato, ma senza un segno non si vede.
    @State private var timeoutSalvato = false
    @State private var variabiliSalvate = false

    private var variabili: [String: String] {
        EnvironmentFile.parse(environmentText)
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Timeout predefinito") {
                    HStack(spacing: 6) {
                        TextField("60", value: $timeout, format: .number)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 72)
                        Stepper("", value: $timeout, in: 0...86_400, step: 10)
                            .labelsHidden()
                        Text("secondi")
                            .foregroundStyle(.secondary)
                    }
                }

                LabeledContent("In pratica") {
                    HStack(spacing: 8) {
                        if timeout <= 0 {
                            Label(
                                "Nessun limite: un nodo che si blocca resta in esecuzione finché non premi Stop.",
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text(descrizioneTimeout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        segnoSalvato(timeoutSalvato)
                    }
                }

                if timeout != ExecutionSettings.defaultTimeout {
                    Button("Rimetti 60 secondi") { timeout = ExecutionSettings.defaultTimeout }
                }
            } header: {
                Text("Quanto può durare un nodo")
            } footer: {
                Text("Un nodo che imposta un timeout proprio comanda lui. Le modifiche valgono dalla prossima esecuzione.")
            }

            Section {
                ScriptEditorView(text: $environmentText, showsLineNumbers: false)
                    .frame(height: 150)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))

                LabeledContent("Riconosciute") {
                    HStack(spacing: 8) {
                        if variabili.isEmpty {
                            Text("nessuna")
                                .foregroundStyle(.secondary)
                        } else {
                            Text(variabili.keys.sorted().joined(separator: "  ·  "))
                                .font(.callout.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        segnoSalvato(variabiliSalvate)
                    }
                }
            } header: {
                Text("Variabili per tutti i nodi")
            } footer: {
                Text("Una per riga, CHIAVE=valore. Possono riprendere quelle di sistema: PATH=/mio/bin:$PATH. Il PATH della shell di login arriva già da solo ai nodi: queste si aggiungono, e lo sostituiscono se ne dichiari uno.")
            }
        }
        .formStyle(.grouped)
        .onChange(of: timeout) { _, _ in segnala($timeoutSalvato) }
        .onChange(of: environmentText) { _, _ in segnala($variabiliSalvate) }
    }

    /// Il valore attivo detto a parole: è il riscontro che la modifica è presa.
    private var descrizioneTimeout: String {
        guard timeout > 0 else { return "Nessun limite di tempo." }

        if timeout >= 60, timeout.truncatingRemainder(dividingBy: 60) == 0 {
            let minuti = Int(timeout / 60)
            return "I nodi senza timeout proprio si fermano dopo \(minuti) \(minuti == 1 ? "minuto" : "minuti")."
        }
        return "I nodi senza timeout proprio si fermano dopo \(Int(timeout)) secondi."
    }

    @ViewBuilder
    private func segnoSalvato(_ attivo: Bool) -> some View {
        Label("Salvato", systemImage: "checkmark.circle.fill")
            .font(.caption)
            .foregroundStyle(.green)
            .opacity(attivo ? 1 : 0)
            .animation(.easeInOut(duration: 0.2), value: attivo)
    }

    private func segnala(_ bandiera: Binding<Bool>) {
        bandiera.wrappedValue = true
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            bandiera.wrappedValue = false
        }
    }
}

/// Dove stanno le impostazioni di esecuzione, per chi deve leggerle fuori
/// dalle viste (il runner).
enum ExecutionSettings {
    static let timeoutKey = "defaultTimeoutSeconds"
    static let environmentKey = "globalEnvironment"
    static let defaultTimeout = 60.0

    static var timeout: TimeInterval {
        let salvato = UserDefaults.standard.object(forKey: timeoutKey) as? Double
        return salvato ?? defaultTimeout
    }

    static var environment: [String: String] {
        EnvironmentFile.parse(UserDefaults.standard.string(forKey: environmentKey) ?? "")
    }
}
