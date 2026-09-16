# Spot: lavoro rimandato dopo `feat/spot-proposte-utente`

Data: 2026-09-16
Branch di origine: `feat/spot-proposte-utente` (28 commit)
Spec: `docs/superpowers/specs/2026-09-15-spot-proposte-utente-design.md`

Quello che segue è stato trovato durante il lavoro, giudicato non bloccante e
deliberatamente rimandato. Non è una lista di idee: ogni voce è un difetto
verificato, con la prova che lo dimostra.

## 1. Il classificatore `kind` guarda i nomi, non i tag — e i tag ce li ha già in mano

**Perché conta:** oggi la ricerca italiana restituisce negozi. `spots_search('wave')`
torna *Wave*, `shop=sports` a Spalato. `spots_search('morgan')` torna *Morgan*,
`shop=sports` sul Lario.

**Il difetto:** `tool/src/overpass_parser.dart` decide `kind='school'` dal solo
**nome**, con una lista di parole. Ma la risposta Overpass contiene già il tag
commerciale, e il parser lo legge e lo butta: usa `tags` solo per `name`, `sport` e
`addr:country`.

**Misura:** in Italia gli elementi OSM con nome sono 32, e **26 portano un tag
commerciale inequivocabile** — `leisure=sports_centre` ×12, `shop=sports` ×6,
`club=sport` ×4, più `amenity=surf_school` e `amenity=boat_rental`. L'euristica sul
nome ne prende 11. Nel DB, fra le righe OSM `kind='spot'` del bbox italiano, sono
negozi o club per tag loro: *Wipeout, Morgan, Mission, Impact, Minoia Board Co.,
BeeKite, Kite Life, Kitelife, Sportaction, Kite Sardegna, Kitesurf Ogliastra, Surf
Relax, FreeSpirits, Antica Boschettona ASD, Basty Surf*.

**Rimedio:** classificare prima sui tag (`shop`, `office`, `club`, `craft`,
`amenity in (school, surf_school, driving_school, boat_rental)`,
`leisure=sports_centre`), tenendo i marker sul nome come ripiego. Stimato ~26/32
invece di 11, senza introdurre falsi positivi.

**Attenzione:** da `kind` dipendono ormai il ranking della ricerca, l'arricchimento
automatico delle sessioni, i candidati anti-duplicato e il raggio "vicini". È il
valore meno verificato dell'intero cambiamento: nessun test lo confronta con un
campione realistico, e le fixture sono casi costruiti a mano che l'euristica è stata
scritta per superare.

## 2. Il predicato geografico del backfill ha straripamenti e buchi

**Da fare prima del prossimo import OSM**, che è il solo innesco.

`public.spots_looks_italian()` — verificato chiamandola dal vivo:

| Coordinate | Risultato | Verità |
|---|---|---|
| Savudrija (HR), spot kite noto | `t` | **sbagliato** |
| Walensee (CH), spot kite noto | `t` | **sbagliato** |
| Costa slovena (Koper, Portorož) | `t` | **sbagliato** |
| Istria occidentale (Umag → Pola) | `t` | **sbagliato** |
| Grigioni, Bassa Engadina, Tirolo | `t` | **sbagliato** |
| Napoli, Salerno, Cilento | `f` | **sbagliato** |
| Genova, Sanremo | `f` | **sbagliato** |
| Lago Maggiore, Lago di Varese | `f` | **sbagliato** |
| Sponda sud del Garda (lat < 45.5) | `f` | **sbagliato** |
| Eolie, Lampedusa | `f` | **sbagliato** |

Nessuna riga cade oggi in quelle zone, quindi il DB è corretto adesso. Ma il backfill
è documentato per girare dopo **ogni** import, e l'import pesca già Spalato, Lubiana,
Zurigo e il Balaton.

Il commento della migration afferma che la Slovenia è esclusa perché `lon > 14.5`:
è geograficamente falso, la costa slovena sta a lon 13.5–13.8.

