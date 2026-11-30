# Diario delle versioni

## v0.3.0 — 30 novembre 2026

Vedere cosa sta succedendo: l'output degli script mentre esce, e impostazioni
che dicono quello che fanno. Entrambe nate da una segnalazione.

- **Output dei nodi in tempo reale** ([#2](https://github.com/alesiestu/Visual-Workflow-Devops/issues/2)):
  le righe compaiono mentre lo script le stampa, invece di arrivare tutte
  insieme a nodo finito. Sulla card di ogni nodo c'è un pulsante che apre
  l'output di quel nodo solo: orario per riga, stderr in rosso, filtro "solo
  errori", esito e durata in alto, scorrimento automatico mentre arriva.
- **Impostazioni più chiare** ([#1](https://github.com/alesiestu/Visual-Workflow-Devops/issues/1)):
  cambiando il timeout compare un "Salvato" e una riga che dice il valore a
  parole ("si fermano dopo 5 minuti"), così si vede subito che la modifica è
  presa; con 0 un avviso spiega che non c'è limite e che il nodo bloccato va
  fermato a mano. Il pannello usa il layout standard di macOS (sezioni con
  titolo e spiegazione), c'è uno stepper accanto al campo e un comando per
  rimettere il valore di partenza.

## v0.2.0 — 27 novembre 2026

Le cose che servivano per usarla davvero tutti i giorni: far girare più
workflow insieme, dare agli script l'ambiente che hanno in terminale, e
ricordarsi cosa è stato eseguito.

### Esecuzione

- **Più workflow insieme**: ogni workflow ha il suo runner, quindi avviarne
  uno non blocca più gli altri; la barra laterale segna quelli in esecuzione.
- **Storico delle esecuzioni**: ogni run finita resta su disco — quando è
  partita, quanto è durata, com'è andata e quanti nodi sono riusciti. Il
  pannello in basso ha due facce, Log e Storico, con il conteggio delle
  esecuzioni e un comando per svuotarlo. Un file per workflow, le ultime 200.

### Ambiente degli script

- **Il `PATH` della shell di login** arriva ai nodi, invece di quello scarno
  che eredita un'app lanciata dal Finder. Senza, uno script che in terminale
  funziona trovava il Python di sistema e falliva. Si disattiva per singolo
  nodo con `useLoginPath: false`.
- **Impostazioni → Esecuzione**: timeout predefinito per i nodi che non ne
  impostano uno, e variabili d'ambiente valide per tutti i nodi
  (`CHIAVE=valore`, una per riga, con `$PATH` che si espande).

### Progetto

- Licenza **MIT** e guida ai contributi nel README: requisiti, installazione,
  come aprire una issue o una pull request, e come aggiungere un tipo di nodo
  senza toccare il motore.

33 test del motore.

## v0.1.0 — 27 novembre 2026

Prima release utilizzabile: si costruisce un workflow sul canvas, lo si esegue e
si guardano i log, tutto in locale.

### Motore (FlowOpsCore)

- workflow come file JSON versionabile, grafo validato (id duplicati,
  connessioni rotte, cicli) e ordinato topologicamente
- esecuzione con passaggio dati fra nodi su stdin e in `FLOW_INPUT`; un nodo
  che fallisce ferma il suo ramo e lascia correre gli altri
- nodi `trigger.manual` e `shell`: timeout con SIGTERM, annullamento che
  termina davvero il processo, shebang rispettato (lo script parte col proprio
  interprete)
- ogni nodo produce un **JSON**: quello stampato dallo script, o uno costruito
  dal motore con una voce per riga
- un nodo riprende il risultato di un altro **per tag**: `FLOW_OUT_<TAG>`, più
  `_1`, `_2`, … per le righe, `_<CAMPO>` per i campi, `_JSON` e `_COUNT`
- eventi in streaming e report dell'esecuzione nodo per nodo
- 27 test con swift-testing

### App (macOS)

- icona dell'app: due nodi collegati da una curva, come sul canvas
- canvas con nodi trascinabili, connessioni a curva, pan e zoom, inquadratura
  automatica finché non si muove la vista, e un pulsante per aggiungere uno
  script subito dopo un nodo esistente
- sidebar organizzabile in sezioni, con il comando per centrare il nodo di
  avvio del workflow
- inspector dei parametri, tag del nodo rinominabile, duplica ed elimina
  (anche dal menu col tasto destro), esecuzione del workflow dal nodo
- editor degli script vero: monospace, numeri di riga, nessuna sostituzione
  tipografica, Tab che indenta, finestra grande, e apertura nell'editor
  esterno del Mac con le modifiche che rientrano al salvataggio
- agente per scrivere gli script dal nodo (Pi, Claude Code, Codex)
- gestione dei workflow: nuovo, apri, mostra nel Finder, sposta nel cestino,
  nome modificabile
- Run e Stop, stato per nodo sulle card, console con stdout, stderr ed esito

### Da sapere

- App Sandbox disattivata: senza, gli script non potrebbero leggere i file
  dell'utente né usare la rete. Distribuzione diretta con notarizzazione, non
  Mac App Store.
- Niente ⌘Z sul canvas: ogni modifica va sul file, la rete di sicurezza è git.
- La console mostra l'output di un nodo quando il nodo finisce, non riga per
  riga mentre gira.

### Riga di comando

```bash
flowops run <workflow.json>        # esegue e stampa i log
flowops validate <workflow.json>   # grafo, tipi di nodo, ordine
flowops nodes                      # tipi disponibili
```
