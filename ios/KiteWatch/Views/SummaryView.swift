import SwiftUI
import KiteWatchCore

/// Schermata di fine sessione: durata, distanza, numero salti, salto max
/// (contratto Task 7).
///
/// `WatchPayload` non porta un campo distanza aggregato (decisione Task 6:
/// non persistita, derivabile dai track point). Riusiamo qui il valore live
/// già accumulato da `AppModel` durante la sessione (`model.distanceM`,
/// ultimo tick prima dello Stop) invece di ricalcolarlo dai `track` del
/// payload: stessa cifra vista dall'utente in `InSessionView`, nessuna
/// logica di aggregazione duplicata nella view.
struct SummaryView: View {
  let model: AppModel
  let payload: WatchPayload

  var body: some View {
    VStack(spacing: 6) {
      Text("Sessione conclusa")
        .font(.headline)
        .foregroundStyle(.white)
        .padding(.bottom, 4)

      statRow(label: "Durata", value: durationText)
      statRow(label: "Distanza", value: distanceText)
      statRow(label: "Salti", value: "\(payload.jumpsOnDevice.count)")
      statRow(label: "Salto max", value: maxJumpText)

      // N167: suggerimento di `DiscardPolicy` per una sessione breve —
      // informativo, non blocca "Fine": è l'utente a decidere.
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
          Text("Scarta")
            .frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.bordered)

        Button {
          model.finish()
        } label: {
          Text("Fine")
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

  private func statRow(label: String, value: String) -> some View {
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
    let s = payload.summary.durationS
    return String(format: "%02d:%02d", s / 60, s % 60)
  }

  private var distanceText: String {
    String(format: "%.2f km", model.distanceM / 1000)
  }

  /// Salto "massimo" = altezza più alta registrata (coerente col formato
  /// "H altezza · airtime" mostrato in InSessionView, altezza in prima
  /// posizione).
  private var maxJumpText: String {
    guard let maxJump = payload.jumpsOnDevice.max(by: { $0.heightM < $1.heightM }) else {
      return "–"
    }
    let airtimeS = Double(maxJump.airtimeMs) / 1000
    return String(format: "H %.1fm · %.1fs", maxJump.heightM, airtimeS)
  }
}
