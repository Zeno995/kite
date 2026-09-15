# Scheda App Store — italiano (lingua principale)

Campi da incollare in App Store Connect → l'app → Distribution →
*App Information* e *Italian (Italy)*. I limiti di lunghezza li verifica
`test/tool/store_listing_test.dart`: se una modifica sfora, il test lo dice
qui e non App Store Connect il giorno della submission.

```yaml
name: "Kite — Kitesurf & Wing"
subtitle: "Sessioni, vento e progressi"
promotional_text: "Premi Start sul polso e vai in acqua: velocità, salti e traccia GPS della sessione ti aspettano sull’iPhone appena esci."
keywords: "kite,kitesurf,wingfoil,wing,foil,vento,meteo,gps,velocita,salti,airtime,spot,tracker,surf"
category_primary: "Health & Fitness"
category_secondary: "Sports"
age_rating: "4+"
primary_language: "Italian (Italy)"
support_url: "https://enzocorsiero.github.io/kite/legal/support.html"
marketing_url: "https://enzocorsiero.github.io/kite/legal"
privacy_url: "https://enzocorsiero.github.io/kite/legal/privacy.html"
copyright: "2026 Enzo Corsiero"
```

(Se `LegalUrls.baseUrl` cambia — dominio proprio invece di GitHub Pages —
questi tre URL vanno riallineati: il test li confronta uno per uno.)

## Descrizione

Kite trasforma ogni sessione di kitesurf e wing foil in numeri che puoi
guardare la sera stessa.

PER REGISTRARE SERVE UN APPLE WATCH
Il tracking parte dall'orologio: premi Start sul polso, lascia l'iPhone nel
borsone e vai in acqua. Quando torni, la sessione è già sul telefono. Senza
un Apple Watch abbinato l'app non può registrare nulla — il resto (storico,
community, meteo) funziona lo stesso.

IN ACQUA
• Velocità istantanea, massima e media
• Distanza e tempo effettivo di navigazione
• Salti: altezza e airtime, da barometro e accelerometro del watch
• Frequenza cardiaca, salvata come allenamento in Salute

DOPO LA SESSIONE
• Traccia GPS sulla mappa, colorata per velocità, con i salti segnati
• Storico completo, disponibile anche offline
• Replay di ogni salto: l'arco della quota, scorrevole fotogramma per
  fotogramma
• Confronto fra sessioni e progressi nel tempo
• Vento e meteo dello spot, prima e dopo

COMMUNITY
Pubblica una sessione, segui altri rider, guarda le classifiche del tuo
spot. Tracciare e rivedere le tue sessioni non richiede un account:
l'accesso serve solo per la parte social.

GRATIS SUL SERIO
Tracking, storico, mappa, community e meteo di base non costano nulla e non
hanno limiti di sessioni.

KITE PRO (facoltativo)
Coach personale sulle tue metriche, trend avanzati, spot intelligence e
alert vento. 4,99 € al mese o 34,99 € all'anno, con rinnovo automatico: si
disdice quando si vuole dalle impostazioni dell'Apple ID.

I dati di posizione e salute restano tuoi: nessuna pubblicità, nessuna
profilazione, nessuna vendita a terzi.

## Novità di questa versione

Prima versione pubblica di Kite.

## Note di compilazione

- Il paragrafo KITE PRO va rimosso se la build inviata non contiene ancora
  gli acquisti in-app, e ogni funzione che elenca va verificata nella build
  che si invia: descrivere funzioni assenti è un rifiuto 2.3.1. L'export GPX
  non è elencato apposta: esiste solo nella copy del paywall
  (`lib/ui/screens/paywall/paywall_screen.dart`) e negli ARB, non in `lib/`.
  Va aggiunto qui solo quando la funzione esiste davvero nella build.
- Il nome (30 caratteri) e il sottotitolo (30) sono i due campi che gli
  utenti leggono nei risultati di ricerca: si cambiano solo con una nuova
  versione, non a build già inviata.
