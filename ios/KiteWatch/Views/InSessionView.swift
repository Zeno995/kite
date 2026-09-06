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
    .overlay {
      if let prompt = model.stopPrompt { stopPromptOverlay(prompt) }
    }
  }

  /// Conferma di stop (N36/N168).
  ///
  /// Overlay e non `confirmationDialog`: il titolo di un dialog viene valutato
  /// alla presentazione e SwiftUI non lo rinfresca finché resta presentato,
  /// mentre `isPresented` qui è vero per tutti i 30 s del countdown. Il numero
  /// nel titolo sarebbe rimasto congelato sul valore iniziale — un conto alla
  /// rovescia fermo mentre la sessione si chiude, e la promozione del prompt
  /// manuale a proposta di auto-stop invisibile. Questa è una view normale:
  /// `model` è `@Observable`, quindi ogni riscrittura di `stopPrompt` la
  /// ridisegna.
  private func stopPromptOverlay(_ prompt: StopPrompt) -> some View {
    ZStack {
      Color.black.opacity(0.94).ignoresSafeArea()
      ScrollView {
        VStack(spacing: 8) {
          Text(promptTitle(prompt))
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
          if case .idle(_, let s) = prompt {
            Text("Stop automatico fra \(s) s")
              .font(.footnote.monospacedDigit())
              .foregroundStyle(.white.opacity(0.85))
          }
          Button {
            model.confirmStop()
          } label: {
            Text("Termina sessione").frame(maxWidth: .infinity, minHeight: 48)
          }
          .buttonStyle(.borderedProminent)
          .tint(.red)
          Button {
            model.dismissStopPrompt()
          } label: {
            Text("Continua").frame(maxWidth: .infinity, minHeight: 48)
          }
          .buttonStyle(.bordered)
        }
        .padding(.vertical, 8)
      }
    }
  }

  /// Titolo della conferma: manuale (N168) oppure proposta di auto-stop (N36).
  /// Statico — i secondi residui stanno nella riga sotto, che si ridisegna.
  private func promptTitle(_ prompt: StopPrompt) -> String {
    switch prompt {
    case .manual: return "Terminare la sessione?"
    // I minuti sono derivati dalle soglie, non scritti a mano: se la soglia si
    // ricalibra, il testo non può restare indietro a raccontare un'altra cosa.
    case .idle(.stationary, _):
      return "Fermo da \(WatchThresholds.idleAfterMs / 60_000) min. Sessione finita?"
    case .idle(.noGps, _):
      return "Nessun GPS da \(WatchThresholds.gpsSilenceAfterMs / 60_000) min. Sessione finita?"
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
