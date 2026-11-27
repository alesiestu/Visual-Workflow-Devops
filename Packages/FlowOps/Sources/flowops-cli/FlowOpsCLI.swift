import Foundation
import FlowOpsCore

/// Runner da riga di comando: serve per provare i workflow senza aprire l'app.
///
///     flowops run Examples/01-catena-semplice.flowops.json
///     flowops validate <file>
///     flowops nodes
@main
struct FlowOpsCLI {
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard let command = arguments.first else {
            printUsage()
            exit(64)
        }

        switch command {
        case "run":
            await run(arguments: Array(arguments.dropFirst()))
        case "validate":
            validate(arguments: Array(arguments.dropFirst()))
        case "nodes":
            for type in NodeRegistry.standard.registeredTypes {
                print(type)
            }
        case "help", "-h", "--help":
            printUsage()
        default:
            printError("Comando sconosciuto: \(command)")
            printUsage()
            exit(64)
        }
    }

    // MARK: - run

    private static func run(arguments: [String]) async {
        guard let path = arguments.first else {
            printError("Manca il percorso del workflow.")
            exit(64)
        }

        let url = URL(fileURLWithPath: path)
        let workflow: Workflow
        do {
            workflow = try Workflow.load(from: url)
        } catch {
            printError("Non riesco a leggere \(path): \(error.localizedDescription)")
            exit(66)
        }

        let engine = WorkflowEngine()
        do {
            let report = try await engine.run(
                workflow,
                workingDirectory: url.deletingLastPathComponent().path,
                onEvent: { event in print(format(event)) }
            )
            print("")
            print(summary(of: report))
            exit(report.status == .success ? 0 : 1)
        } catch {
            printError(error.localizedDescription)
            exit(65)
        }
    }

    // MARK: - validate

    private static func validate(arguments: [String]) {
        guard let path = arguments.first else {
            printError("Manca il percorso del workflow.")
            exit(64)
        }
        do {
            let workflow = try Workflow.load(from: URL(fileURLWithPath: path))
            let graph = try WorkflowGraph(workflow: workflow)
            let registry = NodeRegistry.standard
            let unknown = workflow.nodes.filter { registry.executor(for: $0.type) == nil }
            guard unknown.isEmpty else {
                printError(
                    "Tipi di nodo non registrati: "
                        + unknown.map { "\($0.id) (\($0.type))" }.joined(separator: ", ")
                )
                exit(65)
            }
            print("\"\(workflow.name)\" valido — \(workflow.nodes.count) nodi, ordine di esecuzione:")
            print("  " + graph.executionOrder.joined(separator: " → "))
        } catch {
            printError(error.localizedDescription)
            exit(65)
        }
    }

    // MARK: - Formattazione

    private static func format(_ event: ExecutionEvent) -> String {
        let time = Self.time(event.timestamp)
        switch event {
        case .runStarted(_, let workflowName, _):
            return "\(time)  ▶  \(workflowName)"
        case .nodeStarted(let nodeID, let nodeName, _):
            return "\(time)  ·  \(pad(nodeID))  \(nodeName)"
        case .nodeOutput(let nodeID, let stream, let line, _):
            let marker = stream == .standardError ? "!" : "│"
            return "\(time)  \(marker)  \(pad(nodeID))  \(line)"
        case .nodeFinished(let nodeID, _, let status, let message, let duration, _):
            let marker: String
            switch status {
            case .success: marker = "✓"
            case .failure: marker = "✗"
            case .skipped: marker = "–"
            case .cancelled: marker = "⊘"
            }
            let detail = message.map { "  \($0)" } ?? ""
            return "\(time)  \(marker)  \(pad(nodeID))  \(seconds(duration))\(detail)"
        case .runFinished(_, let status, let duration, _):
            let marker = status == .success ? "✔" : "✖"
            return "\(time)  \(marker)  run \(status.rawValue) in \(seconds(duration))"
        }
    }

    private static func summary(of report: ExecutionReport) -> String {
        var lines: [String] = []
        for node in report.nodes {
            let state = node.status.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0)
            lines.append("  \(state) \(pad(node.nodeID))  \(node.nodeName)")
            if let message = node.message {
                lines.append("            ↳ \(message)")
            }
        }
        if let output = report.lastOutput?["text"]?.stringValue, !output.isEmpty {
            lines.append("")
            lines.append("  Output finale: \(output)")
        }
        return lines.joined(separator: "\n")
    }

    private static func pad(_ value: String) -> String {
        value.count >= 12
            ? value
            : value.padding(toLength: 12, withPad: " ", startingAt: 0)
    }

    private static func seconds(_ duration: TimeInterval) -> String {
        String(format: "%.2fs", duration)
    }

    private static func time(_ date: Date) -> String {
        logTimeFormatter.string(from: date)
    }

    private static func printUsage() {
        print(
            """
            flowops — runner dei workflow FlowOps

            Uso:
              flowops run <workflow.json>        esegue il workflow e stampa i log
              flowops validate <workflow.json>   controlla grafo, tipi di nodo e ordine
              flowops nodes                      elenca i tipi di nodo disponibili
            """
        )
    }

    private static func printError(_ message: String) {
        FileHandle.standardError.write(Data("errore: \(message)\n".utf8))
    }
}

private let logTimeFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm:ss.SSS"
    return formatter
}()
