import AppKit
import Observation
import UniformTypeIdentifiers

/// Porta lo script di un nodo in un editor esterno (VS Code, BBEdit, quello
/// che si preferisce) e riporta indietro le modifiche appena il file viene
/// salvato.
///
/// Il file sta nella cartella temporanea: è una copia di lavoro, la verità
/// resta il `.flowops.json`.
@Observable
final class ExternalEditorSession {
    private(set) var isActive = false
    private(set) var fileURL: URL?
    private(set) var applicationName: String?
    private(set) var errore: String?
    /// Quando è arrivata l'ultima modifica dall'editor esterno.
    private(set) var ultimoRientro: Date?

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var ultimaModifica: Date?
    @ObservationIgnored private var onChange: ((String) -> Void)?

    deinit {
        timer?.invalidate()
    }

    /// Scrive lo script su file, lo apre e comincia a sorvegliarlo.
    func start(
        script: String,
        fileName: String,
        application: URL?,
        onChange: @escaping (String) -> Void
    ) {
        stop()
        errore = nil

        let cartella = FileManager.default.temporaryDirectory
            .appendingPathComponent("FlowOps", isDirectory: true)
        let url = cartella.appendingPathComponent(fileName)

        do {
            try FileManager.default.createDirectory(at: cartella, withIntermediateDirectories: true)
            try script.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            errore = "Non riesco a preparare il file: \(error.localizedDescription)"
            return
        }

        let configurazione = NSWorkspace.OpenConfiguration()
        if let application {
            applicationName = application.deletingPathExtension().lastPathComponent
            NSWorkspace.shared.open([url], withApplicationAt: application, configuration: configurazione)
        } else {
            applicationName = "app predefinita"
            NSWorkspace.shared.open(url)
        }

        fileURL = url
        self.onChange = onChange
        ultimaModifica = Self.dataModifica(url)
        isActive = true

        // Gli editor salvano in modi diversi (scrittura diretta, rename
        // atomico): guardare la data di modifica funziona con tutti.
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.controlla() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let fileURL {
            try? FileManager.default.removeItem(at: fileURL)
        }
        fileURL = nil
        applicationName = nil
        onChange = nil
        ultimaModifica = nil
        ultimoRientro = nil
        isActive = false
    }

    /// Rimanda sul file le modifiche fatte dentro l'app, per non far
    /// ripartire l'editor esterno da una copia vecchia.
    func aggiornaFile(con script: String) {
        guard isActive, let fileURL else { return }
        guard (try? String(contentsOf: fileURL, encoding: .utf8)) != script else { return }
        try? script.write(to: fileURL, atomically: true, encoding: .utf8)
        ultimaModifica = Self.dataModifica(fileURL)
    }

    private func controlla() {
        guard isActive, let fileURL else { return }
        guard let modifica = Self.dataModifica(fileURL) else {
            // Il file è sparito: l'editor l'ha chiuso o cancellato.
            stop()
            return
        }
        guard modifica != ultimaModifica else { return }
        ultimaModifica = modifica
        guard let contenuto = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
        ultimoRientro = Date()
        onChange?(contenuto)
    }

    private static func dataModifica(_ url: URL) -> Date? {
        try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
    }

    // MARK: - Nome del file e applicazioni

    /// Estensione sensata per lo script, dedotta dallo shebang o dall'interprete.
    static func estensione(script: String, interprete: String?) -> String {
        let riferimento = script.hasPrefix("#!")
            ? String(script.split(separator: "\n").first ?? "")
            : (interprete ?? "")

        if riferimento.contains("python") { return "py" }
        if riferimento.contains("ruby") { return "rb" }
        if riferimento.contains("node") { return "js" }
        if riferimento.contains("perl") { return "pl" }
        if riferimento.contains("swift") { return "swift" }
        return "sh"
    }

    /// Nome file leggibile, così nell'editor si capisce di che nodo si tratta.
    static func nomeFile(nodeID: String, nodeName: String, estensione: String) -> String {
        let base = nodeName.isEmpty ? nodeID : nodeName
        let ammessi = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let pulito = base.unicodeScalars
            .map { ammessi.contains($0) ? Character($0) : "-" }
            .reduce(into: "") { $0.append($1) }
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: " ", with: "-")
        return "\(pulito.isEmpty ? nodeID : pulito).\(estensione)"
    }

    /// App da non proporre: un terminale non *apre* uno script, lo **esegue**,
    /// e un browser non serve a modificarlo.
    private static let daEscludere: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "net.kovidgoyal.kitty",
        "io.alacritty",
        "com.github.wez.wezterm",
        "com.apple.Safari",
        "com.google.Chrome",
        "com.google.chrome.for.testing",
        "com.microsoft.edgemac",
        "org.mozilla.firefox",
        "company.thebrowser.Browser",
    ]

    /// Le app installate che sanno aprire questo tipo di file, terminali e
    /// browser esclusi.
    static func applicazioni(perEstensione estensione: String) -> [URL] {
        let tipo = UTType(filenameExtension: estensione) ?? .plainText
        var trovate = NSWorkspace.shared.urlsForApplications(toOpen: tipo)
        if trovate.isEmpty {
            trovate = NSWorkspace.shared.urlsForApplications(toOpen: .plainText)
        }
        return trovate
            .filter { url in
                guard let identificatore = Bundle(url: url)?.bundleIdentifier else { return true }
                return !daEscludere.contains(identificatore)
            }
            .prefix(8)
            .map { $0 }
    }

    static func nome(diApplicazione url: URL) -> String {
        url.deletingPathExtension().lastPathComponent
    }

    /// L'app da usare con un click solo: quella predefinita del sistema, a
    /// meno che sia un terminale o un browser — in quel caso il primo editor.
    static func applicazionePreferita(perEstensione estensione: String) -> URL? {
        let tipo = UTType(filenameExtension: estensione) ?? .plainText
        if let predefinita = NSWorkspace.shared.urlForApplication(toOpen: tipo),
           let identificatore = Bundle(url: predefinita)?.bundleIdentifier,
           !daEscludere.contains(identificatore) {
            return predefinita
        }
        return applicazioni(perEstensione: estensione).first
    }
}
