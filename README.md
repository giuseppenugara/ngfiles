<p align="center">
  <img src="risorse/icona.png" alt="Icona di Ngfiles" width="120">
</p>

<h1 align="center">Ngfiles</h1>

<p align="center">
  Gestione file a due pannelli per Mac, ispirata ai commander classici.<br>
  Leggera, a elenco, tutta da tastiera, con il "taglia" che nel Finder manca.
</p>

<p align="center">
  <img src="risorse/schermata.jpg" alt="Ngfiles con due pannelli affiancati" width="760">
</p>

---

## Perché

Nel Finder non si può tagliare un file e incollarlo altrove, e spostare cose fra due cartelle vuol dire
aprire due finestre e trascinare. Ngfiles mette due cartelle una accanto all'altra, in un semplice elenco:
si sceglie, si copia o si sposta nell'altro pannello, fatto.

## Funzionalità

- **Due pannelli** affiancati, ciascuno con la sua cartella; Tab passa dall'uno all'altro
- **Taglia, copia, incolla** (⌘X ⌘C ⌘V), anche insieme al Finder: quello che copi lì lo incolli qui e viceversa
- **Copia o sposta nell'altro pannello** con un tasto, oppure trascinando (con conferma, ⌥ per copiare)
- **Tasto destro** con il menu del Mac: apri, **apri con** (scegli l'app, per esempio un editor di tag per gli mp3),
  rinomina, informazioni, mostra nel Finder, copia percorso, taglia/copia/incolla, Cestino
- **Rinomina in gruppo**: più file con lo stesso nome e un numero progressivo (Album 01, Album 02…), con anteprima
- **Informazioni** (⌘I): tipo, dimensione anche delle cartelle, posizione, date, app che lo apre
- **Rinomina, nuova cartella, Cestino**, eliminazione definitiva solo su richiesta e con conferma in rosso
- **Annulla (⌘Z)** le ultime 30 operazioni: spostamenti, copie, rinomine, nuove cartelle e Cestino
- **Nomi già presenti**: chiede se sostituire (il vecchio va nel Cestino), mantenere entrambi o saltare
- **Estensioni sempre visibili**, date di creazione e di modifica a scelta
- **Dimensione delle cartelle**, calcolata in sottofondo
- **Luoghi** a portata di mano: Inizio, Scrivania, Documenti, iCloud Drive, Google Drive, dischi esterni
- **Leggera**: app nativa Swift, meno di 1 MB, nessuna libreria esterna, funziona senza internet

## Scorciatoie

| Tasti | Cosa fanno |
|---|---|
| ↑ ↓ PgSu PgGiù Home Fine | muovono il cursore |
| ⇥ Tab | passa all'altro pannello |
| ↩ Invio, ⌘↓, doppio clic | apre la cartella o il file |
| ⌫, ⌘↑ | cartella superiore |
| Spazio | seleziona e passa al successivo |
| ⇧↑ ⇧↓, ⇧clic, ⌘clic | selezionano più elementi |
| ⌘A | seleziona tutto |
| ⌘X ⌘C ⌘V | taglia, copia, incolla |
| ⌥⌘V | incolla spostando |
| ⌘Z | annulla l'ultima operazione (anche più volte) |
| ⇧⌘C / ⇧⌘X | copia / sposta nell'altro pannello (anche F5 / F6) |
| ⇧↩ | rinomina (anche F2); con più file segnati, nome + numero progressivo |
| ⌘I | informazioni: posizione, dimensione, date |
| ⌥⌘C | copia il percorso |
| tasto destro | menu con apri con, rinomina, informazioni, Cestino… |
| ⇧⌘N | nuova cartella (anche F7) |
| ⌘⌫ | sposta nel Cestino (anche F8) |
| ⌥⌘⌫ | elimina definitivamente (anche ⇧F8) |
| ⇧⌘G | vai a un percorso |
| ⌘R | aggiorna |
| ⇧⌘. | mostra o nasconde i file nascosti |
| ⌘U | scambia i pannelli |
| ⌘= (⇧⌘0 su tastiera italiana) | l'altro pannello va nella stessa cartella |
| ⌘→ ⌘← | il pannello di destra / sinistra va nella cartella dell'altro |
| lettere | salta al nome che comincia così |

Il pulsante **?** in alto le mostra tutte. Sulle tastiere Mac i tasti F si premono insieme a fn.

## Installare

Scarica `Ngfiles.dmg` dalla pagina [Releases](../../releases), aprilo e trascina Ngfiles in Applicazioni.
Funziona su Mac Apple Silicon e Intel con macOS 13 o successivo.

L'app è firmata in proprio, senza account sviluppatore Apple, quindi la prima volta macOS la blocca:
clic destro sull'app › **Apri** › **Apri**, oppure Impostazioni di Sistema › Privacy e sicurezza › **Apri comunque**.

Alla prima apertura di Scrivania, Documenti, Download o dischi esterni macOS chiede il permesso.
Per vedere tutto senza domande: Impostazioni di Sistema › Privacy e sicurezza › Accesso completo al disco › aggiungi Ngfiles.

## Costruire dai sorgenti

Serve Xcode o i Command Line Tools (`xcode-select --install`).

```bash
./crea-app.sh
```

Crea `Ngfiles.app` (universale Apple Silicon + Intel) e `Ngfiles.dmg`.

| File | Cosa fa |
|---|---|
| `mac/main.swift` | app nativa: finestra, menu e tutte le operazioni sui file |
| `static/index.html` | interfaccia (HTML, CSS e JavaScript in un solo file), parla con Swift tramite WebKit |
| `static/font-dm.css` | caratteri DM Sans e DM Mono incorporati |
| `risorse/icona.svg` | icona dell'app |
| `crea-app.sh` | costruisce l'app e il dmg |

Aprendo `static/index.html` nel browser si vede l'interfaccia con file finti, comodo per provare la grafica.
Il motore si prova anche da terminale:

```bash
Ngfiles.app/Contents/MacOS/Ngfiles --prova '{"op":"elenco","path":"~"}'
```

## Licenza

Codice con licenza [MIT](LICENSE).
I caratteri [DM Sans](https://github.com/googlefonts/dm-fonts) e [DM Mono](https://github.com/googlefonts/dm-mono)
sono distribuiti con la [SIL Open Font License 1.1](static/OFL.txt).
