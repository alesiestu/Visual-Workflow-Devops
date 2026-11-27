# Visual Workflow Devops (FlowOps)

Workflow studio nativo per macOS, local-first, pensato per flussi tecnici:
script, server, container, API, agenti AI. Non un clone di n8n: un canvas +
un motore di esecuzione per il lavoro quotidiano di sviluppo e sistemistica.

## Stato

**Blocco 1 completato**: il motore di esecuzione esiste, è testato e si guida da
riga di comando. Il flusso minimo — l'output di uno script che entra in un altro
script — funziona end-to-end. L'interfaccia non c'è ancora.

## Com'è organizzato il repo

| Percorso | Cosa contiene |
| --- | --- |
| `Visual Workflow Devops.xcodeproj` | progetto Xcode dell'app (target SwiftUI macOS) |
| `Visual Workflow Devops/` | sorgenti dell'app: per ora il template SwiftUI |
| `Packages/FlowOps/` | package SPM con il motore, indipendente dall'interfaccia |
| `Packages/FlowOps/Sources/FlowOpsCore/` | modello, grafo, motore, nodi, esecuzione processi |
| `Packages/FlowOps/Sources/flowops-cli/` | `flowops`, runner da terminale |
| `Packages/FlowOps/Tests/` | test del motore (swift-testing) |
| `Examples/` | workflow di esempio in JSON |
| `docs/formato-workflow.md` | schema del file `.flowops.json` e convenzioni dei nodi |

Il motore sta in un package separato di proposito: si compila e si testa in meno
di un secondo senza aprire Xcode, e l'app lo importerà con `import FlowOpsCore`.

## Provarlo adesso

```bash
swift build --package-path Packages/FlowOps
```

```bash
Packages/FlowOps/.build/debug/flowops run Examples/01-catena-semplice.flowops.json
```

```bash
swift test --package-path Packages/FlowOps
```

Output della catena di esempio:

```
11:09:55.641  ▶  Catena semplice
11:09:55.645  ·  trigger       Avvio manuale
11:09:55.645  ✓  trigger       0.00s
11:09:55.645  ·  raddoppia     Raddoppia
11:09:55.652  │  raddoppia     42
11:09:55.653  ✓  raddoppia     0.01s
11:09:55.653  ·  commenta      Commenta il risultato
11:09:55.657  │  commenta      Il doppio del payload è 42
11:09:55.657  ✓  commenta      0.00s
11:09:55.657  ✔  run success in 0.02s
```

Altri comandi: `flowops validate <file>` (grafo, tipi di nodo e ordine di
esecuzione), `flowops nodes` (tipi disponibili).

## Come funziona il motore

1. `WorkflowGraph` valida il grafo e lo mette in ordine topologico. Qui si
   scoprono id duplicati, connessioni rotte e cicli.
2. `WorkflowEngine` esegue i nodi in quell'ordine e passa l'output di ogni nodo
   ai nodi a valle.
3. Ogni nodo è un `NodeExecutor` registrato nel `NodeRegistry`: aggiungere SSH o
   HTTP vuol dire aggiungere un tipo, non toccare il motore.
4. Durante la run il motore emette `ExecutionEvent` (avvio, righe di output,
   esito di ogni nodo): è il materiale della console.
5. Alla fine restituisce un `ExecutionReport` con l'esito nodo per nodo — la
   base dello storico esecuzioni.

Regole di esecuzione, volutamente poche:

- un nodo riceve gli output dei nodi a monte, nell'ordine delle connessioni;
- se un nodo fallisce, i nodi a valle sono `skipped`, i rami indipendenti
  proseguono, la run è `failure`;
- annullare la `Task` termina il processo in corso e chiude la run come
  `cancelled` (è ciò su cui si appoggerà il pulsante Stop).

Il passaggio dati fra script e le convenzioni (`FLOW_INPUT`, campo `text`) sono
in [docs/formato-workflow.md](docs/formato-workflow.md).

## Roadmap a blocchi

- **Blocco 1 — motore e flusso minimo** ✅
  Modello JSON del workflow, grafo validato, motore, nodi `trigger.manual` e
  `shell`, esecuzione processi con timeout e annullamento, eventi, report, CLI,
  19 test.
- **Blocco 2 — app che esegue**
  Il package agganciato al progetto Xcode, finestra con sidebar dei workflow,
  elenco dei nodi, pulsante Run e console che consuma gli `ExecutionEvent`.
  Nessun canvas: prima far girare un workflow dall'app.
- **Blocco 3 — canvas**
  Nodi trascinabili, connessioni, inspector dei parametri a destra.
  Da valutare prima di adottarla: la libreria SwiftFlow trovata su GitHub
  (licenza, stabilità, prestazioni, quanto è personalizzabile) contro un canvas
  scritto in casa.
- **Blocco 4 — persistenza**
  File `.flowops.json` come formato di verità (versionabile in git) e SwiftData
  per lo storico delle esecuzioni.
- **Blocco 5 — i nodi che servono davvero**
  SSH, HTTP, Condition, Loop, Data/trasformazione JSON.
- **Blocco 6 — esecuzione seria**
  Log in streaming riga per riga, storico, retry, Stop dall'interfaccia.
- **Blocco 7 — credenziali e trigger**
  Keychain per le credenziali, notifiche macOS, trigger schedulati
  (LaunchAgent) e webhook.
- **Blocco 8 — integrazioni**
  AI Agent (LM Studio, Ollama, Claude), Semaphore/Ansible, Docker, GitHub.
- **Blocco 9 — runner remoto** (eventuale)
  Un runner Linux per i workflow che devono girare a Mac spento, con il Mac come
  editor e centro di controllo.

## Vincoli noti

- Un workflow locale non gira a Mac spento: vale per i trigger schedulati del
  blocco 7. Il blocco 9 è la risposta, se servirà.
- Il nodo `shell` esegue script arbitrari con i permessi dell'utente. Quando
  l'app verrà distribuita o sandboxata (entitlements, notarizzazione) la cosa va
  ripensata; in sviluppo non è un problema.