**Rimedio:** stringere `44.4–45.8 / 12.0–13.9` (lon massima ~13.45 sotto lat 45.5),
`45.5–47.2 / 9.0–9.4` (lat massima ~46.35) e `45.5–47.2 / 10.0–11.0` (lat massima
~46.9); aggiungere i riquadri mancanti per Liguria, Campania, laghi lombardi, sponda
sud del Garda e isole minori; correggere il commento sulla Slovenia.

## 3. `spots_preserve_country_trg` impedisce in silenzio di azzerare `country`

Un `update public.spots set country = null` **non fallisce**: semplicemente non fa
nulla. Il trigger esiste per una ragione giusta — l'import con `merge-duplicates`
riscriveva `country` dal tag OSM, quasi sempre nullo, cancellando il backfill a ogni
esecuzione — ma la conseguenza va saputa.

Se una riga finisse marcata `IT` per errore (vedi punto 2), l'unica via per correggerla
è scrivere un altro valore o disabilitare il trigger. Da documentare in `DEPLOY.md`.

## 4. `DEPLOY.md` torna fuori sincrono, e niente se ne accorge

La sezione sul codice d'errore `42501` dice che copre **due** violazioni. Dopo
l'indurimento della policy sono **sei**: limite di 5 proposte, parola non consentita,
nome grezzo oltre 60 caratteri, `country` oltre 2, `attribution` oltre 200,
`proposed_at` nullo. E rimanda, per il `WITH CHECK` della policy, a
`20260917091000_spots_rls_search.sql`, dove la policy **non è più** definita: è stata
ridefinita da una migration successiva. Chi apre quel file per debuggare un 42501 legge
una policy che non è più quella viva.

È la seconda volta che succede nello stesso documento. La causa è strutturale:
**nessun test valida i riferimenti a file e a funzioni dentro `DEPLOY.md`**, ed è
esattamente il motivo per cui l'errore precedente era passato.

**Rimedio:** un guardiano in `test/docs/` che estragga dai documenti i percorsi di file
e i nomi di funzione citati e verifichi che esistano. Il repo ha già test di questa
famiglia.

## 5. Ricerca per regione

`spots_search` confronta solo `name_norm`. Quindi `sicilia` dà zero risultati benché
`admin_area` sia popolata su tutte e 89 le righe curate, e `comacchio` dà zero perché
gli spot lì si chiamano *Porto Garibaldi* e *Lido di Spina*.

La spec non ha mai promesso la ricerca per regione, quindi **non è un difetto** — ma
quelle query erano fra le 18 che l'indagine iniziale contava come fallimenti, quindi
il punteggio onesto oggi è 15 su 18, non 18 su 18. Aggiungere `admin_area` al
confronto è la cosa più piccola di questa lista.

## 6. Minori

- `characters.length` (grafemi) contro `char_length` (code point): coincidono
  sull'emoji singola, divergono su ZWJ e diacritici combinanti — `'👨‍👩‍👧'` è 1 grafema
  e 5 code point. `runes.length` sarebbe esatto. Serve un nome con più di 60 code
  point in 60 grafemi perché si manifesti.
- Il confine di parola su `club` è aggirato da un carattere successivo: `Club30kite` e
  `Clube de Vela da Lagoa` restano `kind='spot'`. Il punto 1 rende la questione
  irrilevante.
- `Store Sletter` resta `kind='school'` perché *store* in danese significa "grande".
- `schema_migrations.statements` della versione `20260917091000` contiene ancora i soli
  statement pre-fix. Catalogo e file versionato **coincidono** (verificato con
  `pg_get_functiondef`): è deriva di bookkeeping, non di schema.
- Il test sul bounding box del seed non coglierebbe uno scambio di coordinate **fra**
  due righe; quello **dentro** una riga sì, perché i range di latitudine e longitudine
  del dataset sono disgiunti.
