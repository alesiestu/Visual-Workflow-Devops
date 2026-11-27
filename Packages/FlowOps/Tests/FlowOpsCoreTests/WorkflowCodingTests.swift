import Foundation
import Testing

@testable import FlowOpsCore

@Suite("Serializzazione del workflow su file")
struct WorkflowCodingTests {

    @Test("Un workflow sopravvive al giro di andata e ritorno in JSON")
    func roundTrip() throws {
        let original = Workflow(
            name: "Andata e ritorno",
            nodes: [
                WorkflowNode(
                    id: "trigger",
                    type: "trigger.manual",
                    name: "Avvio",
                    position: CanvasPoint(x: 140, y: 145),
                    parameters: ["payload": .string("21")]
                ),
                WorkflowNode(
                    id: "script",
                    type: "shell",
                    name: "Script",
                    position: CanvasPoint(x: 249, y: 145),
                    parameters: [
                        "script": .string("cat"),
                        "timeoutSeconds": .int(5),
                        "passInputAsStdin": .bool(true),
                    ]
                ),
            ],
            connections: [Connection(from: "trigger", to: "script")]
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Workflow.self, from: data)

        #expect(decoded == original)
    }

    @Test("JSON ha un solo tipo numerico: un double intero si rilegge come int")
    func numbersAreJSONNumbers() throws {
        let data = try JSONEncoder().encode(JSONValue.double(5))
        #expect(try JSONDecoder().decode(JSONValue.self, from: data) == .int(5))

        // I decimali restano decimali, e i parametri tipizzati accettano entrambe le forme.
        let decimal = try JSONDecoder().decode(
            JSONValue.self,
            from: try JSONEncoder().encode(JSONValue.double(0.4))
        )
        #expect(decimal == .double(0.4))
        #expect(JSONValue.int(5).doubleValue == 5.0)
    }

    @Test("I campi opzionali possono mancare nel file")
    func minimalJSON() throws {
        let json = """
        {
          "name": "Minimale",
          "nodes": [
            { "id": "uno", "type": "shell" }
          ],
          "connections": []
        }
        """

        let workflow = try Workflow.load(fromJSON: json)
        #expect(workflow.name == "Minimale")
        #expect(workflow.schemaVersion == Workflow.currentSchemaVersion)
        #expect(workflow.nodes.count == 1)
        // Senza "name" il nodo prende il proprio id, i parametri sono vuoti.
        #expect(workflow.nodes[0].name == "uno")
        #expect(workflow.nodes[0].parameters.isEmpty)
        #expect(workflow.nodes[0].position == nil)
    }

    @Test("Scrittura e rilettura da file")
    func writeAndRead() throws {
        let workflow = Workflow(
            name: "Su disco",
            nodes: [WorkflowNode(id: "uno", type: "shell", name: "Uno", parameters: ["script": .string("true")])],
            connections: []
        )

        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("flowops-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        try workflow.write(to: url)
        let reloaded = try Workflow.load(from: url)

        #expect(reloaded == workflow)
    }

    @Test("Il testo da passare a valle viene preso dal campo text")
    func inputTextConvention() {
        let objectWithText = JSONValue.object([
            "text": .string("42"),
            "stdout": .string("42\n"),
            "exitCode": .int(0),
        ])
        #expect(NodeInput(values: [objectWithText]).text == "42")

        // Senza campo "text" si usa il valore nudo.
        #expect(NodeInput(values: [.string("ciao")]).text == "ciao")
        #expect(NodeInput(values: [.int(7)]).text == "7")
        #expect(NodeInput.empty.text.isEmpty)
    }
}
