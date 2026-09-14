# App Store listing — English (U.S.)

Fields for App Store Connect → the app → Distribution → *English (U.S.)*.
Lengths are checked by `test/tool/store_listing_test.dart`.

```yaml
name: "Kite — Kitesurf & Wing"
subtitle: "Sessions, wind and progress"
promotional_text: "Press Start on your wrist and go: speed, jumps and the GPS track of your session are on your iPhone the moment you come out."
keywords: "kite,kitesurf,wingfoil,wing,foil,wind,weather,gps,speed,jumps,airtime,spot,tracker,surf"
category_primary: "Health & Fitness"
category_secondary: "Sports"
age_rating: "4+"
primary_language: "English (U.S.)"
support_url: "https://enzocorsiero.github.io/kite/legal/support.html"
marketing_url: "https://enzocorsiero.github.io/kite/legal"
privacy_url: "https://enzocorsiero.github.io/kite/legal/privacy.html"
copyright: "2026 Enzo Corsiero"
```

## Description

Kite turns every kitesurf and wing foil session into numbers you can look
at the same evening.

AN APPLE WATCH IS REQUIRED FOR TRACKING
Recording starts on the watch: press Start on your wrist, leave the iPhone
in your bag and hit the water. When you come back, the session is already
on your phone. Without a paired Apple Watch the app cannot record anything —
everything else (history, community, weather) still works.

ON THE WATER
• Live, top and average speed
• Distance and actual riding time
• Jumps: height and airtime, from the watch barometer and accelerometer
• Heart rate, saved as a workout in Health

AFTER THE SESSION
• GPS track on the map, coloured by speed, with jumps marked
• Full history, available offline
• Replay of every jump: the altitude arc, scrubbable frame by frame
• Session-to-session comparison and progress over time
• Spot wind and weather, before and after

COMMUNITY
Publish a session, follow other riders, check your spot leaderboards.
Tracking and reviewing your own sessions needs no account: signing in is
only for the social part.

FREE, REALLY
Tracking, history, map, community and basic weather cost nothing, with no
cap on sessions.

KITE PRO (optional)
Personal coach on your own metrics, advanced trends, spot intelligence and
wind alerts. 4,99 € per month or 34,99 € per year, with automatic renewal:
cancel any time from your Apple ID settings.

Your location and health data stay yours: no ads, no profiling, no selling
to third parties.

## What's new

First public release of Kite.

## Notes

- Remove the KITE PRO paragraph if the submitted build does not include the
  in-app purchases yet, and check every feature it lists against the build
  being submitted: describing features that are not there is a 2.3.1
  rejection. GPX export is deliberately not listed: it only exists in the
  paywall copy (`lib/ui/screens/paywall/paywall_screen.dart`) and in the
  ARB files, not in `lib/`. Add it here only once the feature ships.
