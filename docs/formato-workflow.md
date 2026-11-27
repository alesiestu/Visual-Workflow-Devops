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
| `timeoutSeconds` | numero | `60` | `0` disattiva il timeout |
| `allowNonZeroExit` | bool | `false` | se `true`, exit code ≠ 0 non fa fallire il nodo |

Output:

```json
{
  "text": "stdout senza spazi ai bordi",
  "stdout": "stdout completo",
  "stderr": "stderr completo",
  "exitCode": 0
}
```

Un exit code diverso da zero fa fallire il nodo (a meno di `allowNonZeroExit`) e
i nodi a valle vengono saltati. Superato il timeout il processo riceve `SIGTERM`
e il nodo fallisce.

## Note sui numeri

JSON ha un solo tipo numerico: un valore come `5.0` si rilegge come intero `5`.
I parametri tipizzati accettano entrambe le forme, quindi `"timeoutSeconds": 5` e
`"timeoutSeconds": 5.0` sono equivalenti.
