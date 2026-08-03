# Prompt per claude design (incollare così com'è)

Design the complete UI/UX for **"Kite"** (working name) — an iOS + Apple Watch app for kitesurfers and wingfoilers who want to measure their riding and improve. Think "Strava × WOO, but watch-first, wingfoil-native and with an AI coach".

## Positioning & audience

Intermediate riders (25-45) who session regularly and want proof of progress. They currently juggle WOO (hardware sensor, unreliable app), Surfr (watch tracking paywalled), Windy (forecast only). Our brand promise: pro-level precision from the Watch alone, total reliability (never lose a session), honest freemium.

## Key experiences the design must showcase

- Jump replay: height, airtime, landing quality — the hero moment of every session
- Wingfoil-native metrics: foil time, pump rate, tack/gybe success rate, VMG
- AI Coach (premium): personalized advice, detected mistakes, progression trends
- Community: session feed, spot groups, multi-metric leaderboards (jumps, speed, airtime, pump)
- Per-spot wind forecast and "best time to go"

## iPhone screens (Flutter, Material 3 heavily custom-themed)

1. Onboarding: sport (kite/wing/both), level, home spot, permissions
2. Home dashboard: wind now at favorite spots, last session recap, progression snapshot
3. Session detail: map with track, jump cards with replay, speed/foil metrics, conditions, gear used
4. History + stat trends (charts)
5. Community feed + post detail (reactions, comments)
6. Leaderboards with filters (spot / metric / period)
7. Spot page: forecast, best periods, group, recent community sessions
8. AI Coach: insight cards + conversational view
9. Gear quiver (kites/wings/boards, usage stats)
10. Profile + settings
11. Paywall: soft, value-based — core tracking is free forever, say it proudly

## Apple Watch screens (SwiftUI, Watch Ultra first)

- Pre-session: sport pick, GPS lock status
- In-session: glanceable metrics, huge tap targets (wet hands), water-lock aware
- Instant jump feedback right after landing (height + airtime, <1s)
- Session-end summary

## UX constraints (from market research)

- Outdoor sunlight legibility: high contrast; design light AND dark
- Wet hands / gloves: large touch targets, near-zero typing
- One-handed use at the beach
- Trust: show measurement tolerance openly; no aggressive paywall patterns
- IT + EN localization — allow room for longer strings

## Deliverables

1. First: 2-3 distinct visual directions (e.g. technical-precision / ocean-energy / minimal-pro) as moodboards + one key screen each. Wait for my pick.
2. Then: full design system — color tokens (light+dark), type scale, spacing, iconography, component library (metric tiles, charts, jump cards, map overlays, feed cards).
3. All screens above as high-fidelity mockups (iPhone 16 Pro + Watch Ultra frames).
4. Motion notes: jump replay animation, live metric transitions, celebration on new personal best.
