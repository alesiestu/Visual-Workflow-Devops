import Foundation

/// Una riga dello storico: com'è andata una run e quando.
///
/// È la versione da conservare dell'`ExecutionReport`: gli output lunghi
/// vengono accorciati, perché lo storico serve a sapere cosa è successo, non
/// a tenere copia di tutto quello che gli script hanno stampato.
public struct RunRecord: Sendable, Codable, Identifiable, Hashable {
    public let id: UUID
    public let workflowName: String
    public let status: RunStatus
    public let startedAt: Date
    public let finishedAt: Date
    public let nodes: [NodeRecord]

    public var duration: TimeInterval { finishedAt.timeIntervalSince(startedAt) }

    public init(
        id: UUID,
        workflowName: String,
        status: RunStatus,
        startedAt: Date,
        finishedAt: Date,
        nodes: [NodeRecord]
    ) {
        self.id = id
        self.workflowName = workflowName
        self.status = status
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.nodes = nodes
    }

    /// Quanti nodi sono andati bene, su quanti.
    public var successi: Int { nodes.count { $0.status == .success } }

    public init(report: ExecutionReport, outputLimit: Int = 2000) {
        self.init(
            id: report.id,
            workflowName: report.workflowName,
            status: report.status,
            startedAt: report.startedAt,
            finishedAt: report.finishedAt,
            nodes: report.nodes.map { NodeRecord(result: $0, outputLimit: outputLimit) }
        )
    }
}

public struct NodeRecord: Sendable, Codable, Hashable {
    public let nodeID: String
    public let nodeName: String
    public let status: NodeRunStatus
    public let duration: TimeInterval
    public let message: String?
    /// L'inizio dell'output, quanto basta per riconoscerlo nello storico.
    public let outputPreview: String?

    public init(
        nodeID: String,
        nodeName: String,
        status: NodeRunStatus,
        duration: TimeInterval,
        message: String?,
        outputPreview: String?
    ) {
        self.nodeID = nodeID
        self.nodeName = nodeName
        self.status = status
        self.duration = duration
        self.message = message
        self.outputPreview = outputPreview
    }

    public init(result: NodeResult, outputLimit: Int) {
        let testo = result.output?.pipeText
        self.init(
            nodeID: result.nodeID,
            nodeName: result.nodeName,
            status: result.status,
            duration: result.duration,
            message: result.message,
            outputPreview: testo.map { $0.count > outputLimit ? String($0.prefix(outputLimit)) + "…" : $0 }
        )
    }
}

/// Lo storico su disco: un file per workflow, accanto agli altri dati dell'app.
public struct RunHistoryStore: Sendable {
    /// Quante run tenere per workflow: le più vecchie si perdono.
    public static let maximumRecords = 200

    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    /// Le run di un workflow, dalla più recente.
    public func records(forWorkflowAt workflowURL: URL) -> [RunRecord] {
        guard let dati = try? Data(contentsOf: fileURL(for: workflowURL)) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let records = try? decoder.decode([RunRecord].self, from: dati) else { return [] }
        return records.sorted { $0.startedAt > $1.startedAt }
    }

    /// Aggiunge una run e restituisce lo storico aggiornato.
    @discardableResult
    public func append(_ record: RunRecord, forWorkflowAt workflowURL: URL) throws -> [RunRecord] {
        var records = records(forWorkflowAt: workflowURL)
        records.removeAll { $0.id == record.id }
        records.insert(record, at: 0)
        if records.count > Self.maximumRecords {
            records = Array(records.prefix(Self.maximumRecords))
        }

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(records).write(to: fileURL(for: workflowURL), options: .atomic)

        return records
    }

    public func clear(forWorkflowAt workflowURL: URL) throws {
        let url = fileURL(for: workflowURL)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    /// Un file per workflow, con un nome che ricorda da dove viene.
    public func fileURL(for workflowURL: URL) -> URL {
        let ammessi = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let base = workflowURL.lastPathComponent.unicodeScalars
            .map { ammessi.contains($0) ? Character($0) : "-" }
            .reduce(into: "") { $0.append($1) }
        return folder.appendingPathComponent("\(base).runs.json")
    }
}
