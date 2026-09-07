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

/// [months] calendar months before [from], preserving day-of-month/time-of-
/// day — manual month arithmetic (not `Duration`, months aren't a fixed
/// length) so e.g. "6 months ago" lands on the same day-of-month rather than
/// drifting via an approximate day count. Promoted from
/// `screens/history/history_screen.dart`'s private `_monthsAgo`, which this
/// matches verbatim.
///
/// `screens/gear/gear_screen.dart` had a second, subtly different private
/// `_monthsAgo` that always truncated to the 1st of the resulting month
/// (`DateTime(year, month, 1)`) — that truncation matters there: preserving
/// [from]'s real day-of-month would let a month-end `from` (e.g. the 31st)
/// overflow into the *next* month when the target month is shorter (Dart's
/// `DateTime` normalizes day overflow), silently shifting which calendar
/// month a bucket lands in. Gear's call site now gets the identical result
/// by passing a day-less `from` (`DateTime(now.year, now.month)`, i.e. day
/// 1) into this shared function instead — day 1 never overflows, and the
/// month arithmetic below only ever reads [from]'s year/month, so the
/// computed year/month is unchanged either way.
DateTime monthsAgo(DateTime from, int months) {
  final int totalMonths = from.year * 12 + (from.month - 1) - months;
  final int year = totalMonths ~/ 12;
  final int month = totalMonths % 12 + 1;
  return DateTime(year, month, from.day, from.hour, from.minute, from.second);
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
