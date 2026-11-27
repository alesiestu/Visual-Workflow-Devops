import Foundation

/// Il `PATH` che avresti in un terminale.
///
/// Un'app lanciata dal Finder non eredita l'ambiente della shell: `python3`
/// diventa quello di sistema, `brew`, `conda` e `~/.local/bin` spariscono, e
/// uno script che in terminale funziona nel nodo fallisce. Qui la shell di
/// login viene interrogata una volta sola e il suo `PATH` riusato per tutti i
/// nodi.
public actor LoginShellEnvironment {
    public static let shared = LoginShellEnvironment()

    private var cached: String?
    private var alreadyTried = false

    /// Marcatore per ritrovare la riga giusta: le shell interattive stampano
    /// di tutto all'avvio (conda, nvm, messaggi di benvenuto).
    private static let marker = "__FLOWOPS_PATH__"

    public init() {}

    /// Il PATH della shell di login, o `nil` se non si è potuto leggere.
    public func path() async -> String? {
        if alreadyTried { return cached }
        alreadyTried = true

        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let invocation = ShellInvocation(
            executable: shell,
            // -l legge i file di login, -i quelli interattivi (è lì che stanno
            // le righe di brew e conda), -c esegue e basta.
            arguments: ["-lic", "echo \(Self.marker)$PATH"],
            timeout: 5
        )

        guard let result = try? await ShellRunner.run(invocation) else { return nil }

        let riga = result.standardOutput
            .components(separatedBy: "\n")
            .last { $0.contains(Self.marker) }

        guard let riga,
              let valore = riga.components(separatedBy: Self.marker).last?
                  .trimmingCharacters(in: .whitespacesAndNewlines),
              !valore.isEmpty
        else { return nil }

        cached = valore
        return valore
    }

    /// Solo per i test: dimentica quello che ha letto.
    public func reset() {
        cached = nil
        alreadyTried = false
    }
}
