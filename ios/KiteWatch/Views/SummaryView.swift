import SwiftUI
import KiteWatchCore

/// Schermata di fine sessione: durata, distanza, numero salti, salto max
/// (contratto Task 7).
///
/// `WatchPayload` non porta un campo distanza aggregato (decisione Task 6:
/// non persistita, derivabile dai track point). La distanza NON viene letta
/// dal contatore live: è ricalcolata qui dai `track` del payload con
/// `DistanceAccumulator.totalM(track:)`, la stessa funzione pura che alimenta
/// il contatore durante la sessione e la stessa regola di
/// `lib/metrics/track_distance.dart` sull'iPhone (N165). Così il riassunto è
/// una funzione della traccia che parte davvero per l'iPhone: qualunque sia il
/// percorso che ha prodotto la sessione (live o ripresa post-crash), la cifra
/// al polso è quella che l'app ricalcolerà dagli stessi punti.
struct SummaryView: View {
  let model: AppModel
  let payload: WatchPayload

  var body: some View {
    VStack(spacing: 6) {
      Text("summary.title")
        .font(.headline)
        .foregroundStyle(.white)
        .padding(.bottom, 4)

      statRow(label: "summary.duration", value: durationText)
      statRow(label: "summary.distance", value: distanceText)
      statRow(label: "summary.jumps", value: "\(payload.jumpsOnDevice.count)")
      statRow(label: "summary.maxJump", value: maxJumpText)

      // N236: i valori del polso vengono dal solo barometro on-device;
      // l'iPhone li raffina con la fusione baro/IMU (jump_refiner.dart) e può
      // mostrare cifre diverse. Etichettarli come stima è l'unico modo onesto
      // di presentarli senza far sembrare inaffidabile la misura.
      Text("summary.estimateNote")
        .font(WatchTheme.label)
        .foregroundStyle(WatchTheme.textSecondary)
        .multilineTextAlignment(.center)

      // Fix review round 1: MAI `signal` (amber) qui — ui-spec §1.3 lo riserva
      // a jumps/PB/azione primaria, e questo badge può comparire sullo stesso
      // schermo del testo giallo di `discardHint` sotto (due amber = uno dei
      // due è sbagliato). Sempre `textSecondary`, coerente con StartView:41-53
      // che usa lo stesso badge sempre in `textSecondary` a prescindere da
      // `reachable`.
      if let badge = SyncBadge.text(pending: model.pendingTransfers, reachable: model.phoneReachable) {
        Text(badge)
          .font(WatchTheme.label)
          .foregroundStyle(WatchTheme.textSecondary)
      }

      // N167: suggerimento di `DiscardPolicy` per una sessione breve —
      // informativo, non blocca "summary.done": è l'utente a decidere.
      if let hint = model.discardHint {
        Text("\(hint): scartare?")
          .font(.caption)
          .foregroundStyle(.yellow)
          .padding(.top, 2)
      }

      // minHeight 56 (non 44): tap target ≥48pt è un vincolo globale
      // ui-spec §1.3/§4 su ogni elemento UI nuovo, non solo N163/E3.8 (fix
      // review round 1 — questi due bottoni sono nuovi di questo task).
      HStack(spacing: 8) {
        Button(role: .destructive) {
          model.discard()
        } label: {
          Text("summary.discard")
            .frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.bordered)

        Button {
          model.finish()
        } label: {
          Text("summary.done")
            .font(.title3.bold())
            .frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.borderedProminent)
        .tint(.blue)
      }
      .padding(.top, 6)
    }
    .padding()
    .background(Color.black)
  }

  private func statRow(label: LocalizedStringKey, value: String) -> some View {
    HStack {
      Text(label)
        .foregroundStyle(.white.opacity(0.85))
      Spacer()
      Text(value)
        .bold()
        .foregroundStyle(.white)
    }
    .font(.callout)
  }

  private var durationText: String {
    DurationFormat.hms(payload.summary.durationS)
  }

  private var distanceText: String {
    String(format: "%.2f km", DistanceAccumulator.totalM(track: payload.track) / 1000)
  }

  /// Salto "massimo" nel formato "H altezza · airtime" di InSessionView —
  /// stessa regola, stessa funzione (`JumpFormat`, N317): qui l'altezza
  /// veniva mostrata sempre, e senza barometro `JumpDetector` la lascia a 0,
  /// quindi il riassunto scriveva «≈ H 0.0m» per un'altezza mai misurata
  /// mentre la schermata di sessione scriveva correttamente "H —" (review
  /// finale, finding 6).
  private var maxJumpText: String {
    JumpFormat.maxJumpText(
      jumps: payload.jumpsOnDevice,
      baroAvailable: payload.summary.baroAvailable
    )
  }
}
