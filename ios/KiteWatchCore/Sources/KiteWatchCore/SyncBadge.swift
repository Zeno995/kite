/// N166: testo della riga "stato di consegna" mostrata su StartView e
/// SummaryView. `nil` quando non c'è nulla da consegnare — nessuna riga
/// vuota o "0 sessioni" da leggere al polso.
///
/// Distingue i due casi che al rider interessano davvero: iPhone raggiungibile
/// (il file sta partendo) vs iPhone lontano/spento (la sessione è al sicuro
/// nell'outbox e partirà da sola).
public enum SyncBadge {
  public static func text(pending: Int, reachable: Bool) -> String? {
    guard pending > 0 else { return nil }
    let noun = pending == 1 ? "sessione" : "sessioni"
    return reachable ? "Invio di \(pending) \(noun)…"
                     : "\(pending) \(noun) in attesa di iPhone"
  }
}
