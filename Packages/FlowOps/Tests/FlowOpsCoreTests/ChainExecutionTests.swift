import Foundation
import Testing

@testable import FlowOpsCore

@Suite("Esecuzione di una catena di script")
struct ChainExecutionTests {

    /// Il caso base del progetto: il risultato di uno script finisce nello script successivo.
    @Test("Lo stdout del primo script arriva al secondo su stdin")
    func chainViaStandardInput() async throws {
        let workflow = Workflow(
            name: "Catena semplice",
            nodes: [
                WorkflowNode(
                    id: "trigger",
                    type: "trigger.manual",
                    name: "Avvio",
                    parameters: ["payload": .string("21")]
                ),
                WorkflowNode(
                    id: "raddoppia",
                    type: "shell",
                    name: "Raddoppia",
                    parameters: ["script": .string("awk '{ print $1 * 2 }'")]
                ),
                WorkflowNode(
                    id: "commenta",
                    type: "shell",
                    name: "Commenta",
                    parameters: ["script": .string("printf 'risultato %s' \"$(cat)\"")]
                ),
            ],
            connections: [
                Connection(from: "trigger", to: "raddoppia"),
                Connection(from: "raddoppia", to: "commenta"),
            ]
        )

        let report = try await WorkflowEngine().run(workflow)

        #expect(report.status == .success)
        #expect(report.nodes.count == 3)
        #expect(report.result(for: "raddoppia")?.output?["text"]?.stringValue == "42")
        #expect(report.result(for: "raddoppia")?.output?["exitCode"]?.intValue == 0)
        #expect(report.lastOutput?["text"]?.stringValue == "risultato 42")
    }

    @Test("L'input è disponibile anche nella variabile FLOW_INPUT")
    func inputAsEnvironmentVariable() async throws {
        let workflow = Workflow(
            name: "Variabile d'ambiente",
            nodes: [
                WorkflowNode(
                    id: "trigger",
                    type: "trigger.manual",
                    name: "Avvio",
                    parameters: ["payload": .string("ciao")]
                ),
                WorkflowNode(
                    id: "eco",
                    type: "shell",
                    name: "Eco",
                    parameters: [
                        "script": .string("printf '%s mondo' \"$FLOW_INPUT\""),
                        // stdin disattivato di proposito: conta solo la variabile.
                        "passInputAsStdin": .bool(false),
                    ]
                ),
            ],
            connections: [Connection(from: "trigger", to: "eco")]
        )

        let report = try await WorkflowEngine().run(workflow)

        #expect(report.status == .success)
        #expect(report.lastOutput?["text"]?.stringValue == "ciao mondo")
    }

    @Test("Le variabili passate alla run arrivano agli script")
    func runEnvironmentIsForwarded() async throws {
        let workflow = Workflow(
            name: "Ambiente della run",
            nodes: [
                WorkflowNode(
                    id: "eco",
                    type: "shell",
                    name: "Eco",
                    parameters: ["script": .string("printf '%s' \"$AMBIENTE\"")]
                )
            ],
            connections: []
        )

        let report = try await WorkflowEngine().run(workflow, environment: ["AMBIENTE": "staging"])

        #expect(report.lastOutput?["text"]?.stringValue == "staging")
    }

    @Test("Un nodo che fallisce ferma il suo ramo e lascia correre gli altri")
    func failureSkipsOnlyDownstream() async throws {
        let workflow = Workflow(
            name: "Fallimento",
            nodes: [
                WorkflowNode(id: "trigger", type: "trigger.manual", name: "Avvio"),
                WorkflowNode(
                    id: "fallisce",
                    type: "shell",
                    name: "Fallisce",
                    parameters: ["script": .string("echo 'qualcosa non va' >&2; exit 3")]
                ),
                WorkflowNode(
                    id: "aValle",
                    type: "shell",
                    name: "A valle",
                    parameters: ["script": .string("echo 'non dovrei partire'")]
                ),
                WorkflowNode(
                    id: "ramoIndipendente",
                    type: "shell",
                    name: "Ramo indipendente",
                    parameters: ["script": .string("echo ok")]
                ),
            ],
            connections: [
                Connection(from: "trigger", to: "fallisce"),
                Connection(from: "fallisce", to: "aValle"),
                Connection(from: "trigger", to: "ramoIndipendente"),
            ]
        )

        let report = try await WorkflowEngine().run(workflow)

        #expect(report.status == .failure)
        #expect(report.result(for: "fallisce")?.status == .failure)
        #expect(report.result(for: "fallisce")?.message?.contains("exit code 3") == true)
        #expect(report.result(for: "aValle")?.status == .skipped)
        #expect(report.result(for: "ramoIndipendente")?.status == .success)
    }

