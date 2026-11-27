# Formato del file workflow

Un workflow è un singolo file JSON (`*.flowops.json`), pensato per stare in git e
restare leggibile a mano.

L'app cerca i workflow in `~/Library/Application Support/FlowOps/Workflows` e,
con `Apri…`, ne carica uno da qualsiasi cartella. La CLI `flowops` prende il
percorso del file.

```json
{
  "schemaVersion": 1,
  "name": "Catena semplice",
  "nodes": [
    {
      "id": "trigger",
      "type": "trigger.manual",
      "name": "Avvio manuale",
      "position": { "x": 140, "y": 145 },
      "parameters": { "payload": "21" }
    },
    {
      "id": "raddoppia",
      "type": "shell",
      "name": "Raddoppia",
      "position": { "x": 300, "y": 145 },
      "parameters": { "script": "awk '{ print $1 * 2 }'" }
    }
  ],
  "connections": [
    { "from": "trigger", "to": "raddoppia" }
  ]
}
```

## Campi

| Campo | Obbligatorio | Note |
| --- | --- | --- |
| `schemaVersion` | no | default `1`, serve alle migrazioni future |
| `id` del workflow | no | UUID, generato se assente |
| `name` | no | default `Senza nome` |
| `nodes[].id` | **sì** | stringa stabile, usata da connessioni e log |
| `nodes[].type` | **sì** | deve esistere nel `NodeRegistry` |
| `nodes[].name` | no | default: l'id del nodo |
| `nodes[].position` | no | solo per il canvas, il motore la ignora; se manca, l'editor la calcola dal grafo (una colonna per livello) e la salva |
| `nodes[].parameters` | no | dipende dal tipo di nodo |
| `connections[].from` / `.to` | **sì** | id di nodi esistenti |
| `connections[].fromPort` | no | porta d'uscita; servirà ai nodi con più rami (Condition) |

L'ordine di esecuzione **non** è l'ordine dei nodi nel file: lo decidono le
connessioni (ordinamento topologico). A pari merito vince l'ordine di
dichiarazione.

## Passaggio dati fra nodi

L'output di un nodo è un valore JSON. Il nodo a valle lo riceve così:

- su **stdin**, se il nodo lo supporta ed è attivo (per `shell`:
  `passInputAsStdin`, default `true`);
- nella variabile d'ambiente **`FLOW_INPUT`**, sempre.

Convenzione del progetto: se l'output è un oggetto con il campo **`text`**,
quello è la forma "da pipe" che il nodo successivo riceve. Altrimenti si usa il
valore nudo (gli scalari diventano il loro testo, array e oggetti diventano JSON
compatto).

Variabili d'ambiente passate a ogni nodo `shell`:

| Variabile | Contenuto |
| --- | --- |
| `FLOW_INPUT` | input dal nodo a monte |
| `FLOW_NODE_ID` | id del nodo in esecuzione |
| `FLOW_RUN_ID` | UUID della run |
| `FLOW_WORKFLOW` | nome del workflow |

Se un nodo ha più nodi a monte, riceve tutti i loro output in
`NodeInput.values`, nell'ordine in cui le connessioni sono dichiarate; `stdin` e
`FLOW_INPUT` contengono il primo.

## Nodi disponibili

### `trigger.manual`

Punto d'ingresso. Restituisce il payload scritto nei parametri, così la catena
può partire con un valore.

| Parametro | Tipo | Default | Note |
| --- | --- | --- | --- |
| `payload` | qualsiasi JSON | `null` | diventa `text` per il nodo a valle |

### `shell`

Esegue uno script locale con `<shell> -c <script>`.

Se lo script comincia con uno **shebang** (`#!/bin/bash`, `#!/usr/bin/env python3`,
…), viene invece scritto in un file temporaneo eseguibile e lanciato
direttamente: comanda l'interprete dichiarato nella prima riga, e il parametro
`shell` viene ignorato. Il file temporaneo vive quanto il nodo.

