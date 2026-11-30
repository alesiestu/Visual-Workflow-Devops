import Foundation
import FlowOpsCore
import Observation

/// Esegue un workflow e tiene aggiornata la console.
///
/// Consuma lo `AsyncStream` del motore: gli eventi arrivano in ordine e
/// annullare la Task interrompe davvero il processo in corso.
@Observable
final class WorkflowRunner {

    struct LogLine: Identifiable {
        enum Kind {
            case info
            case output
            case error
            case success
            case failure
            case skipped
        }

        let id = UUID()
        let time: Date
        let nodeID: String?
        let kind: Kind
        let text: String
    }

    private(set) var lines: [LogLine] = []
    private(set) var nodeStates: [String: NodeRunStatus] = [:]
    private(set) var runningNodeID: String?
    private(set) var isRunning = false
    private(set) var report: ExecutionReport?
    /// Nome del workflow dell'ultima run, per non mostrare log di un altro workflow.
    private(set) var lastRunWorkflowID: URL?
    /// Le esecuzioni passate di questo workflow, dalla più recente.
    private(set) var history: [RunRecord] = []

    /// Dove finisce lo storico: un file per workflow, accanto ai workflow.
    static let historyStore = RunHistoryStore(
        folder: WorkflowLibrary.defaultFolder
            .deletingLastPathComponent()
            .appendingPathComponent("History", isDirectory: true)
    )

    /// Rilegge lo storico dal disco: serve quando si apre un workflow.
    func loadHistory(for file: WorkflowFile) {
        history = Self.historyStore.records(forWorkflowAt: file.url)
    }

    /// Dimentica le esecuzioni passate di questo workflow.
    func clearHistory(for file: WorkflowFile) {
        try? Self.historyStore.clear(forWorkflowAt: file.url)
        history = []
    }

    private var session: RunSession?

    func run(_ file: WorkflowFile) {
        guard !isRunning else { return }

        clear()
        lastRunWorkflowID = file.id
        isRunning = true

        // Timeout e variabili dichiarati in Impostazioni → Esecuzione.
        let session = WorkflowEngine().start(
            file.workflow,
            environment: ExecutionSettings.environment,
            workingDirectory: file.workingDirectory.path,
            defaultTimeout: ExecutionSettings.timeout
        )
        self.session = session

        Task { [weak self] in
            // Il consumo non viene mai annullato: così arrivano anche gli
            // aggiornamenti finali di una run interrotta.
            for await update in session.updates {
                self?.apply(update)
            }
            self?.isRunning = false
            self?.runningNodeID = nil
            self?.session = nil
        }
    }

    /// Interrompe la run: il processo figlio riceve SIGTERM e il motore
    /// chiude comunque il report, marcando i nodi come annullati.
    func stop() {
        session?.cancel()
    }

    func clear() {
        lines = []
        nodeStates = [:]
        runningNodeID = nil
        report = nil
    }

    /// Le righe stampate da un nodo solo.
    func lines(for nodeID: String) -> [LogLine] {
        lines.filter { $0.nodeID == nodeID }
    }

    func state(of nodeID: String) -> NodeRunStatus? {
        nodeStates[nodeID]
    }

    // MARK: - Eventi

    private func apply(_ update: RunUpdate) {
        switch update {
        case .event(let event):
            apply(event)
        case .finished(let report):
            self.report = report
            // Una run finita è una riga di storico: quando, quanto, com'è andata.
            if let url = lastRunWorkflowID,
               let aggiornato = try? Self.historyStore.append(
                   RunRecord(report: report),
                   forWorkflowAt: url
               ) {
                history = aggiornato
            }
            // Il report è la verità finale: allinea gli stati dei nodi.
            for result in report.nodes {
                nodeStates[result.nodeID] = result.status
            }
            isRunning = false
            runningNodeID = nil
        case .failed(let message):
            append(.error, message, at: Date())
            isRunning = false
            runningNodeID = nil
        }
    }

    private func apply(_ event: ExecutionEvent) {
        switch event {
        case .runStarted(_, let workflowName, let timestamp):
            append(.info, "Avvio di \"\(workflowName)\"", at: timestamp)

        case .nodeStarted(let nodeID, let nodeName, let timestamp):
            runningNodeID = nodeID
            nodeStates[nodeID] = nil
            append(.info, nodeName, at: timestamp, nodeID: nodeID)

        case .nodeOutput(let nodeID, let stream, let line, let timestamp):
            append(
                stream == .standardError ? .error : .output,
                line,
                at: timestamp,
                nodeID: nodeID
            )

        case .nodeFinished(let nodeID, _, let status, let message, let duration, let timestamp):
            nodeStates[nodeID] = status
            if runningNodeID == nodeID { runningNodeID = nil }

            let kind: LogLine.Kind
            switch status {
            case .success: kind = .success
            case .failure: kind = .failure
            case .skipped, .cancelled: kind = .skipped
            }
            let detail = message ?? String(format: "%.2fs", duration)
            append(kind, detail, at: timestamp, nodeID: nodeID)

        case .runFinished(_, let status, let duration, let timestamp):
            let testo: String
            switch status {
            case .success: testo = String(format: "Completato in %.2fs", duration)
            case .failure: testo = String(format: "Fallito dopo %.2fs", duration)
            case .cancelled: testo = String(format: "Interrotto dopo %.2fs", duration)
            }
            append(status == .success ? .success : .failure, testo, at: timestamp)
        }
    }

    private func append(_ kind: LogLine.Kind, _ text: String, at time: Date, nodeID: String? = nil) {
        lines.append(LogLine(time: time, nodeID: nodeID, kind: kind, text: text))
    }
}
