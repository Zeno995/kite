import SwiftUI
import KiteWatchCore

/// Schermata iniziale: scelta sport + avvio sessione. Alto contrasto e tap
/// target grandi per uso con mani bagnate/guanti al sole (spec §4.1 "UX
/// polso"); colori e tipografia dai token di `WatchTheme` (ui-spec §1.1/§1.4).
struct StartView: View {
  let model: AppModel

  /// N172: l'ultimo sport scelto sopravvive alla chiusura dell'app.
  @AppStorage(SportPreference.storageKey) private var storedSport: String = SportPreference.encode(.kite)

  private var selectedSport: Sport { SportPreference.decode(storedSport) }

  var body: some View {
    VStack(spacing: 8) {
      Text("start.title")
        .font(.headline)
        .foregroundStyle(WatchTheme.textPrimary)

      // N163: due righe a piena larghezza — 56×56 per bersaglio (ui-spec §1.5
      // "min tap target 48×48, Watch 56×56"), niente più due bottoni da 44 pt
      // affiancati a 8 pt di distanza con i guanti in neoprene.
      sportButton(.kite, label: "start.kite")
      sportButton(.wing, label: "start.wing")

      Button {
        model.start(sport: selectedSport)
      } label: {
        Text("start.button")
          .font(.title3.bold())
          .frame(maxWidth: .infinity, minHeight: 56)
      }
      .buttonStyle(.borderedProminent)
      // Unica azione primaria della schermata (ui-spec §1.3 "one signal").
      .tint(WatchTheme.signal)

      if let badge = SyncBadge.text(pending: model.pendingTransfers, reachable: model.phoneReachable) {
        Text(badge)
          .font(WatchTheme.label)
          .foregroundStyle(WatchTheme.textSecondary)
          .multilineTextAlignment(.center)
      }
    }
    .padding()
    .background(WatchTheme.ink)
    // N55: un avvio fallito (permesso negato, HealthKit che rifiuta) tornava
    // alla schermata iniziale senza dire nulla.
    .alert("Impossibile avviare", isPresented: Binding(
      get: { model.lastError != nil }, set: { if !$0 { model.clearError() } })) {
      Button("OK", role: .cancel) { model.clearError() }
    } message: {
      Text(errorText)
    }
  }

  private var errorText: String {
    switch model.lastError {
    case .permissionDenied(let b): return b.message
    case .startFailed(let m): return "Avvio fallito: \(m)"
    case .workoutFailed(let m): return "Sessione interrotta da Salute: \(m)"
    case .transferFailed(let m): return "Consegna all'iPhone fallita: \(m). La sessione è salvata sul watch e riparte da sola."
    case nil: return ""
    }
  }

  private func sportButton(_ sport: Sport, label: LocalizedStringKey) -> some View {
    Button {
      storedSport = SportPreference.encode(sport)
    } label: {
      Text(label)
        .font(.body.bold())
        .frame(maxWidth: .infinity, minHeight: 56)
    }
    .buttonStyle(.bordered)
    .tint(selectedSport == sport ? WatchTheme.measure : WatchTheme.surface)
    .foregroundStyle(WatchTheme.textPrimary)
    .accessibilityAddTraits(selectedSport == sport ? [.isSelected] : [])
  }
}
