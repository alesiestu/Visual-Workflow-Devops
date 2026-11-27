import Foundation

/// Ogni nodo, oltre al testo, produce un JSON.
///
/// Se lo script ne stampa uno suo (oggetto o array), quello è il risultato
/// strutturato e i suoi campi si possono chiamare per nome. Altrimenti il
/// motore lo costruisce dalle righe dell'output, così il nodo successivo può
/// scegliere la riga che gli serve senza doversela ritagliare.
public enum StructuredOutput {

    /// Chi ha costruito il JSON del nodo.
    public enum Origine: String, Sendable, Codable {
        /// L'ha stampato lo script.
        case script
        /// L'ha ricavato il motore dalle righe dell'output.
        case righe
    }

    /// Quante voci al massimo diventano variabili d'ambiente, per non
    /// riempire l'ambiente dei processi figli con output lunghissimi.
    public static let massimeVoci = 100

    public static func from(standardOutput: String) -> (value: JSONValue, origine: Origine) {
        let testo = standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)

        if let valore = structuredJSON(in: testo) {
            return (valore, .script)
        }

        let righe = testo.isEmpty ? [] : testo.components(separatedBy: "\n")
        return (.array(righe.map { .string($0) }), .righe)
    }

    /// Il testo è un JSON con una struttura dentro? Un `42` o un `ciao` non
    /// contano: quelli restano righe.
    private static func structuredJSON(in testo: String) -> JSONValue? {
        guard let primo = testo.first, primo == "{" || primo == "[" else { return nil }
        guard let dati = testo.data(using: .utf8),
              let valore = try? JSONDecoder().decode(JSONValue.self, from: dati)
        else { return nil }
        return valore.isStructured ? valore : nil
    }

    /// Le variabili d'ambiente che espongono un output strutturato.
    ///
    /// - un array diventa `BASE_1`, `BASE_2`, … (si conta da 1, come le righe
    ///   di un file) più `BASE_COUNT`;
    /// - un oggetto diventa `BASE_<CHIAVE>` per ogni campo;
    /// - in entrambi i casi `BASE_JSON` porta il JSON compatto, per chi
    ///   preferisce lavorarlo con jq o con python.
    public static func variables(base: String, json: JSONValue) -> [String: String] {
        var risultato: [String: String] = [:]
        risultato["\(base)_JSON"] = json.jsonString()

        switch json {
        case .array(let elementi):
            risultato["\(base)_COUNT"] = String(elementi.count)
            for (indice, elemento) in elementi.prefix(massimeVoci).enumerated() {
                risultato["\(base)_\(indice + 1)"] = elemento.pipeText
            }
        case .object(let campi):
            risultato["\(base)_COUNT"] = String(campi.count)
            for (chiave, valore) in campi.sorted(by: { $0.key < $1.key }).prefix(massimeVoci) {
                risultato["\(base)_\(nomeVariabile(da: chiave))"] = valore.pipeText
            }
        default:
            break
        }

        return risultato
    }

    /// Da una chiave JSON a un pezzo di nome di variabile: `disk usage` →
    /// `DISK_USAGE`.
    public static func nomeVariabile(da chiave: String) -> String {
        let ammessi = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        let nome = String(chiave.uppercased().map { ammessi.contains($0) ? $0 : "_" })
        return nome.isEmpty ? "CAMPO" : nome
    }
}

extension JSONValue {
    /// Ha una struttura dentro (oggetto o array), invece di essere un valore solo.
    public var isStructured: Bool {
        switch self {
        case .object, .array: return true
        default: return false
        }
    }
}
