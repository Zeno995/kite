import SwiftUI
import KiteWatchCore

/// Schermata durante la sessione attiva: velocità/durata/distanza live +
/// stato GPS/Water Lock + ultimo salto rilevato, bottone Stop grande.
///
/// Conversioni di presentazione (nodi, h:mm:ss, km) fatte qui: `AppModel`
/// espone i valori SI grezzi di `LiveSnapshot`, la formattazione è competenza
/// della view. Velocità sconosciuta = "—", mai 0.0 (data honesty).
struct InSessionView: View {
  let model: AppModel

  var body: some View {
    VStack(spacing: 6) {
      gpsBadge

      Text(speedText)
        .font(WatchTheme.metric(40))
        .monospacedDigit()
        .foregroundStyle(WatchTheme.textPrimary)
      Text("session.knots")
        .font(WatchTheme.label)
        .foregroundStyle(WatchTheme.textSecondary)

      HStack(spacing: 16) {
        statColumn(value: DurationFormat.hms(model.live.elapsedS), label: "session.duration")
        statColumn(value: distanceText, label: "session.km")
      }
      .padding(.top, 2)

      if let jump = model.lastJump {
        Text(jumpText(jump))
          .font(.callout.bold())
          .monospacedDigit()
          .foregroundStyle(WatchTheme.signal)
          .padding(.top, 2)
      }

      Button {
        model.requestStop()   // E3.5: conferma a due passi
      } label: {
        Text("session.stop")
          .font(.title3.bold())
          .frame(maxWidth: .infinity, minHeight: 56)
      }
      .buttonStyle(.borderedProminent)
      .tint(WatchTheme.alert)
      .padding(.top, 4)
    }
    .padding()
    .background(WatchTheme.ink)
    .overlay {
      if let prompt = model.stopPrompt { stopPromptOverlay(prompt) }
    }
  }

  /// N59/N157: stato dell'aggancio GPS sempre a schermo + indicatore Water
  /// Lock, con i colori dei due glifi omonimi di ui-spec §04 (gps lock verde,
  /// water lock cyan). Dimensione allineata all'etichetta mono che accompagna
  /// l'icona, non ai 20 pt del glifo standalone.
  private var gpsBadge: some View {
    HStack(spacing: 6) {
      Image(systemName: gpsIcon)
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(gpsColor)
      Text(gpsLabel)
        .font(WatchTheme.label)
        .foregroundStyle(WatchTheme.textSecondary)
      if model.waterLockActive {
        Image(systemName: "drop.fill")
          .font(.system(size: 11))
          .foregroundStyle(WatchTheme.measure)
          .accessibilityLabel("Water Lock attivo")
      }
    }
    .accessibilityElement(children: .combine)
  }

  private var gpsIcon: String {
    switch model.live.gps {
    case .good: return "location.fill"
    case .weak: return "location"
    case .searching: return "location.magnifyingglass"
    case .lost: return "location.slash"
    }
  }

  private var gpsColor: Color {
    switch model.live.gps {
    case .good: return WatchTheme.ok
    case .weak: return WatchTheme.textSecondary
    case .searching: return WatchTheme.textSecondary
    case .lost: return WatchTheme.alert
    }
  }

  private var gpsLabel: String {
    switch model.live.gps {
    case .good: return "GPS"
    case .weak: return "GPS debole"
    case .searching: return "GPS in ricerca"
    case .lost: return "GPS perso"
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
      WatchTheme.ink.opacity(0.94).ignoresSafeArea()
      ScrollView {
        VStack(spacing: 8) {
          Text(promptTitle(prompt))
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(WatchTheme.textPrimary)
          if case .idle(_, let s) = prompt {
            Text("Stop automatico fra \(s) s")
              .font(.footnote.monospacedDigit())
              .foregroundStyle(WatchTheme.textSecondary)
          }
          Button {
            model.confirmStop()
          } label: {
            Text("session.stopConfirm").frame(maxWidth: .infinity, minHeight: 48)
          }
          .buttonStyle(.borderedProminent)
          .tint(WatchTheme.alert)
          Button {
            model.dismissStopPrompt()
          } label: {
            Text("session.continue").frame(maxWidth: .infinity, minHeight: 48)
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

  private func statColumn(value: String, label: LocalizedStringKey) -> some View {
    VStack(spacing: 1) {
      Text(value)
        .font(.body.bold())
        .monospacedDigit()
        .foregroundStyle(WatchTheme.textPrimary)
      Text(label)
        .font(WatchTheme.label)
        .foregroundStyle(WatchTheme.textSecondary)
    }
  }

  /// Nodi = m/s * 1.94384, 1 decimale. Senza fix recente: "—".
  ///
  /// Numerali via `String(format:)` con `.` decimale in ogni lingua — stessa
  /// decisione dell'app (ui-spec §1.3 "Numerali"): i valori misurati sono
  /// strumento, non prosa, e restano identici IT/EN. Non usare `formatted()`
  /// (che localizzerebbe la virgola).
  private var speedText: String {
    guard let speedMs = model.live.speedMs else { return "—" }
    return String(format: "%.1f", speedMs * 1.94384)
  }

  /// km (contratto).
  private var distanceText: String {
    String(format: "%.2f", model.live.distanceM / 1000)
  }

  /// "≈ H 2.4m · 0.8s": la tilde dice che è la stima on-device (solo baro),
  /// non il valore raffinato che l'iPhone mostrerà dopo l'ack. Senza
  /// barometro l'altezza non è misurata e diventa "—" (N317): l'airtime, che
  /// viene dall'IMU, resta. La regola vive in `JumpFormat` perché è la stessa
  /// che deve valere nel riassunto di fine sessione.
  private func jumpText(_ jump: Jump) -> String {
    JumpFormat.text(heightM: jump.heightM, airtimeMs: jump.airtimeMs, baroAvailable: model.baroAvailable)
  }
}
