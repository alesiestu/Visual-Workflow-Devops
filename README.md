# Visual Workflow Devops (FlowOps)

Workflow studio nativo per macOS, local-first, pensato per flussi tecnici:
script, server, container, API, agenti AI. Non un clone di n8n: un canvas +
un motore di esecuzione per il lavoro quotidiano di sviluppo e sistemistica.

## Stato

**v0.1.0 — prima release utilizzabile.** Si costruisce un workflow sul canvas,
lo si esegue e si guardano i log, tutto in locale. Il motore ha 27 test, l'app
si installa nella cartella Applicazioni. Cosa c'è dentro, nel dettaglio:
[CHANGELOG.md](CHANGELOG.md).

Fatti i blocchi 1, 2 e 3 della roadmap qui sotto, più l'agente che scrive gli
script e l'output strutturato di ogni nodo.

Il progetto è aperto ai contributi: come partire è scritto in
[Contribuire](#contribuire).

## Requisiti

| | |
| --- | --- |
| Sistema | macOS 27.2 o successivo |
| Xcode | 27.2 o successivo (il progetto usa il formato `project.xcproj`) |
| Swift | 6.0+ (incluso in Xcode) |

Il motore (`Packages/FlowOps`) richiede solo macOS 15+ e si compila con il solo
toolchain Swift, senza Xcode: chi vuole lavorare sul motore non ha bisogno
d'altro. Il target alto dell'app dipende dal formato di progetto di Xcode 27 e
si può abbassare se serve far girare l'app su macOS meno recenti.

## Com'è organizzato il repo

| Percorso | Cosa contiene |
| --- | --- |
| `Visual Workflow Devops.xcodeproj` | progetto Xcode dell'app (target SwiftUI macOS) |
| `Visual Workflow Devops/` | sorgenti dell'app: libreria dei workflow, runner, canvas, inspector, editor e agente |
| `Packages/FlowOps/` | package SPM con il motore, indipendente dall'interfaccia |
| `Packages/FlowOps/Sources/FlowOpsCore/` | modello, grafo, motore, nodi, esecuzione processi |
| `Packages/FlowOps/Sources/flowops-cli/` | `flowops`, runner da terminale |
| `Packages/FlowOps/Tests/` | test del motore (swift-testing) |
| `Examples/` | workflow di esempio in JSON |
| `docs/formato-workflow.md` | schema del file `.flowops.json` e convenzioni dei nodi |
| `CHANGELOG.md` | cosa c'è in ogni versione |

Il motore sta in un package separato di proposito: si compila e si testa in meno
di un secondo senza aprire Xcode. L'app lo importa con `import FlowOpsCore`; la
dipendenza locale è dichiarata nel progetto (`"packages"` +
`"package-product-members"`) ed è stata aggiunta con
`xcrun xcodeproj pkg add-local`, il CLI di Xcode 27 per il formato `project.xcproj`.

## Installare

```bash
git clone https://github.com/alesiestu/Visual-Workflow-Devops.git
```

Si apre il progetto in Xcode e si preme Run, oppure da terminale:

```bash
xcodebuild -project "Visual Workflow Devops.xcodeproj" -scheme "Visual Workflow Devops" -configuration Debug build
```

Per installarla nella cartella Applicazioni, una build Release e una copia:

```bash
xcodebuild -project "Visual Workflow Devops.xcodeproj" -scheme "Visual Workflow Devops" -configuration Release -derivedDataPath build/release build
```

```bash
ditto "build/release/Build/Products/Release/Visual Workflow Devops.app" "/Applications/Visual Workflow Devops.app"
```

L'app è firmata con il certificato di sviluppo: parte sul Mac che l'ha
compilata. Per darla ad altri servirebbero un Developer ID e la
notarizzazione.

Cosa fa oggi:

- **sidebar** con i workflow trovati in
  `~/Library/Application Support/FlowOps/Workflows`, raggruppabili in sezioni:
  `Nuovo` ne crea uno, `Apri…` carica un `.flowops.json` da qualsiasi cartella,
  il menu col tasto destro lo mostra nel Finder o lo sposta nel cestino. Il
  nome del workflow si modifica sopra il canvas;
- **canvas**: nodi trascinabili, connessioni a curva, pan trascinando lo sfondo,
  zoom con pinch o dai pulsanti, `Inquadra tutti i nodi` e `Centra avvio`.
  Doppio click sullo sfondo per un nuovo script, il pulsante su una card per
  aggiungerne uno subito dopo, trascinamento dalla pallina d'uscita di un nodo
  all'altro per collegarli (i collegamenti che creerebbero un ciclo vengono
  rifiutati), click su una connessione per selezionarla, menu col tasto destro
  su un nodo per duplicarlo o eliminarlo;
