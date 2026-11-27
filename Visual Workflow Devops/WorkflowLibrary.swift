import Foundation
import FlowOpsCore
import Observation

/// Un workflow e il file da cui viene.
struct WorkflowFile: Identifiable, Hashable {
    var url: URL
    var workflow: Workflow

    var id: URL { url }

    /// Cartella in cui girano gli script del workflow.
    var workingDirectory: URL { url.deletingLastPathComponent() }
}

/// I workflow visibili nella sidebar.
///
/// Per ora stanno in una cartella su disco come file `.flowops.json`. La
/// persistenza vera (storico delle run, SwiftData) è il blocco 4.
@Observable
final class WorkflowLibrary {
    private(set) var files: [WorkflowFile] = []
    /// Problemi incontrati leggendo la cartella, da mostrare senza bloccare l'app.
    private(set) var problems: [String] = []

    /// Cartella di lavoro: `~/Library/Application Support/FlowOps/Workflows`.
    let folder: URL

    init(folder: URL? = nil) {
        self.folder = folder ?? Self.defaultFolder
        reload()
        if files.isEmpty {
            seed()
            reload()
        }
    }

    static var defaultFolder: URL {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("FlowOps/Workflows", isDirectory: true)
    }

    func reload() {
        problems = []
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: folder.path) {
            do {
                try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            } catch {
                problems.append("Non riesco a creare \(folder.path): \(error.localizedDescription)")
                return
            }
        }

        let urls: [URL]
        do {
            urls = try fileManager.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
            .filter { $0.pathExtension.lowercased() == "json" }
        } catch {
            problems.append("Non riesco a leggere \(folder.path): \(error.localizedDescription)")
            return
        }

        // I file aperti da fuori cartella restano nell'elenco finché l'app è aperta.
        let esterni = files.filter { $0.url.deletingLastPathComponent() != folder }

        var caricati: [WorkflowFile] = []
        for url in urls {
            do {
                caricati.append(WorkflowFile(url: url, workflow: try Workflow.load(from: url)))
            } catch {
                problems.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }

        files = (caricati + esterni).sorted { $0.workflow.name < $1.workflow.name }
    }

    /// Carica un file scelto dall'utente, anche fuori dalla cartella di lavoro.
    @discardableResult
    func open(_ url: URL) -> WorkflowFile? {
        do {
            let file = WorkflowFile(url: url, workflow: try Workflow.load(from: url))
            files.removeAll { $0.url == url }
            files.append(file)
            files.sort { $0.workflow.name < $1.workflow.name }
            return file
        } catch {
            problems.append("\(url.lastPathComponent): \(error.localizedDescription)")
            return nil
        }
    }

    /// Aggiorna la copia in elenco dopo che l'editor ha salvato.
    func replace(_ file: WorkflowFile) {
        if let index = files.firstIndex(where: { $0.url == file.url }) {
            files[index] = file
        } else {
            files.append(file)
        }
    }

    func file(withID id: URL?) -> WorkflowFile? {
        guard let id else { return nil }
        return files.first { $0.id == id }
    }

    /// Al primo avvio la cartella è vuota: ci metto un flusso di partenza
    /// che fa esattamente la cosa minima, uno script che passa il risultato a un altro.
    private func seed() {
        let workflow = Workflow(
            name: "Primo flusso",
            nodes: [
                WorkflowNode(
                    id: "trigger",
                    type: "trigger.manual",
                    name: "Avvio manuale",
                    position: CanvasPoint(x: 140, y: 145),
                    parameters: ["payload": .string("21")]
                ),
                WorkflowNode(
                    id: "raddoppia",
                    type: "shell",
                    name: "Raddoppia",
                    position: CanvasPoint(x: 300, y: 145),
                    parameters: ["script": .string("awk '{ print $1 * 2 }'")]
                ),
                WorkflowNode(
                    id: "commenta",
                    type: "shell",
                    name: "Commenta il risultato",
                    position: CanvasPoint(x: 460, y: 145),
                    parameters: [
                        "script": .string("printf 'Il doppio del payload è %s\\n' \"$FLOW_INPUT\"")
                    ]
                ),
            ],
            connections: [
                Connection(from: "trigger", to: "raddoppia"),
                Connection(from: "raddoppia", to: "commenta"),
            ]
        )

        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try workflow.write(to: folder.appendingPathComponent("primo-flusso.flowops.json"))
        } catch {
            problems.append("Non riesco a creare il flusso di esempio: \(error.localizedDescription)")
        }
    }
}
