# Diario delle versioni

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
