# Review notes — testo da incollare in App Store Connect

Il campo *App Review Information → Notes* accetta testo semplice. Qui sotto
c'è la versione da copiare (in inglese: la legge il revisore). Le
credenziali dell'account demo **non stanno in questo file**: il repo è
pubblico. Si incollano nei campi *Sign-in required → User name / Password*
e vivono nel password manager.

---

Kite is a session tracker for kitesurfing and wing foiling.

IMPORTANT — HOW TRACKING WORKS
Sessions are recorded by the Apple Watch app, not by the iPhone. The rider
presses Start on the watch, leaves the phone on the beach and rides; the
watch records GPS, barometer, motion and heart rate, and transfers the
session to the iPhone over WatchConnectivity when the app is reachable. On
an iPhone with no paired Apple Watch, the History and Home screens are
empty by design — there is no way to create a session from the phone.

HOW TO REVIEW WITHOUT AN APPLE WATCH
1. Sign in with the demo account provided in the Sign-in required fields.
   It already contains several completed sessions, so History, session
   detail (map, replay, metrics), community feed and leaderboards are all
   populated.
2. The attached demo video shows a full real session: Start on the watch,
   riding, Stop, and the session appearing on the iPhone.

SIGN IN WITH APPLE AND ACCOUNT DELETION
Sign in with Apple is the only sign-in method; it is required only for the
community features. Tracking, history and weather work without an account.
Account deletion is inside the app: Profile tab → the account row at the top
of the screen (it shows the signed-in account) → Delete account, then type
the confirmation word. It removes the account and its content and revokes
the Apple token (guideline 5.1.1(v)).

PERMISSIONS
- Location: requested on the watch, used during a session to compute speed,
  distance and the GPS track. The location background mode keeps the GPS
  running while the watch screen is off; it is not used outside a session.
- HealthKit: heart rate is read during a session and the session is written
  back as a workout. No health data leaves the device except the aggregated
  session metrics the rider chooses to publish.
- Motion: barometer and accelerometer are used to measure jump height and
  airtime.

SUBSCRIPTION
Kite Pro is an auto-renewable subscription (monthly and yearly). Nothing
that exists in the free app is put behind it: tracking, history, community
and basic weather stay free. Sandbox testing works with the account above.

CONTACT
corsiero.enzo@gmail.com — we answer within one working day.

---

## Da preparare prima di incollare (voci [UTENTE])

- Account demo con almeno 5 sessioni pubblicate, di cui una con salti e una
  senza (E13, U10). Le sessioni si creano con il watch reale: il seed di
  sviluppo è disattivato in release (`lib/dev/dev_seed.dart:40`).
- Video demo: registrazione schermo dell'iPhone più ripresa del polso, dal
  tap su Start alla sessione visibile sul telefono. Caricato dove le note lo
  linkano, o allegato in *App Review Information → Attachment*.
- Se la build non contiene ancora gli acquisti in-app, togliere il paragrafo
  SUBSCRIPTION.
