# Visual Workflow Devops (FlowOps)

Workflow studio nativo per macOS, local-first, pensato per flussi tecnici:
script, server, container, API, agenti AI. Non un clone di n8n: un canvas +
un motore di esecuzione per il lavoro quotidiano di sviluppo e sistemistica.

## Stato

**Blocchi 1 e 2 completati**: il motore di esecuzione esiste, è testato e si
guida da riga di comando; l'app macOS mostra i workflow, li esegue con Run, li
interrompe con Stop e mostra i log nella console. Il canvas non c'è ancora: i
nodi si vedono in elenco, nell'ordine di esecuzione.

## Com'è organizzato il repo

| Percorso | Cosa contiene |
| --- | --- |
| `Visual Workflow Devops.xcodeproj` | progetto Xcode dell'app (target SwiftUI macOS) |
| `Visual Workflow Devops/` | sorgenti dell'app: libreria, runner e viste |
| `Packages/FlowOps/` | package SPM con il motore, indipendente dall'interfaccia |
| `Packages/FlowOps/Sources/FlowOpsCore/` | modello, grafo, motore, nodi, esecuzione processi |
| `Packages/FlowOps/Sources/flowops-cli/` | `flowops`, runner da terminale |
| `Packages/FlowOps/Tests/` | test del motore (swift-testing) |
| `Examples/` | workflow di esempio in JSON |
| `docs/formato-workflow.md` | schema del file `.flowops.json` e convenzioni dei nodi |

Il motore sta in un package separato di proposito: si compila e si testa in meno
di un secondo senza aprire Xcode. L'app lo importa con `import FlowOpsCore`; la
dipendenza locale è dichiarata nel progetto (`"packages"` +
`"package-product-members"`) ed è stata aggiunta con
`xcrun xcodeproj pkg add-local`, il CLI di Xcode 27 per il formato `project.xcproj`.

## L'app

Si apre il progetto in Xcode e si preme Run, oppure da terminale:

```bash
xcodebuild -project "Visual Workflow Devops.xcodeproj" -scheme "Visual Workflow Devops" -configuration Debug build
```

Cosa fa oggi:

- **sidebar** con i workflow trovati in
  `~/Library/Application Support/FlowOps/Workflows` e la libreria dei nodi
  disponibili; `Apri…` carica un `.flowops.json` da qualsiasi cartella;
- **elenco dei nodi** nell'ordine di esecuzione, con stato per nodo (in corso,
  ok, fallito, saltato, annullato) e durata;
- **Run** (⌘R) e **Stop**: Stop interrompe la run, termina il processo figlio e
  chiude comunque il report, marcando i nodi come annullati;
- **console** con le righe di stdout e stderr, l'esito di ogni nodo e quello
  della run.

Al primo avvio, se la cartella è vuota, l'app ci scrive un workflow di partenza
("Primo flusso") che fa passare il risultato di uno script a un altro.

## Provare il motore da terminale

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
- **Blocco 2 — app che esegue** ✅
  Package agganciato al progetto Xcode, sidebar dei workflow e libreria nodi,
  elenco dei nodi con stato, Run/Stop e console che consuma gli
  `ExecutionEvent` tramite `WorkflowEngine.start(…)`.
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
- **App Sandbox disattivata** (`ENABLE_APP_SANDBOX = NO` sul target app).
  Con la sandbox attiva gli script partono ma ereditano la sandbox dell'app:
  niente accesso a `~/`, niente rete, quindi niente SSH, HTTP, Docker o audit
  Proxmox. Hardened runtime resta attivo. Conseguenza: distribuzione diretta con
  notarizzazione, non Mac App Store.
- Il nodo `shell` esegue script arbitrari con i permessi dell'utente: un
  workflow aperto da fuori va letto prima di premere Run, esattamente come uno
  script scaricato.
- La console mostra l'output di un nodo quando il nodo finisce, non riga per
  riga mentre gira: lo streaming in tempo reale è il blocco 6.
