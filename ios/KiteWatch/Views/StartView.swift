import SwiftUI
import KiteWatchCore

/// Schermata iniziale: scelta sport + avvio sessione (contratto Task 7).
/// Styling placeholder — alto contrasto e tap target grandi per uso con mani
/// bagnate/guanti al sole (spec §4.1 "UX polso"), la grafica definitiva
/// arriva da un task successivo di design.
struct StartView: View {
  let model: AppModel

  @State private var selectedSport: Sport = .kite

  var body: some View {
    VStack(spacing: 10) {
      Text("Kite")
        .font(.headline)
        .foregroundStyle(.white)

      HStack(spacing: 8) {
        sportButton(.kite, label: "Kite")
        sportButton(.wing, label: "Wing")
      }

      Button {
        model.start(sport: selectedSport)
      } label: {
        Text("Start")
          .font(.title3.bold())
          .frame(maxWidth: .infinity, minHeight: 44)
      }
      .buttonStyle(.borderedProminent)
      .tint(.green)
    }
    .padding()
    .background(Color.black)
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
    case nil: return ""
    }
  }

  private func sportButton(_ sport: Sport, label: String) -> some View {
    Button {
      selectedSport = sport
    } label: {
      Text(label)
        .font(.body.bold())
        .frame(maxWidth: .infinity, minHeight: 44)
    }
    .buttonStyle(.bordered)
    .tint(selectedSport == sport ? .blue : .gray)
    .foregroundStyle(.white)
  }
}
