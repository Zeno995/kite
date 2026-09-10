/// Small formatting/comparison helpers duplicated (by convention)
/// across several screen files before this promotion — see each symbol's
/// doc comment for exactly which call sites it replaces. Value transforms,
/// not widgets (see `widgets/back_chevron.dart`/`widgets/preview_banner.
/// dart` for the promoted small widgets): l'unica dipendenza è
/// [AppLocalizations], la tabella di copy, che [dayTabLabels] legge per non
/// tenere i giorni della settimana in una `const` inglese (N20).
library;

import 'dart:ui' show Locale;

import 'package:intl/intl.dart';

import '../../domain/time_format.dart';
import '../../l10n/app_localizations.dart';

/// m/s → nodi (1 m/s = 1.9438444924 kt). Promoted from 4 duplicated private
/// `_msToKt` constants of the same value (`data/session_providers.dart`,
/// `screens/home/home_screen.dart`, `screens/session/session_detail_screen.
/// dart`, `screens/session/jump_replay_screen.dart`).
const double kMsToKt = 1.9438444924;

/// Locale-aware date/number formatting for the UI (E7.2). Every date
/// helper returns the mono-caption uppercase form the screens render
/// (`VENERDÌ 4 SETTEMBRE`, `SEP 4`, `SETTEMBRE 2026`). Measured numerals
/// (`8.42`, `24.8`) are NOT routed through here on purpose: ui-spec §1.4
/// fixes them to `.` decimal, tabular mono, in every language.
abstract final class KiteFormat {
  static String _tag(Locale locale) => locale.toLanguageTag();

  /// Home greeting caption — `MONDAY, AUGUST 3` (en) / `LUNEDÌ 3 AGOSTO` (it).
  static String dateHeader(Locale locale, DateTime d) =>
      DateFormat.MMMMEEEEd(_tag(locale)).format(d).toUpperCase();

  /// History month group — `SEPTEMBER 2026` / `SETTEMBRE 2026`.
  static String monthYear(Locale locale, DateTime d) =>
      DateFormat.yMMMM(_tag(locale)).format(d).toUpperCase();

  /// Session row/caption — `SEP 4` (en) / `4 SET` (it).
  static String dayMonth(Locale locale, DateTime d) =>
      _stripDots(DateFormat.MMMd(_tag(locale)).format(d)).toUpperCase();

  /// Histogram bucket — `SEP` / `SET` (intl's Italian abbreviations carry a
  /// trailing `.`, which the 3-letter mono column has no room for).
  static String monthAbbrev(Locale locale, DateTime d) =>
      _stripDots(DateFormat.MMM(_tag(locale)).format(d)).toUpperCase();

  /// `JULY` / `LUGLIO` — nome esteso di un mese dato il suo numero 1-12
  /// (E10.6: `spot_stats.best_month` arriva dal server come `smallint`, senza
  /// lingua). Fuori range restituisce `null`: nessun mese inventato.
  static String? monthName(Locale locale, int month) {
    if (month < 1 || month > 12) return null;
    return DateFormat.MMMM(_tag(locale)).format(DateTime(2000, month)).toUpperCase();
  }

  /// `SUN` / `DOM` — abbreviazione del giorno, 3 lettere maiuscole, senza il
  /// punto che intl aggiunge in italiano (la colonna mono non ha spazio).
  static String weekdayAbbrev(Locale locale, DateTime d) =>
      _stripDots(DateFormat.E(_tag(locale)).format(d)).toUpperCase();

  /// `15:07` — see [formatHm24].
  static String hm(DateTime t) => formatHm24(t);

  /// `4,99 €` (it) / `€4.99` (en); whole amounts without decimals. Mock
  /// paywall only — E10 replaces the call sites with `ProductDetails.price`,
  /// which StoreKit already localises.
  static String euro(Locale locale, double value) {
    final bool isWhole = value == value.roundToDouble();
    return NumberFormat.currency(
      locale: _tag(locale),
      symbol: '€',
      decimalDigits: isWhole ? 0 : 2,
    ).format(value).trim();
  }

  static String _stripDots(String s) => s.replaceAll('.', '');
}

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

/// Etichette delle tab giorno del forecast: i bucket di `WeatherSnapshot`
/// sono relativi (oggi/+1/+2), quindi le etichette lo sono anch'esse — mai
/// "TUE/WED" fissi (A24) e mai in inglese con app in italiano (N20).
/// [today] è la mezzanotte locale del bucket 0.
List<String> dayTabLabels(AppLocalizations l10n, Locale locale, DateTime today) {
  final DateTime dayAfter = DateTime(today.year, today.month, today.day + 2);
  return [l10n.spotDayToday, l10n.spotDayTomorrow, KiteFormat.weekdayAbbrev(locale, dayAfter)];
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
