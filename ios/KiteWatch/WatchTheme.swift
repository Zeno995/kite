import SwiftUI

/// Token di colore e tipografia del watch, presi 1:1 da `docs/design/ui-spec.md`
/// §1.1 (palette dark) e §1.4 (Plex Mono per i numeri misurati). Chiude la
/// nota "styling placeholder" di `StartView` (N59): niente più `.white`/
/// `.gray`/`.blue` di sistema sparsi nelle view.
///
/// Il watch è sempre in dark: la palette light di §1.2 non serve (schermo
/// OLED nero, leggibilità al sole = massimo contrasto).
enum WatchTheme {
  static let ink = Color(red: 0x0B / 255, green: 0x0F / 255, blue: 0x12 / 255)
  static let surface = Color(red: 0x12 / 255, green: 0x1A / 255, blue: 0x1F / 255)
  static let textPrimary = Color(red: 0xE8 / 255, green: 0xEE / 255, blue: 0xF1 / 255)
  static let textSecondary = Color(red: 0xA6 / 255, green: 0xB6 / 255, blue: 0xBC / 255)
  /// Amber: salti, PB e UNICA azione primaria per schermata (ui-spec §1.3).
  static let signal = Color(red: 0xFF / 255, green: 0xC2 / 255, blue: 0x4B / 255)
  /// Cyan: dati wing/foil, water lock.
  static let measure = Color(red: 0x4C / 255, green: 0xD6 / 255, blue: 0xE3 / 255)
  /// Verde: GPS lock, stati positivi.
  static let ok = Color(red: 0x46 / 255, green: 0xD9 / 255, blue: 0x8A / 255)
  /// Rosso: offline, errori, azione distruttiva.
  static let alert = Color(red: 0xFF / 255, green: 0x5C / 255, blue: 0x5C / 255)

  /// Numeri misurati: mono a cifre tabulari (ui-spec §1.4 `metric.*`), così i
  /// digit non ballano a ogni ridisegno.
  static func metric(_ size: CGFloat) -> Font {
    .system(size: size, weight: .semibold, design: .monospaced)
  }
  /// Etichette mono minuscole sotto i numeri.
  static let label = Font.system(size: 12, weight: .medium, design: .monospaced)
}
