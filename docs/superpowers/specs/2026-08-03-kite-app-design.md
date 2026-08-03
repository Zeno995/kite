# Design — App kitesurf + wingfoil (nome provvisorio: "Kite")

Data: 2026-08-03 · Stato: approvato in brainstorming

## 1. Obiettivo

App iOS + Apple Watch (Android in seguito) per kiter e wingfoiler di livello intermedio che vogliono migliorare. Tracking di sessione pro-level dal solo Watch, statistiche profonde, coaching AI, community completa. Freemium con abbonamento. Mercato IT + EN dal lancio.

Differenziatori (validati da ricerca di mercato su recensioni store e forum):

1. **Watch-first senza hardware**: precisione pro senza sensore esterno da ~280€ (modello WOO).
2. **Wingfoil nativo day-one**: foil time, pump rate, tack/gybe success, VMG — nessun competitor kite-first le offre.
3. **AI Coach**: consigli personalizzati e trend di progressione — nessun competitor lo offre.
4. **Community multi-metrica** senza i difetti di WOO (sync rotta, zero supporto).
5. **Affidabilità come brand**: zero sessioni perse, sync sempre funzionante.

## 2. Utente e mercato

Target primario: rider intermedio (kite o wing) che esce regolarmente e vuole misurare i progressi. Secondario: principiante avanzato e community di spot.

Sintesi competitor (ricerca 2026-08-03, 9 agenti su store/forum/Reddit):

| App | Prezzo | Debolezza sfruttabile |
|---|---|---|
| WOO | ~280€ sensore + 7$/m | Hardware fragile, sovrastima salti >20%, zero supporto, sync rotta |
| Surfr | 4,7–8$/m | Salti rilevati 1 sessione su 4, watch tracking solo su tier PRO |
| Waterspeed | 2$/m | Paywall aggressivo, generico, niente salti/manovre |
| Hoolan | Free | Community "a metà", no spot stats |
| Windy/Windguru | ~30$/anno | Raffiche inaffidabili, solo forecast, no tracking |
| FoilMotion/Foil Sessions | 3–4$/m | Nicchia minuscola, no community, no kite |

Lamentele di mercato da non ripetere (anti-requisiti):
hardware obbligatorio; misure non calibrate; supporto inesistente; sessioni perse per bug; sync con errori; paywall su funzioni base; GPS insufficiente nelle manovre; batteria insufficiente per giornata intera; social a metà; aumenti prezzo improvvisi.

## 3. Scope (MoSCoW)

**Must (MVP)**

- Tracking watch-only: velocità (max/media), distanza, durata, traccia GPS, salti (altezza, airtime, atterraggio) con fusione GPS+IMU+barometro, calibrata e con tolleranza dichiarata in app.
- Metriche wingfoil: foil time, pump detection/rate, tack/gybe con tasso di successo, VMG/angolo al vento.
- Registrazione crash-safe: mai una sessione persa; auto-stop intelligente; editing/crop tracce.
- App Flutter offline-first: storico sessioni, dettaglio con mappa e replay salti, statistiche.
- Community: profili, follow, feed sessioni, reazioni, commenti, leaderboard multi-metrica per spot/periodo, gruppi spot.
- Diario: attrezzatura usata (quiver), condizioni, note, sensazioni.
- Meteo vento per spot (forecast Open-Meteo).
- Freemium: tracking e community gratis; premium = AI coach, trend avanzati, spot intelligence, export GPX.

**Should (post-MVP ravvicinato)**

- Alert vento da stazioni reali (gap dichiarato del mercato forecast).
- Spot intelligence: periodi migliori basati su storico + dati community.
- Supporto in-app con risposta garantita (ticket/chat).
- Import Apple Health / Garmin / Suunto / WOO.

**Could**

- Gear advisor: taglia kite/ala consigliata da vento + storico personale.
- Chat diretta tra utenti.

**Won't (per ora)**

- Android al lancio (arriva in fase 3, Flutter lo rende economico).
- Hardware proprietario. Gare/eventi live. Video analysis.

## 4. Architettura

Tre unità con confini netti:

### 4.1 Watch app (SwiftUI nativa — watchOS non supporta Flutter)

- `HKWorkoutSession` per sessione attiva (schermo attivo, GPS continuo, scrittura su Apple Health).
- Campionamento: GPS 1Hz, IMU (accelerometro+giroscopio) 50Hz, barometro per quota salto.
- Rilevamento salti on-device in tempo reale: feedback al polso entro 1s dall'atterraggio (parità con Hoolan, meglio di Surfr).
- Buffer su disco con flush ogni 5s + recovery workout dopo crash.
- Autonomia target 5h+: campionamento adattivo (IMU pieno solo sopra soglia velocità).
- UX polso: glanceable, tap target grandi (mani bagnate/guanti), acqua-lock, Action Button su Ultra = marca evento.
- Trasferimento a iPhone: `WatchConnectivity` (riassunto subito, raw in background).

### 4.2 App iPhone (Flutter)

- State management: Riverpod. DB locale: Drift (offline-first: gli spot spesso non hanno campo).
- Bridge nativo (method channel) per ricevere da WatchConnectivity.
- Motore metriche in Dart puro (testabile isolato): pulizia tracce, segmentazione bordi/manovre, VMG, foil time, rilevamento errori algoritmico (es. atterraggi duri, perdita quota in virata, bolina inefficiente).
- Sync verso Supabase: coda offline, retry con backoff, upsert idempotenti. Sessioni immutabili dopo pubblicazione; metadati last-write-wins.
- Localizzazione: ARB IT+EN.