- **inspector**: nome e parametri del nodo selezionato — per lo `shell`: script,
  interprete, cartella di lavoro, timeout, input su stdin, tolleranza dell'exit
  code — più Duplica ed Elimina. Eliminare un nodo rimuove anche le sue
  connessioni. Il **tag** del nodo (il suo id) si rinomina da qui e le
  connessioni lo seguono;
- **editor degli script**: non un campo per comandi ma un editor di codice
  (`NSTextView`) — monospace, numeri di riga, nessuna sostituzione tipografica
  (le virgolette restano dritte, altrimenti lo script non parte), Tab che
  indenta, annulla e barra di ricerca. Il pannello laterale gli lascia tutto lo
  spazio che avanza, e un pulsante lo apre in una finestra grande. Un menu
  propone gli interpreti usati più spesso, e se lo script comincia con uno
  shebang la prima riga comanda: il campo interprete sparisce;
- **modifica in un editor esterno**: il pulsante con la freccia apre lo script
  nell'editor del Mac (VS Code, BBEdit, Xcode…; la freccia accanto fa scegliere
  l'app). Lo script va in un file temporaneo con un nome leggibile e
  l'estensione giusta per il suo interprete, e **ogni salvataggio rientra nel
  nodo** entro un secondo. Chiudendo la sessione il file temporaneo sparisce.
  Terminali e browser non compaiono nell'elenco: aprire uno script con un
  terminale lo eseguirebbe invece di aprirlo;
- **agente che scrive lo script**: dal nodo si chiede a Pi, Claude Code o Codex
  di scrivere o correggere lo script, con la conversazione accanto all'editor;
  quale agente e quale modello si scelgono in Impostazioni;
- **ambiente degli script**: i nodi ricevono il `PATH` della shell di login, non
  quello scarno di un'app lanciata dal Finder — altrimenti `python3` sarebbe
  quello di sistema e `brew` o `conda` non esisterebbero. In
  **Impostazioni → Esecuzione** si dichiarano le variabili che valgono per
  tutti i nodi (`CHIAVE=valore`, una per riga, con `$PATH` che si espande) e il
  timeout predefinito per i nodi che non ne impostano uno proprio;
- **stato della run sul canvas**: ogni card mostra se il nodo sta girando, è
  andato bene, è fallito, è stato saltato o annullato;
- **output strutturato**: dopo una run l'inspector mostra il JSON del nodo —
  quello stampato dallo script, o quello costruito dal motore con una voce per
  riga — e accanto a ogni voce la variabile (`$FLOW_OUT_TAG_2`,
  `$FLOW_OUT_TAG_USO`) da copiare e usare nel nodo successivo;
- **Run** (⌘R) e **Stop**: Stop interrompe la run, termina il processo figlio e
  chiude comunque il report, marcando i nodi come annullati. Più workflow
  possono girare insieme — ognuno ha il suo runner, i suoi log e il suo stato,
  e la barra laterale segna quelli in esecuzione;
- **console** con le righe di stdout e stderr, l'esito di ogni nodo e quello
  della run, **mentre lo script gira**: le righe compaiono appena vengono
  stampate, non alla fine del nodo;
- **output di un nodo solo**: il pulsante sulla card apre una finestra con
  quello che ha stampato quel nodo — orario per riga, stderr in rosso, filtro
  "solo errori", esito e durata in alto, e il testo che scorre da sé mentre
  l'esecuzione va avanti;
