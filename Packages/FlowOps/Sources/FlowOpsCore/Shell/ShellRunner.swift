import Foundation

/// Descrizione di un processo da eseguire.
public struct ShellInvocation: Sendable {
    public var executable: String
    public var arguments: [String]
    public var workingDirectory: String?
    public var environment: [String: String]
    /// Se presente, viene scritto sullo stdin del processo e lo stdin viene poi chiuso.
    public var standardInput: String?
    /// Secondi dopo i quali il processo viene terminato. `nil` = nessun limite.
    public var timeout: TimeInterval?
    public var inheritParentEnvironment: Bool
    /// Chiamata per ogni riga, mentre il processo la stampa: è quello che
    /// permette di vedere un'esecuzione lunga mentre succede, invece di
    /// aspettare la fine.
    public var onLine: (@Sendable (LogStream, String) -> Void)?

    public init(
        executable: String,
        arguments: [String],
        workingDirectory: String? = nil,
        environment: [String: String] = [:],
        standardInput: String? = nil,
        timeout: TimeInterval? = nil,
        inheritParentEnvironment: Bool = true,
        onLine: (@Sendable (LogStream, String) -> Void)? = nil
    ) {
        self.executable = executable
        self.arguments = arguments
        self.workingDirectory = workingDirectory
        self.environment = environment
        self.standardInput = standardInput
        self.timeout = timeout
        self.inheritParentEnvironment = inheritParentEnvironment
        self.onLine = onLine
    }
}

public struct ShellResult: Sendable {
    public var exitCode: Int32
    public var standardOutput: String
    public var standardError: String
    public var didTimeout: Bool
    public var duration: TimeInterval
}

/// Esegue processi figli con `Foundation.Process`, senza dipendenze esterne.
///
/// stdout e stderr vengono letti su due code separate: leggerli in sequenza
/// farebbe andare in stallo i processi che scrivono molto su entrambi.
public enum ShellRunner {
    public static func run(_ invocation: ShellInvocation) async throws -> ShellResult {
        let runner = ProcessRunner(invocation: invocation)
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                ProcessRunner.queue.async {
                    do {
                        continuation.resume(returning: try runner.runBlocking())
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            runner.cancel()
        }
    }
}

/// Incapsula un `Process` e il suo ciclo di vita bloccante su una coda dedicata.
private final class ProcessRunner: @unchecked Sendable {
    static let queue = DispatchQueue(
        label: "it.flowops.shell",
        qos: .userInitiated,
        attributes: .concurrent
    )

    private let invocation: ShellInvocation
    private let process = Process()
    private let lock = NSLock()
    private var didTimeout = false
    private var didCancel = false

    init(invocation: ShellInvocation) {
        self.invocation = invocation
    }

    func cancel() {
        lock.lock()
        didCancel = true
        lock.unlock()
        if process.isRunning {
            process.terminate()
        }
    }

    func runBlocking() throws -> ShellResult {
        let startedAt = Date()

        process.executableURL = URL(fileURLWithPath: invocation.executable)
        process.arguments = invocation.arguments
        if let workingDirectory = invocation.workingDirectory {
            process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)
        }
        var environment = invocation.inheritParentEnvironment
            ? ProcessInfo.processInfo.environment
            : [:]
        environment.merge(invocation.environment) { _, new in new }
        process.environment = environment

        let standardOutputPipe = Pipe()
        let standardErrorPipe = Pipe()
        let standardInputPipe = Pipe()
        process.standardOutput = standardOutputPipe
        process.standardError = standardErrorPipe
        process.standardInput = standardInputPipe

        do {
            try process.run()
        } catch {
            throw FlowOpsError.processLaunchFailed(
                executable: invocation.executable,
                reason: error.localizedDescription
            )
        }

        // Se la Task è stata annullata mentre partivamo, chiudi subito.
        lock.lock()
        let cancelledBeforeStart = didCancel
        lock.unlock()
        if cancelledBeforeStart, process.isRunning {
            process.terminate()
        }

        // Watchdog del timeout.
        var timer: DispatchSourceTimer?
        if let timeout = invocation.timeout, timeout > 0 {
            let source = DispatchSource.makeTimerSource(queue: ProcessRunner.queue)
            source.schedule(deadline: .now() + timeout)
            source.setEventHandler { [weak self] in
                guard let self, self.process.isRunning else { return }
                self.lock.lock()
                self.didTimeout = true
                self.lock.unlock()
                self.process.terminate()
            }
            source.resume()
            timer = source
        }

        // stdin: scritto su un'altra coda, poi chiuso.
        let inputHandle = standardInputPipe.fileHandleForWriting
        if let input = invocation.standardInput, !input.isEmpty {
            ProcessRunner.queue.async {
                try? inputHandle.write(contentsOf: Data(input.utf8))
                try? inputHandle.close()
            }
        } else {
            try? inputHandle.close()
        }

        // stdout e stderr letti in parallelo fino a EOF.
        // Si legge a pezzi invece che fino a EOF: ogni riga completa parte
        // subito verso chi guarda, e intanto si accumula tutto per il
        // risultato finale.
        let standardOutputBox = DataBox()
        let standardErrorBox = DataBox()
        let group = DispatchGroup()
        let onLine = invocation.onLine

        func leggi(_ handle: FileHandle, in box: DataBox, stream: LogStream) {
            var resto = Data()
            while true {
                let pezzo = handle.availableData
                if pezzo.isEmpty { break }
                box.append(pezzo)

                guard let onLine else { continue }
                resto.append(pezzo)
                while let aCapo = resto.firstIndex(of: UInt8(ascii: "\n")) {
                    let riga = resto[resto.startIndex..<aCapo]
                    resto = resto[resto.index(after: aCapo)...]
                    onLine(stream, String(decoding: Data(riga)))
                }
            }
            // Ultima riga senza a capo in fondo.
            if let onLine, !resto.isEmpty {
                onLine(stream, String(decoding: Data(resto)))
            }
        }

        ProcessRunner.queue.async(group: group) {
            leggi(standardOutputPipe.fileHandleForReading, in: standardOutputBox, stream: .standardOutput)
        }
        ProcessRunner.queue.async(group: group) {
            leggi(standardErrorPipe.fileHandleForReading, in: standardErrorBox, stream: .standardError)
        }

        process.waitUntilExit()
        group.wait()
        timer?.cancel()

        lock.lock()
        let timedOut = didTimeout
        let cancelled = didCancel
        lock.unlock()

        if cancelled, !timedOut {
            throw CancellationError()
        }

        return ShellResult(
            exitCode: process.terminationStatus,
            standardOutput: String(decoding: standardOutputBox.value),
            standardError: String(decoding: standardErrorBox.value),
            didTimeout: timedOut,
            duration: Date().timeIntervalSince(startedAt)
        )
    }
}

/// Buffer condiviso fra le code di lettura.
private final class DataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = Data()

    func append(_ dati: Data) {
        lock.lock()
        storage.append(dati)
        lock.unlock()
    }

    var value: Data {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            storage = newValue
            lock.unlock()
        }
    }
}

extension String {
    /// Output di un processo: UTF-8, con sostituzione dei byte non validi invece di perdere tutto.
    fileprivate init(decoding data: Data) {
        self = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }
}
