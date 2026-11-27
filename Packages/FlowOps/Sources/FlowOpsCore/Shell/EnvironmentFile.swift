import Foundation

/// Variabili d'ambiente scritte a mano, come in un file `.env`.
///
/// Serve alle impostazioni dell'app: si dichiara una volta quello che tutti i
/// nodi devono avere (un PATH particolare, un token, una variabile di
/// progetto) invece di ripeterlo in ogni script.
public enum EnvironmentFile {

    /// Legge righe `CHIAVE=valore`.
    ///
    /// Tollera quello che si scrive davvero: `export` davanti, spazi attorno
    /// all'uguale, commenti con `#`, valori fra virgolette, righe vuote.
    /// Una riga senza `=` viene ignorata.
    public static func parse(_ testo: String) -> [String: String] {
        var risultato: [String: String] = [:]

        for rigaGrezza in testo.components(separatedBy: .newlines) {
            var riga = rigaGrezza.trimmingCharacters(in: .whitespaces)
            guard !riga.isEmpty, !riga.hasPrefix("#") else { continue }

            if riga.hasPrefix("export ") {
                riga = String(riga.dropFirst("export ".count))
            }

            guard let uguale = riga.firstIndex(of: "=") else { continue }

            let chiave = String(riga[riga.startIndex..<uguale])
                .trimmingCharacters(in: .whitespaces)
            guard !chiave.isEmpty, chiave.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" })
            else { continue }

            var valore = String(riga[riga.index(after: uguale)...])
                .trimmingCharacters(in: .whitespaces)

            // Commento in coda, ma solo fuori dalle virgolette.
            if !valore.hasPrefix("\"") && !valore.hasPrefix("'"),
               let cancelletto = valore.firstIndex(of: "#") {
                valore = String(valore[valore.startIndex..<cancelletto])
                    .trimmingCharacters(in: .whitespaces)
            }

            if valore.count >= 2,
               (valore.hasPrefix("\"") && valore.hasSuffix("\""))
                   || (valore.hasPrefix("'") && valore.hasSuffix("'")) {
                valore = String(valore.dropFirst().dropLast())
            }

            risultato[chiave] = valore
        }

        return risultato
    }

    /// Espande `$ALTRA` e `${ALTRA}` usando le variabili già note: serve per
    /// scrivere `PATH=/mio/bin:$PATH` senza perdere quello che c'era.
    public static func expand(
        _ variabili: [String: String],
        with ambiente: [String: String]
    ) -> [String: String] {
        var risultato: [String: String] = [:]

        for (chiave, valore) in variabili {
            var espanso = valore
            for (nome, sostituto) in ambiente.sorted(by: { $0.key.count > $1.key.count }) {
                espanso = espanso.replacingOccurrences(of: "${\(nome)}", with: sostituto)
                espanso = espanso.replacingOccurrences(of: "$\(nome)", with: sostituto)
            }
            risultato[chiave] = espanso
        }

        return risultato
    }
}