- **storico delle esecuzioni**: il pannello in basso ha due facce, Log e
  Storico. Lo storico tiene le ultime 200 run di ogni workflow — quando sono
  partite, quanto sono durate, com'è andata e quanti nodi sono riusciti — in un
  file sotto `~/Library/Application Support/FlowOps/History`.

Ogni modifica finisce nel file `.flowops.json`: spostare un nodo lo salva al
rilascio, scrivere nell'inspector poco dopo l'ultimo tasto premuto. Il file resta
la verità, leggibile e versionabile.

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

- un nodo riceve gli output dei nodi a monte, nell'ordine delle connessioni, e
  può riprendere per nome il risultato di qualsiasi nodo eseguito prima di lui;
- se un nodo fallisce, i nodi a valle sono `skipped`, i rami indipendenti
  proseguono, la run è `failure`;
- fermare la run (il pulsante Stop) termina il processo in corso e chiude
  comunque il report, con i nodi marcati `cancelled`.

Il passaggio dati fra script — `FLOW_INPUT`, il campo `text`, il JSON di ogni
nodo e le variabili `FLOW_OUT_<TAG>_…` con cui si riprende una riga o un campo
del nodo precedente — è in [docs/formato-workflow.md](docs/formato-workflow.md).

## Roadmap a blocchi

- **Blocco 1 — motore e flusso minimo** ✅
  Modello JSON del workflow, grafo validato, motore, nodi `trigger.manual` e
  `shell`, esecuzione processi con timeout e annullamento, eventi, report, CLI.
- **Blocco 2 — app che esegue** ✅
  Package agganciato al progetto Xcode, sidebar dei workflow e libreria nodi,
  elenco dei nodi con stato, Run/Stop e console che consuma gli
  `ExecutionEvent` tramite `WorkflowEngine.start(…)`.
- **Blocco 3 — canvas** ✅
  Nodi trascinabili, connessioni, inspector dei parametri, aggiunta ed
  eliminazione, stato della run sulle card.

  *Perché un canvas scritto in casa.* Le librerie candidate sono state
  guardate prima di scrivere: `hlung/SwiftFlow` è una libreria di flowchart e
  il suo README dice che su macOS non funziona; `1amageek/swift-flow` è vicino
  per idea ma molto giovane; `AudioKit/Flow` (MIT) è il più maturo, ma disegna
  i nodi con il suo `Patch` ed è pensato per il patching audio, quindi card con
  icona, badge del tipo e stato della run andrebbero reinventate contro il suo
  modello; `schwa/SwiftNodeEditor` (BSD-3) è materiale d'esempio.
  Quello che serve qui — posizionare view, trascinarle, disegnare curve,
  pan e zoom — sta in poche centinaia di righe di SwiftUI, e tenerlo in casa
  evita di piegare il nostro modello a quello di una libreria sul pezzo
  centrale dell'app. Se un giorno servisse reggere centinaia di nodi,
  `AudioKit/Flow` è il piano B.
- **Blocco 4 — persistenza** ✅
  I file `.flowops.json` sono il formato di verità e l'editor ci scrive a ogni
  modifica; lo storico delle esecuzioni sta accanto, un file JSON per workflow.
  Niente SwiftData: per qualche centinaio di righe per workflow un file basta,
  si legge a occhio e si cancella a mano.
- **Blocco 5 — i nodi che servono davvero**
  SSH, HTTP, Condition, Loop, Data/trasformazione JSON.
- **Blocco 6 — esecuzione seria** (a metà)
  Log in streaming riga per riga ✅, storico ✅, Stop dall'interfaccia ✅.
  Manca il retry di un nodo fallito.
- **Blocco 7 — credenziali e trigger**
  Keychain per le credenziali, notifiche macOS, trigger schedulati
  (LaunchAgent) e webhook.
- **Blocco 8 — integrazioni** (a metà)
  L'agente che scrive gli script c'è già (Pi, Claude Code, Codex, con modelli
  locali via LM Studio). Mancano il nodo AI Agent dentro il workflow e le
  integrazioni Semaphore/Ansible, Docker, GitHub.
### Fuori ambito