    @Test("Con allowNonZeroExit un exit code diverso da zero non è un errore")
    func allowNonZeroExit() async throws {
        let workflow = Workflow(
            name: "Exit tollerato",
            nodes: [
                WorkflowNode(
                    id: "grep",
                    type: "shell",
                    name: "Grep senza risultati",
                    parameters: [
                        "script": .string("printf 'niente'; exit 1"),
                        "allowNonZeroExit": .bool(true),
                    ]
                )
            ],
            connections: []
        )

        let report = try await WorkflowEngine().run(workflow)

        #expect(report.status == .success)
        #expect(report.lastOutput?["exitCode"]?.intValue == 1)
        #expect(report.lastOutput?["text"]?.stringValue == "niente")
    }

    @Test("Un nodo può riprendere l'output di un altro per nome, anche non collegato")
    func outputPerNome() async throws {
        let workflow = Workflow(
            name: "Output per nome",
            nodes: [
                WorkflowNode(
                    id: "uso-disco",
                    type: "shell",
                    name: "Uso disco",
                    parameters: ["script": .string("printf '42'")]
                ),
                WorkflowNode(
                    id: "memoria",
                    type: "shell",
                    name: "Memoria",
                    parameters: ["script": .string("printf '7'")]
                ),
                WorkflowNode(
                    id: "riepilogo",
                    type: "shell",
                    name: "Riepilogo",
                    parameters: [
                        // "memoria" non è a monte di questo nodo: arriva per nome.
                        "script": .string(
                            "printf 'disco %s, memoria %s' \"$FLOW_OUT_USO_DISCO\" \"$FLOW_OUT_MEMORIA\""
                        )
                    ]
                ),
            ],
            connections: [
                Connection(from: "uso-disco", to: "riepilogo")
            ]
        )

        let report = try await WorkflowEngine().run(workflow)

        #expect(report.status == .success)
        #expect(report.lastOutput?["text"]?.stringValue == "disco 42, memoria 7")
    }

    @Test("Senza JSON dello script, l'output diventa un JSON di righe")
    func jsonDalleRighe() async throws {
        let workflow = Workflow(
            name: "Righe",
            nodes: [
                WorkflowNode(
                    id: "elenco",
                    type: "shell",
                    name: "Elenco",
                    parameters: ["script": .string("printf 'alfa\\nbeta\\ngamma\\n'")]
                ),
                WorkflowNode(
                    id: "seconda",
                    type: "shell",
                    name: "Prende la seconda riga",
                    parameters: [
                        "script": .string("printf '%s (di %s)' \"$FLOW_OUT_ELENCO_2\" \"$FLOW_OUT_ELENCO_COUNT\"")
                    ]
                ),
            ],
            connections: [Connection(from: "elenco", to: "seconda")]
        )

        let report = try await WorkflowEngine().run(workflow)

        #expect(report.status == .success)
        let elenco = try #require(report.result(for: "elenco")?.output)
        #expect(elenco["jsonSource"]?.stringValue == "righe")
        #expect(elenco["json"] == .array([.string("alfa"), .string("beta"), .string("gamma")]))
        // Le righe si contano da 1, come in un file.
        #expect(report.lastOutput?["text"]?.stringValue == "beta (di 3)")
    }

