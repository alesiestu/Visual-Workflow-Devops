import Foundation
import Observation

/// Un runner per workflow, così più workflow girano insieme.
///
/// Con un runner solo, avviarne uno bloccava gli altri: i log e gli stati dei
/// nodi erano di chiunque avesse premuto Run per ultimo. Qui ogni workflow ha
/// il suo, tenuto per URL del file.
@Observable
final class WorkflowRunners {
    /// Il dizionario è fuori dall'osservazione di proposito: i runner si
    /// creano mentre una vista si disegna, e notificarlo lì rimetterebbe in
    /// coda un altro disegno. Quello che cambia davvero — se un workflow sta
    /// girando — lo osserva il runner, che è @Observable per conto suo.
    @ObservationIgnored private var runners: [URL: WorkflowRunner] = [:]

    /// Il runner del workflow, creato alla prima richiesta.
    func runner(for id: URL) -> WorkflowRunner {
        if let esistente = runners[id] { return esistente }
        let nuovo = WorkflowRunner()
        runners[id] = nuovo
        return nuovo
    }

    func isRunning(_ id: URL) -> Bool {
        runner(for: id).isRunning
    }

    /// Quanti workflow stanno girando adesso.
    var runningCount: Int {
        runners.values.count(where: \.isRunning)
    }

    /// Ferma tutte le run in corso.
    func stopAll() {
        for runner in runners.values where runner.isRunning {
            runner.stop()
        }
    }

    /// Dimentica il runner di un workflow che non c'è più.
    func forget(_ id: URL) {
        runners[id]?.stop()
        runners.removeValue(forKey: id)
    }
}
