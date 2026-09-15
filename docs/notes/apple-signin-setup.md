# Sign in with Apple — cosa deve essere acceso, e dove

Il codice è completo da fase 2 (`lib/data/remote/auth_repository.dart`,
entitlement `com.apple.developer.applesignin` nel progetto, verificato dal
preflight di `scripts/deploy_adhoc.sh`). Quello che manca vive **fuori dal
repo**, in due dashboard.

## 1. Developer Portal — capability sull'App ID

https://developer.apple.com/account/resources/identifiers/list → App ID
`com.enzocorsiero.kite` → capability **Sign in with Apple** attiva (già a
posto secondo `DEPLOY.md`, sezione "Prima volta"). Il watch (`…watchkitapp`)
non ne ha bisogno: il login avviene solo sull'iPhone.

## 2. Dashboard Supabase — provider (il passo mancante)

Progetto `xwjmljzunlhhexthtsuf` → **Authentication → Sign In / Providers →
Apple**:

- *Enable Sign in with Apple*: **ON**
- *Authorized Client IDs*: `com.enzocorsiero.kite`
- *Secret Key (for OAuth)* e *Services ID*: **lasciare vuoti**. Kite usa il
  flusso nativo `signInWithIdToken`: GoTrue verifica la firma del token con
  le chiavi pubbliche Apple e controlla che l'`aud` sia in Authorized Client
  IDs. Secret e Services ID servono al solo flusso web OAuth.

`supabase/config.toml` contiene gli stessi valori (`enabled = true`,
`client_id = "com.enzocorsiero.kite"`) perché serve allo stack locale e
perché un eventuale `supabase config push` non deve rispegnere il provider.
La riga `secret = "env(SUPABASE_AUTH_EXTERNAL_APPLE_SECRET)"` richiede la
variabile in `.env` (vedi `.env.example`): in locale il valore non viene
usato dal flusso nativo.

## 3. Verifica

```bash
./scripts/check_apple_provider.sh
```

Legge `SUPABASE_URL`/`SUPABASE_ANON_KEY` da `.env.app` e interroga
`/auth/v1/settings`, che espone `external.apple`. Exit 0 = attivo, 1 =
spento (con i passi da fare), 2 = verifica non eseguibile.

## Sintomi quando è spento

L'app non distingue "provider spento" da "rete assente": lo sheet mostra
`Accesso non riuscito.` (`lib/ui/foundation/widgets/login_sheet.dart:30`).
Nei log Supabase (Authentication → Logs) compare invece
`Unsupported provider: provider is not enabled`. Se il login fallisce
**dopo** aver acceso il provider, il sospetto successivo è l'`aud` del
token: deve coincidere esattamente con `com.enzocorsiero.kite`.
