/// Small pure-Dart formatting/comparison helpers duplicated (by convention)
/// across several screen files before this promotion — see each symbol's
/// doc comment for exactly which call sites it replaces. No Flutter
/// dependency: these are plain value transforms, not widgets (see
/// `widgets/back_chevron.dart`/`widgets/preview_banner.dart` for the
/// promoted small widgets).
library;

/// m/s → nodi (1 m/s = 1.9438444924 kt). Promoted from 4 duplicated private
/// `_msToKt` constants of the same value (`data/session_providers.dart`,
/// `screens/home/home_screen.dart`, `screens/session/session_detail_screen.
/// dart`, `screens/session/jump_replay_screen.dart`).
const double kMsToKt = 1.9438444924;

/// JAN..DEC — promoted from 3 duplicated private `_monthAbbrevs` lists of
/// the same 12 strings (`screens/gear/gear_screen.dart`,
/// `screens/history/history_screen.dart`,
/// `screens/session/session_detail_screen.dart`).
const List<String> kMonthAbbrevs = [
  'JAN',
  'FEB',
  'MAR',
  'APR',
  'MAY',
  'JUN',
  'JUL',
  'AUG',
  'SEP',
  'OCT',
  'NOV',
  'DEC',
];

/// [months] mesi di calendario prima di [from], preservando giorno e ora —
/// aritmetica manuale sui mesi (non `Duration`: i mesi non hanno lunghezza
/// fissa), così "6 mesi fa" cade sullo stesso giorno del mese invece di
/// derivare con un conteggio approssimato di giorni. Promossa dal
/// `_monthsAgo` privato di `screens/history/history_screen.dart`.
///
/// Quando il mese di destinazione è più corto di [from], il giorno viene
/// **clampato all'ultimo giorno di quel mese** (A99): senza clamp Dart
/// normalizza l'overflow (`DateTime(2026, 2, 31)` → `2026-03-03`) e la
/// finestra "6 mesi fa" partirebbe dopo la fine di febbraio, perdendo le
/// sessioni di fine mese e falsando il confronto con la finestra
/// precedente. Con il clamp `previousEnd == currentStart` resta esatto in
/// `history_screen.dart`'s `_rangeFor`.
///
/// `screens/gear/gear_screen.dart` passa un [from] già senza giorno
/// (`DateTime(now.year, now.month)`, cioè giorno 1) per bucketizzare i mesi:
/// il giorno 1 esiste in ogni mese, quindi il clamp non lo tocca e il
/// comportamento di quel chiamante è invariato.
DateTime monthsAgo(DateTime from, int months) {
  final int totalMonths = from.year * 12 + (from.month - 1) - months;
  final int year = totalMonths ~/ 12;
  final int month = totalMonths % 12 + 1;
  // Giorno 0 del mese successivo = ultimo giorno del mese di destinazione.
  final int daysInMonth = DateTime(year, month + 1, 0).day;
  final int day = from.day <= daysInMonth ? from.day : daysInMonth;
  return DateTime(year, month, day, from.hour, from.minute, from.second);
}

/// Ore in acqua in forma leggibile — mai `0 H` per una sessione reale
/// (N189): sotto l'ora si mostrano i minuti, fra 1 e 10 ore un decimale,
/// oltre le 10 l'intero (a quel punto il decimale è rumore). `0` resta
/// `'0 H'`: nessuna sessione è uno stato dati legittimo, non un dato
/// mancante. Un valore non finito non è un dato: `'—'`.
String formatHours(double hours) {
  if (hours.isNaN || hours.isInfinite) return '—';
  return '${formatHoursValue(hours)} ${formatHoursUnit(hours)}';
}

/// Solo il numero — per le celle che rendono l'unità con uno stile proprio
/// (`MetricTile.delta`, `_PbCell`, `_StatCell`).
String formatHoursValue(double hours) {
  if (hours.isNaN || hours.isInfinite) return '—';
  if (hours <= 0) return '0';
  final int minutes = (hours * 60).round();
  if (minutes < 60) return '$minutes';
  if (hours < 10) return hours.toStringAsFixed(1);
  return '${hours.round()}';
}

/// `'MIN'` o `'H'`, coerente con [formatHoursValue] sullo stesso input.
String formatHoursUnit(double hours) {
  if (hours.isNaN || hours.isInfinite) return 'H';
  if (hours <= 0) return 'H';
  return (hours * 60).round() < 60 ? 'MIN' : 'H';
}

/// Epsilon-equality between a candidate jump height and the current
/// all-time-best height — floating point heights are never compared with
/// `==`. This is the same comparison `data/session_providers.dart`'s
/// `isAllTimePbProvider` performs for a specific session (screens that can
/// watch a provider should watch that one instead of calling this
/// directly); this free-function form exists for call sites that compare an
/// arbitrary candidate height rather than one specific session's — e.g.
/// Gear quiver's per-gear-item "is this item's best height the all-time PB"
/// check — where a `Provider.family<bool, String>` watch isn't feasible.
bool isPbHeight(double? candidateHeightM, double? allTimeBestHeightM) {
  if (candidateHeightM == null || allTimeBestHeightM == null) return false;
  return (candidateHeightM - allTimeBestHeightM).abs() < 1e-9;
}

/// MON..SUN, indice = `DateTime.weekday - 1`.
const List<String> kWeekdayAbbrevs = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

/// Etichette delle tab giorno del forecast: i bucket di `WeatherSnapshot`
/// sono relativi (oggi/+1/+2), quindi le etichette lo sono anch'esse — mai
/// "TUE/WED" fissi (A24). [today] è la mezzanotte locale del bucket 0.
List<String> dayTabLabels(DateTime today) {
  final DateTime dayAfter = DateTime(today.year, today.month, today.day + 2);
  return ['TODAY', 'TOMORROW', kWeekdayAbbrevs[dayAfter.weekday - 1]];
}

/// Fallback quando l'utente non ha inserito un nome (onboarding step 4 è
/// opzionale) — unica definizione per Home e Profile.
const String kRiderFallbackName = 'Rider';

/// Nome da mostrare: `raw` ripulito, oppure [kRiderFallbackName] se null/
/// vuoto. Mai una stringa vuota in UI.
String riderDisplayName(String? raw) {
  final String name = raw?.trim() ?? '';
  return name.isEmpty ? kRiderFallbackName : name;
}
