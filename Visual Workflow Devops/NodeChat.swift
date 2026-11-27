import FlowOpsCore
import SwiftUI

@Observable
final class NodeChat {
    struct Message: Identifiable {
        let id = UUID()
        let author: String
        let text: String
    }

    var draft = ""
    var messages: [Message] = []
    var error: String?
    var proposal: String?
    var replaced = false
    var task: Task<Void, Never>?

    func send(script: String, interpreter: String, agent: ScriptAgent, model: String, replacement: ((String) -> Bool)? = nil) {
        let question = replacement != nil ? "Trasforma la tua ultima risposta nello script completo da inserire nel nodo. Restituisci un unico blocco di codice." : draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, task == nil else { return }
        messages.append(Message(author: "Tu", text: question))
        if replacement == nil { draft = "" }
        replaced = false
        error = nil
        proposal = nil
        let history = messages.map { "\($0.author): \($0.text)" }.joined(separator: "\n\n")
        let prompt = "Interprete: \(interpreter)\nScript corrente:\n\(script)\n\nConversazione:\n\(history)"
        task = Task {
            defer { task = nil }
            do {
                let result = try await agent.request(prompt: prompt, model: model)
                try Task.checkCancellation()
                let reply = result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !result.didTimeout, result.exitCode == 0, !reply.isEmpty else {
                    error = result.didTimeout ? "Tempo di risposta scaduto." :
                        agent.title + " non ha restituito una risposta. " + String((result.standardError.isEmpty ? result.standardOutput : result.standardError).suffix(900))
                    if replacement == nil { draft = question }
                    messages.removeLast()
                    return
                }
                messages.append(Message(author: agent == .pi ? "Pi · " + model : agent.title, text: reply))
                let parts = reply.components(separatedBy: "```")
                if parts.count == 3, let newline = parts[1].firstIndex(of: "\n") {
                    let code = String(parts[1][parts[1].index(after: newline)...])
                    if !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { proposal = code }
                }
                if let replacement {
                    if let proposal {
                        replaced = replacement(proposal)
                        if !replaced { error = "Lo script è cambiato durante la richiesta. Puoi applicare la proposta con un nuovo clic." }
                    } else {
                        error = "L’agente non ha restituito uno script completo. Chiarisci la richiesta o riprova."
                    }
                }
            } catch {
                self.error = Task.isCancelled ? "Richiesta interrotta." : error.localizedDescription
                if replacement == nil { draft = question }
                messages.removeLast()
            }
        }
    }
}

struct NodeChatView: View {
    @AppStorage("scriptAgent") private var agent = ScriptAgent.pi
    @AppStorage("scriptPiModel") private var model = ScriptAgent.defaultModel
    @Bindable var chat: NodeChat
    @Binding var script: String
    let interpreter: String

    var body: some View {
        DisclosureGroup("Chiedi a " + agent.title) {
            VStack(alignment: .leading, spacing: 6) {
                if !chat.messages.isEmpty {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(chat.messages) { message in
                                    VStack(alignment: .leading) {
                                        Text(message.author).font(.caption.bold())
                                        Text(verbatim: message.text).textSelection(.enabled)
                                    }.id(message.id)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 110)
                        .onChange(of: chat.messages.last?.id) { _, id in
                            if let id { proxy.scrollTo(id, anchor: .top) }
                        }
                    }
                }
                if let error = chat.error { Text(verbatim: error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
                TextField("Descrivi lo script o chiedi una modifica", text: $chat.draft, axis: .vertical)
                    .textFieldStyle(.roundedBorder).lineLimit(1...3)
                    .disabled(chat.task != nil)
                HStack {
                    if chat.task != nil {
                        ProgressView().controlSize(.small)
                        Button("Interrompi") { chat.task?.cancel() }
                    } else {
                        Button("Invia") { chat.send(script: script, interpreter: interpreter, agent: agent, model: model) }
                            .disabled(chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if let last = chat.messages.last, last.author != "Tu", chat.task == nil {
                        Button(chat.replaced ? "Script sostituito" : "Sostituisci script") {
                            if let proposal = chat.proposal {
                                script = proposal
                                chat.replaced = true
                            } else {
                                let original = script
                                chat.send(script: original, interpreter: interpreter, agent: agent, model: model) { code in
                                    guard script == original else { return false }
                                    script = code
                                    return true
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(chat.replaced)
                    }
                }
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }
}