**Un runner remoto non è in programma.** Far girare i workflow su un server
porterebbe dentro deploy, pianificazione lato server e raccolta dei risultati
da remoto: un'altra cosa rispetto a un editor che esegue i tuoi script sul tuo
Mac. FlowOps resta local-first. Il ragionamento per esteso, per chi volesse
tornarci, è nella
[issue #3](https://github.com/alesiestu/Visual-Workflow-Devops/issues/3).

## Contribuire

Le proposte sono benvenute: il progetto nasce per uso personale ma è pensato
per crescere a blocchi, e la roadmap qui sopra dice dove manca roba.

**Segnalare un problema o proporre un'idea.** Apri una
[issue](https://github.com/alesiestu/Visual-Workflow-Devops/issues). Per un
malfunzionamento aiuta avere: cosa stavi facendo, cosa ti aspettavi, cosa è
successo, la versione di macOS, e — se riguarda l'esecuzione — il workflow
`.flowops.json` che lo riproduce (togli prima dati e credenziali dagli script).

**Proporre una modifica.**

1. fai un fork e un branch con un nome parlante (`nodo-ssh`, `fix-timeout`);
2. prima di scrivere codice, se la modifica è grossa apri una issue: evita di
   lavorare su qualcosa che sta già facendo qualcun altro;
3. i test del motore devono restare verdi, e le modifiche al motore arrivano
   con i loro test:

   ```bash
   swift test --package-path Packages/FlowOps
   ```

4. apri una pull request verso `main` spiegando **perché**, non solo cosa: il
   come si legge dal diff.

**Aggiungere un tipo di nodo** è la strada più semplice per contribuire, perché
non tocca il motore:

1. scrivi un tipo che rispetta `NodeExecutor` in
   `Packages/FlowOps/Sources/FlowOpsCore/Nodes/`, con il suo `typeIdentifier`,
   nome e icona;
2. registralo in `NodeRegistry.standard`;
3. aggiungi i test e due righe in `docs/formato-workflow.md` con i parametri
   che accetta e l'output che produce.

**Stile.** Il codice è commentato in italiano e i commenti spiegano il perché,
non il cosa; i nomi pubblici seguono le convenzioni Swift. Niente dipendenze
esterne senza una ragione discussa in una issue: oggi il motore non ne ha
nessuna, ed è un pregio da difendere.

## Vincoli noti

- Un workflow non gira a Mac spento: vale per i trigger schedulati del blocco 7.
  È il prezzo di restare local-first, e si paga volentieri.
- L'app chiede **macOS 27.2**, molto recente: è il target con cui è nata, non
  una scelta ragionata. Abbassarlo è un contributo utile — serve verificare le
  API usate nelle viste (`onGeometryChange`, `MagnifyGesture`, i materiali di
  sfondo) e sostituire quelle troppo nuove.
- Non c'è una build pronta da scaricare: l'app va compilata. Per distribuirla
  firmata e notarizzata servirebbe un account Apple Developer a pagamento.
- **App Sandbox disattivata** (`ENABLE_APP_SANDBOX = NO` sul target app).
  Con la sandbox attiva gli script partono ma ereditano la sandbox dell'app:
  niente accesso a `~/`, niente rete, quindi niente SSH, HTTP, Docker o audit
  Proxmox. Hardened runtime resta attivo. Conseguenza: distribuzione diretta con
  notarizzazione, non Mac App Store.
- Il nodo `shell` esegue script arbitrari con i permessi dell'utente: un
  workflow aperto da fuori va letto prima di premere Run, esattamente come uno
  script scaricato.
- Sul canvas non c'è ancora l'annulla (⌘Z): ogni modifica va subito sul file.
  La rete di sicurezza, per ora, è git. Dentro l'editor degli script ⌘Z
  funziona.
- Mentre uno script è aperto in un editor esterno si può modificarlo anche
  nell'app: le due copie restano allineate, ma l'ultimo salvataggio vince.

## Licenza

[MIT](LICENSE). Puoi usarlo, modificarlo e ridistribuirlo, anche in progetti
commerciali, tenendo l'avviso di copyright.