    @Test("Se lo script stampa un JSON, i suoi campi si chiamano per nome")
    func jsonDalloScript() async throws {
        let workflow = Workflow(
            name: "JSON dello script",
            nodes: [
                WorkflowNode(
                    id: "disco",
                    type: "shell",
                    name: "Disco",
                    parameters: [
                        "script": .string(#"printf '{"uso": 42, "punto": "/", "ok": true}'"#)
                    ]
                ),
                WorkflowNode(
                    id: "valuta",
                    type: "shell",
                    name: "Valuta",
                    parameters: [
                        "script": .string("printf '%s al %s%%' \"$FLOW_OUT_DISCO_PUNTO\" \"$FLOW_OUT_DISCO_USO\"")
                    ]
                ),
            ],
            connections: [Connection(from: "disco", to: "valuta")]
        )

        let report = try await WorkflowEngine().run(workflow)

        #expect(report.status == .success)
        let disco = try #require(report.result(for: "disco")?.output)
        #expect(disco["jsonSource"]?.stringValue == "script")
        #expect(disco["json"]?["uso"]?.intValue == 42)
        #expect(report.lastOutput?["text"]?.stringValue == "/ al 42%")
    }

    @Test("Un numero da solo resta una riga, non diventa JSON")
    func scalareNonStrutturato() {
        let (valore, origine) = StructuredOutput.from(standardOutput: "42")
        #expect(origine == .righe)
        #expect(valore == .array([.string("42")]))

        let (vuoto, origineVuoto) = StructuredOutput.from(standardOutput: "   \n ")
        #expect(origineVuoto == .righe)
        #expect(vuoto == .array([]))
    }

    @Test("I nodi usano il PATH della shell di login, a meno di dirgli di no")
    func pathDellaShellDiLogin() async throws {
        func pathVisto(da parametri: [String: JSONValue]) async throws -> String? {
            var parametriCompleti = parametri
            parametriCompleti["script"] = .string("printf '%s' \"$PATH\"")
            let workflow = Workflow(
                name: "PATH",
                nodes: [WorkflowNode(id: "path", type: "shell", name: "PATH", parameters: parametriCompleti)],
                connections: []
            )
            let report = try await WorkflowEngine().run(workflow)
            #expect(report.status == .success)
            return report.lastOutput?["text"]?.stringValue
        }

        // Con useLoginPath disattivato resta il PATH del processo.
        let pathDelProcesso = ProcessInfo.processInfo.environment["PATH"]
        #expect(try await pathVisto(da: ["useLoginPath": .bool(false)]) == pathDelProcesso)

        // Di default arriva quello della shell di login, se la shell risponde.
        guard let pathDiLogin = await LoginShellEnvironment.shared.path() else { return }
        #expect(try await pathVisto(da: [:]) == pathDiLogin)
    }

    @Test("Le variabili scritte nelle impostazioni arrivano agli script")
    func variabiliDelleImpostazioni() async throws {
        let dichiarate = EnvironmentFile.parse(
            """
            # ambiente di prova
            export PROGETTO=pi-analytics
            TOKEN = "abc 123"
            PATH=/opt/mio/bin:$PATH
            riga senza uguale
            """
        )

        #expect(dichiarate["PROGETTO"] == "pi-analytics")
        #expect(dichiarate["TOKEN"] == "abc 123")
        #expect(dichiarate.count == 3)

        let workflow = Workflow(
            name: "Ambiente",
            nodes: [
                WorkflowNode(
                    id: "mostra",
                    type: "shell",
                    name: "Mostra",
                    parameters: [
                        "script": .string("printf '%s|%s' \"$PROGETTO\" \"${PATH%%:*}\"")
                    ]
                )
            ],
            connections: []
        )

        let report = try await WorkflowEngine().run(workflow, environment: dichiarate)

        #expect(report.status == .success)
        // La variabile arriva, e `$PATH` nel valore si è espanso invece di
        // cancellare quello che c'era.
        #expect(report.lastOutput?["text"]?.stringValue == "pi-analytics|/opt/mio/bin")
    }

    @Test("Il timeout predefinito della run vale per i nodi che non ne hanno uno")
    func timeoutPredefinito() async throws {
        let workflow = Workflow(
            name: "Timeout predefinito",
            nodes: [
                WorkflowNode(
                    id: "dorme",
                    type: "shell",
                    name: "Dorme",
                    // Nessun timeoutSeconds: deve valere quello della run.
                    parameters: ["script": .string("sleep 10")]
                )
            ],
            connections: []
        )

        let report = try await WorkflowEngine().run(workflow, defaultTimeout: 0.4)

        #expect(report.status == .failure)
        #expect(report.result(for: "dorme")?.message?.contains("timeout di 0.4s") == true)
        #expect(report.duration < 5)
    }

    @Test("Le righe arrivano mentre lo script gira, non alla fine")
    func outputInTempoReale() async throws {
        let workflow = Workflow(
            name: "Tempo reale",
            nodes: [
                WorkflowNode(
                    id: "lento",
                    type: "shell",
                    name: "Stampa e aspetta",
                    parameters: [
                        "script": .string("echo prima; sleep 1; echo dopo"),
                        "timeoutSeconds": .double(20),
                    ]
                )
            ],
            connections: []
        )

        let collector = EventCollector()
        let avvio = Date()
        _ = try await WorkflowEngine().run(workflow) { evento in
            if case .nodeOutput(_, _, let riga, _) = evento {
                collector.appendLine(riga, at: Date().timeIntervalSince(avvio))
            }
        }

        let righe = collector.righe
        #expect(righe.map(\.testo) == ["prima", "dopo"])

        // "prima" deve arrivare prima che lo script finisca: con l'output
        // raccolto alla fine arriverebbero tutte insieme dopo il sleep.
        let primaRiga = try #require(righe.first)
        let secondaRiga = try #require(righe.last)
        #expect(primaRiga.istante < 0.9)
        #expect(secondaRiga.istante > primaRiga.istante + 0.5)
    }

    @Test("Il nome della variabile si ricava dall'id del nodo")
    func nomeVariabile() {
        #expect(ExecutionContext.outputVariableName(forNodeID: "raddoppia") == "FLOW_OUT_RADDOPPIA")
        #expect(ExecutionContext.outputVariableName(forNodeID: "uso-disco") == "FLOW_OUT_USO_DISCO")
        #expect(ExecutionContext.outputVariableName(forNodeID: "nodo.2") == "FLOW_OUT_NODO_2")
        // Un id che comincia per cifra non farebbe un nome di variabile valido.
        #expect(ExecutionContext.outputVariableName(forNodeID: "2fase") == "FLOW_OUT__2FASE")
    }

    @Test("Uno script con shebang viene eseguito dal suo interprete")
    func shebangDecidesTheInterpreter() async throws {
        let workflow = Workflow(
            name: "Shebang",
            nodes: [
                WorkflowNode(
                    id: "bash",
                    type: "shell",
                    name: "Script bash",
                    parameters: [
                        // La shell del nodo resta zsh: deve vincere lo shebang.
                        "script": .string(
                            """
                            #!/bin/bash
                            if [ -n "$BASH_VERSION" ]; then
                              echo "sono bash"
                            else
                              echo "non sono bash"
                            fi
                            """
                        ),
                        "shell": .string("/bin/zsh"),
                    ]
                )
            ],
            connections: []
        )

        let report = try await WorkflowEngine().run(workflow)

        #expect(report.status == .success)
        #expect(report.lastOutput?["text"]?.stringValue == "sono bash")
    }

    @Test("Uno script multilinea senza shebang gira nella shell del nodo")
    func multilineScriptInNodeShell() async throws {
        let workflow = Workflow(
            name: "Script multilinea",
            nodes: [
                WorkflowNode(
                    id: "conta",
                    type: "shell",
                    name: "Conta le righe",
                    parameters: [
                        "script": .string(
                            """
                            # commento iniziale
                            totale=0
                            for numero in 1 2 3 4; do
                              totale=$((totale + numero))
                            done
                            printf 'somma: %s' "$totale"
                            """
                        )
                    ]
                )
            ],
            connections: []
        )

        let report = try await WorkflowEngine().run(workflow)

        #expect(report.status == .success)
        #expect(report.lastOutput?["text"]?.stringValue == "somma: 10")
    }

    @Test("Uno script che non finisce viene chiuso dal timeout")
    func timeout() async throws {
        let workflow = Workflow(
            name: "Timeout",
            nodes: [
                WorkflowNode(
                    id: "dorme",
                    type: "shell",
                    name: "Dorme troppo",
                    parameters: [
                        "script": .string("sleep 10"),
                        "timeoutSeconds": .double(0.4),
                    ]
                )
            ],
            connections: []
        )

        let report = try await WorkflowEngine().run(workflow)

        #expect(report.status == .failure)
        #expect(report.result(for: "dorme")?.status == .failure)
        #expect(report.result(for: "dorme")?.message?.contains("timeout") == true)
        #expect(report.duration < 5)
    }

    @Test("Un tipo di nodo non registrato fa fallire il nodo, non il motore")
    func unknownNodeType() async throws {
        let workflow = Workflow(
            name: "Tipo sconosciuto",
            nodes: [WorkflowNode(id: "misterioso", type: "quantum.flux", name: "Misterioso")],
            connections: []
        )

        let report = try await WorkflowEngine().run(workflow)

        #expect(report.status == .failure)
        #expect(report.result(for: "misterioso")?.message?.contains("quantum.flux") == true)
    }

    @Test("Gli eventi raccontano la run nell'ordine giusto")
    func eventStream() async throws {
        let workflow = Workflow(
            name: "Eventi",
            nodes: [
                WorkflowNode(
                    id: "due-righe",
                    type: "shell",
                    name: "Due righe",
                    parameters: ["script": .string("echo prima; echo seconda")]
                )
            ],
            connections: []
        )

        let collector = EventCollector()
        _ = try await WorkflowEngine().run(workflow) { collector.append($0) }

        // runStarted, nodeStarted, due righe di output, nodeFinished, runFinished.
        let events = collector.events
        #expect(events.count == 6)

        guard case .runStarted(_, let name, _) = events.first else {
            Issue.record("Il primo evento deve essere runStarted")
            return
        }
        #expect(name == "Eventi")

        let righe = events.compactMap { event -> String? in
            if case .nodeOutput(_, _, let line, _) = event { return line }
            return nil
        }
        #expect(righe == ["prima", "seconda"])

        guard case .runFinished(_, let status, _, _) = events.last else {
            Issue.record("L'ultimo evento deve essere runFinished")
            return
        }
        #expect(status == .success)
    }

    @Test("Interrompere la RunSession chiude comunque il report")
    func cancelRunSession() async throws {
        let workflow = Workflow(
            name: "Interruzione dall'interfaccia",
            nodes: [
                WorkflowNode(
                    id: "lungo",
                    type: "shell",
                    name: "Script lungo",
                    parameters: ["script": .string("sleep 10"), "timeoutSeconds": .double(0)]
                ),
                WorkflowNode(
                    id: "dopo",
                    type: "shell",
                    name: "Dopo",
                    parameters: ["script": .string("echo ok")]
                ),
            ],
            connections: [Connection(from: "lungo", to: "dopo")]
        )

        let session = WorkflowEngine().start(workflow)

        let stopper = Task {
            try await Task.sleep(for: .milliseconds(300))
            session.cancel()
        }
        defer { stopper.cancel() }

        // Chi guarda continua a consumare: deve ricevere l'esito della run interrotta.
        var report: ExecutionReport?
        var cancellati = 0
        for await update in session.updates {
            switch update {
            case .finished(let value):
                report = value
            case .event(.nodeFinished(_, _, let status, _, _, _)) where status == .cancelled:
                cancellati += 1
            default:
                break
            }
        }

        let esito = try #require(report)
        #expect(esito.status == .cancelled)
        #expect(esito.result(for: "lungo")?.status == .cancelled)
        #expect(esito.result(for: "dopo")?.status == .cancelled)
        #expect(cancellati >= 1)
        #expect(esito.duration < 5)
    }

    @Test("Annullare la Task interrompe la run")
    func cancellation() async throws {
        let workflow = Workflow(
            name: "Annullamento",
            nodes: [
                WorkflowNode(
                    id: "dorme",
                    type: "shell",
                    name: "Dorme",
                    parameters: ["script": .string("sleep 10"), "timeoutSeconds": .double(0)]
                ),
                WorkflowNode(
                    id: "dopo",
                    type: "shell",
                    name: "Dopo",
                    parameters: ["script": .string("echo ok")]
                ),
            ],
            connections: [Connection(from: "dorme", to: "dopo")]
        )

        let task = Task { try await WorkflowEngine().run(workflow) }
        try await Task.sleep(for: .milliseconds(300))
        task.cancel()

        let report = try await task.value

        #expect(report.status == .cancelled)
        #expect(report.result(for: "dorme")?.status == .cancelled)
        #expect(report.result(for: "dopo")?.status == .cancelled)
        #expect(report.duration < 5)
    }
}

/// Raccoglie gli eventi emessi durante una run (il callback arriva da code diverse).
private final class EventCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [ExecutionEvent] = []

    func append(_ event: ExecutionEvent) {
        lock.lock()
        storage.append(event)
        lock.unlock()
    }

    var events: [ExecutionEvent] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    /// Righe con il momento in cui sono arrivate, per vedere se lo streaming
    /// è davvero tale.
    private var righeConIstante: [(testo: String, istante: TimeInterval)] = []

    func appendLine(_ testo: String, at istante: TimeInterval) {
        lock.lock()
        righeConIstante.append((testo, istante))
        lock.unlock()
    }

    var righe: [(testo: String, istante: TimeInterval)] {
        lock.lock()
        defer { lock.unlock() }
        return righeConIstante
    }
}
