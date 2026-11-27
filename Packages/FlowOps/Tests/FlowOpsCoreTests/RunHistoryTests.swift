import Foundation
import Testing

@testable import FlowOpsCore

@Suite("Storico delle esecuzioni")
struct RunHistoryTests {

    private func cartellaTemporanea() -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("flowops-storico-\(UUID().uuidString)")
        return url
    }

    @Test("Una run eseguita finisce nello storico del suo workflow")
    func salvaERilegge() async throws {
        let cartella = cartellaTemporanea()
        defer { try? FileManager.default.removeItem(at: cartella) }
        let storico = RunHistoryStore(folder: cartella)
        let workflowURL = URL(fileURLWithPath: "/tmp/mio.flowops.json")

        let workflow = Workflow(
            name: "Storico",
            nodes: [
                WorkflowNode(
                    id: "saluta",
                    type: "shell",
                    name: "Saluta",
                    parameters: ["script": .string("printf 'ciao'")]
                )
            ],
            connections: []
        )
        let report = try await WorkflowEngine().run(workflow)

        try storico.append(RunRecord(report: report), forWorkflowAt: workflowURL)

        let righe = storico.records(forWorkflowAt: workflowURL)
        #expect(righe.count == 1)
        let riga = try #require(righe.first)
        #expect(riga.workflowName == "Storico")
        #expect(riga.status == .success)
        #expect(riga.successi == 1)
        #expect(riga.nodes.first?.outputPreview == "ciao")
        #expect(riga.duration >= 0)
    }

    @Test("Le run si accumulano, dalla più recente")
    func ordineEConteggio() throws {
        let cartella = cartellaTemporanea()
        defer { try? FileManager.default.removeItem(at: cartella) }
        let storico = RunHistoryStore(folder: cartella)
        let workflowURL = URL(fileURLWithPath: "/tmp/mio.flowops.json")

        let adesso = Date()
        for indice in 0..<3 {
            try storico.append(
                RunRecord(
                    id: UUID(),
                    workflowName: "Tre volte",
                    status: indice == 1 ? .failure : .success,
                    startedAt: adesso.addingTimeInterval(Double(indice) * 60),
                    finishedAt: adesso.addingTimeInterval(Double(indice) * 60 + 2),
                    nodes: []
                ),
                forWorkflowAt: workflowURL
            )
        }

        let righe = storico.records(forWorkflowAt: workflowURL)
        #expect(righe.count == 3)
        // La più recente in cima.
        #expect(righe[0].startedAt > righe[1].startedAt)
        #expect(righe.count { $0.status == .failure } == 1)
    }

    @Test("Workflow diversi hanno storici diversi, e si può svuotare")
    func storiciSeparati() throws {
        let cartella = cartellaTemporanea()
        defer { try? FileManager.default.removeItem(at: cartella) }
        let storico = RunHistoryStore(folder: cartella)
        let primo = URL(fileURLWithPath: "/tmp/primo.flowops.json")
        let secondo = URL(fileURLWithPath: "/tmp/secondo.flowops.json")

        func riga(_ nome: String) -> RunRecord {
            RunRecord(
                id: UUID(),
                workflowName: nome,
                status: .success,
                startedAt: Date(),
                finishedAt: Date(),
                nodes: []
            )
        }

        try storico.append(riga("Primo"), forWorkflowAt: primo)
        try storico.append(riga("Secondo"), forWorkflowAt: secondo)

        #expect(storico.records(forWorkflowAt: primo).first?.workflowName == "Primo")
        #expect(storico.records(forWorkflowAt: secondo).first?.workflowName == "Secondo")

        try storico.clear(forWorkflowAt: primo)
        #expect(storico.records(forWorkflowAt: primo).isEmpty)
        #expect(storico.records(forWorkflowAt: secondo).count == 1)
    }
}
