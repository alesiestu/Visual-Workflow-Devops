import Foundation

/// Cosa arriva, in ordine, a chi guarda una run: gli eventi e poi l'esito.
public enum RunUpdate: Sendable {
    case event(ExecutionEvent)
    /// La run è finita: il report contiene l'esito nodo per nodo.
    case finished(ExecutionReport)
    /// Il workflow non è eseguibile (grafo non valido): la run non è mai partita.
    case failed(String)
}

/// Una run in corso: lo stream degli aggiornamenti e il modo di fermarla.
///
/// Fermare la run **non** interrompe lo stream: il motore marca i nodi come
/// `cancelled`, chiude il report e lo manda come ultimo aggiornamento. Chi
/// guarda riceve l'esito anche quando la run viene interrotta a metà.
public final class RunSession: Sendable {
    public let updates: AsyncStream<RunUpdate>
    private let cancellation: @Sendable () -> Void

    init(updates: AsyncStream<RunUpdate>, cancellation: @escaping @Sendable () -> Void) {
        self.updates = updates
        self.cancellation = cancellation
    }

    /// Interrompe la run: il processo in corso riceve SIGTERM.
    public func cancel() {
        cancellation()
    }
}

extension WorkflowEngine {
    /// Avvia il workflow e restituisce la sessione da osservare.
    ///
    /// Serve all'interfaccia: un solo canale, ordinato, consumabile con `for await`.
    public func start(
        _ workflow: Workflow,
        environment: [String: String] = [:],
        workingDirectory: String? = nil,
        defaultTimeout: TimeInterval = 60
    ) -> RunSession {
        let (stream, continuation) = AsyncStream<RunUpdate>.makeStream()

        let task = Task {
            do {
                let report = try await run(
                    workflow,
                    environment: environment,
                    workingDirectory: workingDirectory,
                    defaultTimeout: defaultTimeout,
                    onEvent: { continuation.yield(.event($0)) }
                )
                continuation.yield(.finished(report))
            } catch {
                let message = (error as? LocalizedError)?.errorDescription
                    ?? error.localizedDescription
                continuation.yield(.failed(message))
            }
            continuation.finish()
        }

        // Se chi guarda smette di consumare, la run si ferma comunque.
        continuation.onTermination = { reason in
            if case .cancelled = reason { task.cancel() }
        }

        return RunSession(updates: stream, cancellation: { task.cancel() })
    }
}
