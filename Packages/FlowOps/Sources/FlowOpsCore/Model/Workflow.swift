import Foundation

/// Un workflow è un grafo di nodi salvato in un singolo file JSON versionabile in git.
public struct Workflow: Sendable, Hashable, Codable, Identifiable {
    /// Versione dello schema del file: serve per le migrazioni future.
    public static let currentSchemaVersion = 1

    public var id: UUID
    public var schemaVersion: Int
    public var name: String
    public var nodes: [WorkflowNode]
    public var connections: [Connection]

    public init(
        id: UUID = UUID(),
        schemaVersion: Int = Workflow.currentSchemaVersion,
        name: String,
        nodes: [WorkflowNode],
        connections: [Connection]
    ) {
        self.id = id
        self.schemaVersion = schemaVersion
        self.name = name
        self.nodes = nodes
        self.connections = connections
    }

    private enum CodingKeys: String, CodingKey {
        case id, schemaVersion, name, nodes, connections
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion)
            ?? Workflow.currentSchemaVersion
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Senza nome"
        nodes = try container.decodeIfPresent([WorkflowNode].self, forKey: .nodes) ?? []
        connections = try container.decodeIfPresent([Connection].self, forKey: .connections) ?? []
    }
}

/// Un nodo del grafo. `type` individua l'esecutore nel `NodeRegistry`.
public struct WorkflowNode: Sendable, Hashable, Codable, Identifiable {
    /// Id stabile, usato dalle connessioni e dai log.
    public var id: String
    /// Tipo di nodo, es. `trigger.manual`, `shell`.
    public var type: String
    /// Nome mostrato sul canvas.
    public var name: String
    /// Posizione sul canvas (serve all'editor, il motore la ignora).
    public var position: CanvasPoint?
    /// Configurazione specifica del tipo di nodo.
    public var parameters: [String: JSONValue]

    public init(
        id: String,
        type: String,
        name: String,
        position: CanvasPoint? = nil,
        parameters: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.type = type
        self.name = name
        self.position = position
        self.parameters = parameters
    }

    private enum CodingKeys: String, CodingKey {
        case id, type, name, position, parameters
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        type = try container.decode(String.self, forKey: .type)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? id
        position = try container.decodeIfPresent(CanvasPoint.self, forKey: .position)
        parameters = try container.decodeIfPresent([String: JSONValue].self, forKey: .parameters) ?? [:]
    }
}

/// Collegamento diretto fra l'uscita di un nodo e l'ingresso di un altro.
public struct Connection: Sendable, Hashable, Codable {
    public var from: String
    public var to: String
    /// Nome della porta d'uscita: `nil` significa l'uscita principale.
    /// Servirà ai nodi con più rami (Condition: `true` / `false`).
    public var fromPort: String?

    public init(from: String, to: String, fromPort: String? = nil) {
        self.from = from
        self.to = to
        self.fromPort = fromPort
    }
}

public struct CanvasPoint: Sendable, Hashable, Codable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

// MARK: - Lettura e scrittura su file

extension Workflow {
    public static func load(from url: URL) throws -> Workflow {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(Workflow.self, from: data)
    }

    public static func load(fromJSON json: String) throws -> Workflow {
        try JSONDecoder().decode(Workflow.self, from: Data(json.utf8))
    }

    public func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
