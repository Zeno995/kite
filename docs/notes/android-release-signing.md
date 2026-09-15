# Firma di release Android

Il template Flutter firmava la release con la **debug keystore**
(`android/app/build.gradle.kts:37`, difetti A28/A86): Play Console rifiuta
un bundle così firmato, e un APK distribuito per sideload sarebbe
sovrascrivibile da chiunque ricompili con la debug keystore standard, che il
sistema accetta come stesso autore.

## Una volta sola

```bash
./scripts/android_release_keystore.sh
```

Genera `~/Keys/kite-upload.jks` (RSA 4096, validità ~27 anni) e scrive
`android/key.properties` con permessi 600. Entrambi restano fuori dal
controllo di versione: `android/.gitignore` ignora `key.properties`,
`**/*.jks` e `**/*.keystore`, e un test (`test/tool/release_config_test.dart`)
verifica che git non ne tracci nessuno.

## Backup, subito

Copia keystore e password nel password manager **e** su un supporto offline.
È l'unico artefatto di questo repo che non si può rigenerare: un keystore di
upload perduto blocca ogni aggiornamento futuro dell'app su Play Console
finché il supporto Google non interviene.

## Cosa succede senza key.properties

La build di release si ferma prima di iniziare:

```
Build di release senza firma: manca android/key.properties.
```

È voluto: meglio un errore in un secondo che un artefatto firmato male
scoperto al primo upload. `flutter run` e le build di debug non sono toccate.

## Verifica

```bash
flutter build appbundle --release --dart-define-from-file=.env.app
jarsigner -verify -verbose -certs build/app/outputs/bundle/release/app-release.aab | head -20
```

L'output non deve nominare `CN=Android Debug`.

## Play App Signing

Su Play Console conviene attivare Play App Signing: la chiave di upload
generata qui firma solo l'upload, Google ri-firma con la chiave di
distribuzione. In quel caso una chiave di upload compromessa si può
sostituire dal dashboard — la chiave di distribuzione no.
