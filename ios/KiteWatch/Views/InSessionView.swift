import SwiftUI
import KiteWatchCore

/// Schermata durante la sessione attiva: velocità/durata/distanza live +
/// ultimo salto rilevato, bottone Stop grande (contratto Task 7).
///
/// Conversioni di presentazione (nodi, mm:ss, km) fatte qui: `AppModel`
/// espone i valori SI grezzi dal tick del recorder, la formattazione è
/// competenza della view, non dello stato applicativo.
struct InSessionView: View {
  let model: AppModel

  var body: some View {
    VStack(spacing: 6) {
      Text(speedText)
        .font(.system(size: 40, weight: .bold, design: .rounded))
        .foregroundStyle(.white)
      Text("nodi")
        .font(.caption)
        .foregroundStyle(.white.opacity(0.85))

      HStack(spacing: 16) {
        statColumn(value: durationText, label: "durata")
        statColumn(value: distanceText, label: "km")
      }
      .padding(.top, 2)

      if let jump = model.lastJump {
        Text(jumpText(jump))
          .font(.callout.bold())
          .foregroundStyle(.yellow)
          .padding(.top, 2)
      }

      Button {
        model.requestStop()
      } label: {
        Text("Stop")
          .font(.title3.bold())
          .frame(maxWidth: .infinity, minHeight: 56)
      }
      .buttonStyle(.borderedProminent)
      .tint(.red)
      .padding(.top, 4)
    }
    .padding()
    .background(Color.black)
    .confirmationDialog(promptTitle, isPresented: Binding(
      get: { model.stopPrompt != nil },
      set: { if !$0 { model.dismissStopPrompt() } }),
      titleVisibility: .visible) {
      Button("Termina sessione", role: .destructive) { model.confirmStop() }
      Button("Continua", role: .cancel) { model.dismissStopPrompt() }
    }
  }

  /// Titolo della conferma: manuale (N168) oppure proposta di auto-stop con il
  /// countdown residuo (N36).
  private var promptTitle: String {
    switch model.stopPrompt {
    case .manual: return "Terminare la sessione?"
    // I minuti sono derivati dalle soglie, non scritti a mano: se la soglia si
    // ricalibra, il testo non può restare indietro a raccontare un'altra cosa.
    case .idle(.stationary, let s):
      return "Fermo da \(WatchThresholds.idleAfterMs / 60_000) min. Sessione finita? Stop fra \(s) s"
    case .idle(.noGps, let s):
      return "Nessun GPS da \(WatchThresholds.gpsSilenceAfterMs / 60_000) min. Sessione finita? Stop fra \(s) s"
    case nil: return ""
    }
  }

  private func statColumn(value: String, label: String) -> some View {
    VStack(spacing: 1) {
      Text(value)
        .font(.body.bold())
        .foregroundStyle(.white)
      Text(label)
        .font(.caption2)
        .foregroundStyle(.white.opacity(0.85))
    }
  }

  /// Nodi = m/s * 1.94384, 1 decimale (contratto).
  private var speedText: String {
    String(format: "%.1f", model.speedMs * 1.94384)
  }

  /// mm:ss (contratto).
  private var durationText: String {
    let m = model.elapsedS / 60
    let s = model.elapsedS % 60
    return String(format: "%02d:%02d", m, s)
  }

  /// km (contratto).
  private var distanceText: String {
    String(format: "%.2f", model.distanceM / 1000)
  }

  /// "H 2.4m · 0.8s" (contratto, formato esatto dal brief).
  private func jumpText(_ jump: Jump) -> String {
    let airtimeS = Double(jump.airtimeMs) / 1000
    return String(format: "H %.1fm · %.1fs", jump.heightM, airtimeS)
  }
}
