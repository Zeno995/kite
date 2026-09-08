/// `HH:mm`, 24h, always — product decision recorded in ui-spec §1.4
/// ("orari"): the mono caption style (`15:00–18:00`, `10:12`) is kept
/// identical across locales; the device 12h/24h setting is deliberately not
/// honoured. Pure Dart so `data/community/weather_providers.dart` (the
/// forecast bars' hour labels) can share it — `data/` never imports `ui/`.
library;

String formatHm24(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
