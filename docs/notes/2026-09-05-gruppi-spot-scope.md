# Gruppi spot — perimetro deciso (2026-09-05)

**Decisione:** i gruppi spot restano *iscrizione e contatore*. Avatar dei
membri, feed filtrato per gruppo e strumenti di moderazione **non** entrano
nella fase 3 e non hanno una data. Difetto d'audit chiuso: N52.

## Che cosa esiste davvero

- Tabelle `spot_groups` / `group_members` (`supabase/migrations/20260804114313_social.sql:27-42`),
  con `role` `member`/`admin`.
- RPC `join_spot_group` (`20260804160613_spot_groups_rpc.sql`): il primo che
  entra crea il gruppo e diventa `admin`; ogni join successivo è un insert
  bloccato a `role = 'member'` dalla policy.
- `SpotGroupApi`/`SpotGroupRepository` (`lib/data/community/spot_repository.dart:329-413`):
  `fetchGroupBySpot`, `countMembers`, `isMember`, `joinGroup`, `leaveGroup`.
- Card gruppo sulla pagina spot: nome dello spot, numero di membri,
  bottone JOIN/LEAVE.

## Che cosa NON esiste (e non è in programma)

| Promessa | Dove appariva | Stato |
| --- | --- | --- |
| Avatar impilati dei membri + `+8` | ui-spec §3 7.1 (layout) | rimossa dalla spec in E10.9 |
| Contatore "11 ON WATER" | ui-spec §3 7.1 (sample values), `SpotInfo.onWaterCount` | rimossa: nessuna sorgente di presenza in tempo reale |
| Nome di gruppo proprio ("Stagnone Riders") | `SpotInfo.groupName` | rimossa: il nome è sempre quello dello spot |
| Feed filtrato per gruppo | nessuna UI, solo l'aspettativa | non implementato |
| Azioni admin (rimuovi membro) | `group_members.role = 'admin'` | non implementato |

## Perché il rinvio

1. **Fuori dal perimetro approvato.** La fase 3 concordata è: IAP nativi,
   Coach, trend avanzati, spot intelligence, export GPX, alert vento,
   signOut, preparazione App Store, Android, restyling watch. I gruppi non
   ci sono.
2. **Costo di moderazione.** Un feed di gruppo è contenuto pubblico
   aggiuntivo: richiede segnalazione, blocco e un moderatore per gruppo.
   Oggi la moderazione è una tabella `reports` senza destinatario umano.
   Apple 1.2 (contenuti generati dagli utenti) chiede strumenti proporzionati
   a *tutte* le superfici di contenuto: aggiungerne una prima del lancio
   allarga la superficie da difendere alla prima review.
3. **Nessun valore senza densità.** Con pochi utenti per spot, un feed di
   gruppo è una pagina vuota accanto a un feed generale già vuoto. Ha senso
   dopo il primo migliaio di sessioni pubblicate, non prima.
4. **Il valore vero dello spot è già altrove.** "Chi c'è stato oggi" e le
   statistiche dello spot (E10.6) danno la stessa informazione sociale senza
   introdurre una seconda gerarchia di contenuti.

## Che cosa servirebbe per farlo (quando avrà senso)

- RPC `group_members_list(p_group uuid)` con `k`-anonimato sui gruppi
  piccolissimi (stessa soglia di `spot_stats`).
- Schermata gruppo: membri + sessioni pubbliche recenti dei membri a quello
  spot (nessuna tabella nuova: basta un filtro su `sessions`).
- Azione admin minima `group_remove_member(p_group, p_user)` con la sola
  regola "l'admin non può rimuovere sé stesso se è l'unico".
- Voce di segnalazione sul gruppo dentro il flusso `reports` esistente.

Fino ad allora: la UI non promette nulla di tutto questo, e questo documento
è la risposta alla domanda "e gli avatar dei membri?".
