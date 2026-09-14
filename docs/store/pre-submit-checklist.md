# Checklist pre-submit

Da percorrere per intero prima di premere *Add for Review*. Ogni voce ha un
comando o un posto preciso dove guardare: se non è verificabile, non è una
voce di questa lista.

## Build

- [ ] `flutter analyze` senza issue e `flutter test` verde sul commit che si invia
- [ ] `./scripts/deploy_testflight.sh --validate-only` termina con `archive valido`
- [ ] Il build number della IPA è maggiore di ogni build già caricata (lo garantisce `next_build_number`, si verifica in App Store Connect → TestFlight)
- [ ] La watch app è dentro l'IPA e ha lo stesso `CFBundleVersion` dell'host (lo dice `verify_bundle_plists` nel log dello script)
- [ ] La build di TestFlight registra una sessione vera dal watch e la sincronizza sull'iPhone (sul device: `MethodChannelWatchSync` non esiste in simulatore)

## Backend e account

- [ ] `./scripts/check_apple_provider.sh` esce 0 (provider Apple attivo sul progetto live)
- [ ] Login Apple provato sulla build TestFlight, non solo con `flutter run` in debug
- [ ] Cancellazione account provata end-to-end: Profilo → riga dell'account in cima → Elimina account (Edge Function `delete-account`, guideline 5.1.1(v))
- [ ] Account demo di `docs/store/review-notes.md` funzionante, con le sessioni già caricate

## Scheda e materiali

- [ ] `flutter test test/tool/store_listing_test.dart` verde (limiti dei campi e URL)
- [ ] URL legali raggiungibili: `curl -sfI "$(grep '^privacy_url' docs/store/listing.it.md | cut -d'"' -f2)" | head -1`
- [ ] Screenshot iPhone e watch caricati, nell'ordine di `docs/store/screenshots.md`, senza banner ANTEPRIMA
- [ ] Review notes incollate in App Store Connect, credenziali demo nei campi *Sign-in required*
- [ ] Video demo della sessione watch→iPhone allegato — App Store Connect → App Review Information → Attachment
- [ ] Paragrafo Kite Pro in `docs/store/listing.it.md` e `.en.md` presente **solo se** la build contiene davvero gli acquisti

## Dichiarazioni

- [ ] App Privacy compilata e coerente con la privacy policy pubblicata (posizione precisa, dati salute, identificativo, contenuti generati; nessun tracking pubblicitario) — App Store Connect → App Privacy
- [ ] Export compliance dichiarata (`ITSAppUsesNonExemptEncryption`)
- [ ] Prezzi degli abbonamenti a 34,99 €/anno e 4,99 €/mese, con i prodotti in stato *Ready to Submit* — App Store Connect → Subscriptions
- [ ] Contatto di review aggiornato, telefono ed email che qualcuno legge davvero — App Store Connect → App Review Information