### 4.3 Backend (Supabase free tier)

- Postgres + RLS su ogni tabella. Auth: Sign in with Apple + Google.
- Realtime: feed e leaderboard live.
- Edge Functions: `coach` (proxy DeepSeek), `weather` (proxy/cache Open-Meteo), chiavi solo server-side.
- Leaderboard: materialized view con refresh schedulato (pg_cron).
- Keep-alive schedulato contro la pausa free tier a 7gg.
- Storage: avatar e foto sessione (limite 1GB free: immagini compresse, niente video al lancio).

### 4.4 Servizi esterni

- **Open-Meteo**: forecast vento/marine, gratis senza chiave.
- **DeepSeek**: coach AI. Solo metriche pseudonimizzate, mai PII (server in Cina — vincolo privacy esplicito). Rate limit per utente + cache risposte per contenere i costi.
- **RevenueCat** (free tier fino a 2.500$/mese): gestione abbonamenti IAP.
- **FCM**: push notification social.
- **Sentry** (free tier): telemetria errori.

## 5. Modello dati (Postgres, essenziale)

- `profiles` — id, username, avatar, home_spot, livello, sport preferiti.
- `spots` — nome, geo, esposizione, note; stat aggregate.
- `sessions` — user, sport (kite|wing), spot, inizio/durata, visibilità, gear usato, condizioni, note.
- `session_metrics` — 1:1 con sessions: velocità, distanza, salti (jsonb: altezza/airtime/qualità atterraggio), foil_time, manovre (jsonb), traccia (ref storage, formato compresso).
- `gear` — quiver personale (kite/ala/tavola, taglia); `session_gear` n:m.
- `follows`, `reactions`, `comments`, `spot_groups`, `group_members`.
- `leaderboard_*` — materialized views per metrica/spot/periodo.
- `coach_insights` — output AI per sessione/periodo (cache).
- `reports` + blocklist — moderazione: segnalazioni, filtro parole, ban. Admin via Supabase Studio.

## 6. Motore metriche e calibrazione

- Salto: takeoff/landing da accelerazione verticale + conferma barometrica; altezza = fusione baro+IMU con GPS come sanity check. Dichiarare in app la tolleranza stimata (trasparenza contro le sovrastime WOO).
- Wingfoil: foil time da signature velocità+smoothness IMU; pump da oscillazioni ritmiche; tack/gybe da inversioni di rotta con esito (velocità mantenuta = riuscita).
- Calibrazione: dataset di sessioni reali registrate con Watch Ultra del founder + beta tester; fixture versionate nel repo per regression test.

## 7. AI Coach (premium)

- Input: aggregati sessione + trend storico + condizioni meteo del giorno.
- Edge Function `coach`: prompt strutturato → DeepSeek → consigli su errori rilevati, piano progressione, confronto con sessioni migliori.
- Privacy: id pseudonimo, niente nome/email/geo precisa; opt-in esplicito alla prima attivazione.
- Costi: cache per sessione, max N richieste/giorno per utente, coperti dall'abbonamento.

## 8. Affidabilità (requisito di brand)

- Zero perdita dati: flush 5s su watch, recovery crash, coda sync persistente.
- Auto-stop con conferma al polso (anti bug WOO "registrazione infinita").
- Editing/crop tracce post-sessione (anti dati auto/spuri).
- Niente login forzato per usare il tracking: account richiesto solo per community/sync.

## 9. Monetizzazione

- Gratis: tracking completo watch, storico, community, meteo base.
- Premium ~34,99€/anno o 4,99€/mese (sotto WOO 47$/anno e Surfr PRO 65$/anno): AI coach, trend avanzati, spot intelligence, export GPX. Le voci should/could (alert vento, gear advisor) entrano nel premium man mano che arrivano.
- Mai paywall su funzioni base. Prezzi stabili (anti-lamentela aumenti improvvisi).

## 10. Testing

- Unit: motore metriche Dart con fixture GPX/IMU reali (golden dataset); algoritmo salti Swift con stesse fixture condivise.
- Golden test UI Flutter; snapshot test watch.
- Integration: sync offline→online, conflitti, idempotenza.
- Field test: batteria e precisione su Watch Ultra in acqua; beta TestFlight allo spot.

## 11. Fasi di build (ogni fase → piano implementativo dedicato)

1. **Core tracking** — watch app + motore metriche + app Flutter offline. Testabile in acqua senza BE.
2. **BE + community** — Supabase, auth, sync, feed, leaderboard, gruppi spot, moderazione.
3. **Premium + espansione** — AI coach, spot intelligence, alert vento, paywall RevenueCat, import terze parti, Android.

Fasi 1-2 = beta TestFlight. Il lancio pubblico su App Store ("MVP") coincide con la fine della fase 3, esclusa la parte Android che può seguire.

## 12. Rischi e vincoli

- Due codebase (Swift watch + Dart app): confine netto = riassunto sessione serializzato, schema versionato.
- Precisione salti richiede calibrazione su dati reali: prevedere sessioni di raccolta prima del tuning.
- Supabase free tier: 500MB DB / 1GB storage / pausa 7gg → keep-alive, compressione tracce, upgrade a ~25$/m solo a crescita avvenuta.
- DeepSeek: vincolo privacy sopra; fallback provider (OpenRouter) se cambia il quadro.
- App Store: HealthKit richiede privacy policy e giustificazione d'uso.
- Batteria watch: il campionamento adattivo è un requisito, non un'ottimizzazione.

## 13. Fuori scope

Android al lancio, hardware proprietario, video analysis, gare live, chat diretta (valutata post fase 3).