| Parametro | Tipo | Default | Note |
| --- | --- | --- | --- |
| `script` | stringa | — | **obbligatorio** |
| `shell` | stringa | `/bin/zsh` | qualsiasi interprete che accetti `-c` |
| `workingDirectory` | stringa | cartella del file workflow | |
| `environment` | oggetto stringa→stringa | `{}` | variabili aggiuntive |
| `passInputAsStdin` | bool | `true` | |
| `timeoutSeconds` | numero | quello delle impostazioni (60) | `0` disattiva il timeout |
| `allowNonZeroExit` | bool | `false` | se `true`, exit code ≠ 0 non fa fallire il nodo |
| `useLoginPath` | bool | `true` | usa il `PATH` della shell di login invece di quello scarno di un'app |

## L'ambiente in cui gira uno script

Un'app lanciata dal Finder non eredita l'ambiente del terminale: `python3`
diventerebbe quello di sistema e `brew`, `conda` o `~/.local/bin`
sparirebbero. Per questo l'ambiente di ogni nodo si costruisce a strati, dal
più generale al più specifico — l'ultimo che parla vince:

1. l'ambiente del processo dell'app;
2. il **`PATH` della shell di login**, letto una volta sola chiedendolo a
   `$SHELL -lic` (si disattiva con `useLoginPath: false`);
3. le **variabili delle impostazioni** (Impostazioni → Esecuzione), che
   possono riprendere quelle di sistema: `PATH=/mio/bin:$PATH`;
4. gli output degli altri nodi (`FLOW_OUT_…`) e le variabili del nodo
   corrente (`FLOW_INPUT`, `FLOW_NODE_ID`, …);
5. il parametro `environment` del nodo.

Output:

```json
{
  "text": "stdout senza spazi ai bordi",
  "stdout": "stdout completo",
  "stderr": "stderr completo",
  "exitCode": 0,
  "json": ["prima riga", "seconda riga"],
  "jsonSource": "righe"
}
```

Il campo `json` c'è sempre: se lo script stampa un JSON (oggetto o array) quello
diventa il risultato strutturato e `jsonSource` vale `script`; altrimenti il
motore costruisce un array con le righe dell'output e `jsonSource` vale `righe`.
Un valore solo (`42`, `ciao`) resta una riga, non diventa JSON.

## Riprendere l'output di un altro nodo

Ogni nodo è identificato dal suo **tag** (l'`id`), e il suo risultato arriva a
tutti i nodi eseguiti dopo di lui — anche a quelli non collegati — in variabili
d'ambiente:

| Variabile | Contenuto |
| --- | --- |
| `FLOW_OUT_<TAG>` | il testo dell'output |
| `FLOW_OUT_<TAG>_JSON` | il JSON compatto, per `jq` o python |
| `FLOW_OUT_<TAG>_COUNT` | quante righe (o quanti campi) |
| `FLOW_OUT_<TAG>_1`, `_2`, … | le righe, contate **da 1** |
| `FLOW_OUT_<TAG>_<CAMPO>` | i campi, se il JSON è un oggetto |

Il tag diventa maiuscolo e i caratteri non alfanumerici diventano `_`:
`uso-disco` → `FLOW_OUT_USO_DISCO`.

```bash
# il nodo "elenco" ha stampato tre righe
printf 'ho scelto: %s (su %s)' "$FLOW_OUT_ELENCO_2" "$FLOW_OUT_ELENCO_COUNT"

# il nodo "disco" ha stampato {"uso": 42, "punto": "/"}
printf '%s al %s%%' "$FLOW_OUT_DISCO_PUNTO" "$FLOW_OUT_DISCO_USO"
```

Le variabili per voce si fermano alle prime 100, per non riempire l'ambiente
dei processi figli con output lunghissimi; `_JSON` resta completo.

Un exit code diverso da zero fa fallire il nodo (a meno di `allowNonZeroExit`) e
i nodi a valle vengono saltati. Superato il timeout il processo riceve `SIGTERM`
e il nodo fallisce.

## Note sui numeri

JSON ha un solo tipo numerico: un valore come `5.0` si rilegge come intero `5`.
I parametri tipizzati accettano entrambe le forme, quindi `"timeoutSeconds": 5` e
`"timeoutSeconds": 5.0` sono equivalenti.
