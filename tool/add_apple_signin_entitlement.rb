#!/usr/bin/env ruby
# Aggiunge la capability "Sign in with Apple"
# (com.apple.developer.applesignin = ["Default"]) all'entitlements file di
# Runner (T8 — fase 2).
#
# Non tocca build settings Xcode: CODE_SIGN_ENTITLEMENTS punta già a
# Runner/Runner.entitlements per Debug/Release/Profile (impostato da
# tool/add_entitlements.rb in fase 1b) — questo script scrive solo il
# *contenuto* del plist, stesso file che oggi ha già a mano
# com.apple.developer.healthkit = true. Usa la gem `plist` (read-modify-write
# round trip) invece di un regex sul XML per restare corretto anche quando
# l'entitlements file guadagnerà altre chiavi in futuro.
#
# Idempotente: rieseguirlo con lo stesso valore è un no-op innocuo, safe da
# rieseguire quante volte serve.
# Uso: ruby tool/add_apple_signin_entitlement.rb   (dalla root del repo)
begin
  require 'plist'
rescue LoadError
  abort("gem 'plist' non trovata — installa con: gem install plist")
end

RUNNER_ENTITLEMENTS = 'ios/Runner/Runner.entitlements'

abort("#{RUNNER_ENTITLEMENTS} non trovato: eseguire dalla root del repo") unless File.exist?(RUNNER_ENTITLEMENTS)

entitlements = Plist.parse_xml(RUNNER_ENTITLEMENTS)
entitlements['com.apple.developer.applesignin'] = ['Default']
Plist::Emit.save_plist(entitlements, RUNNER_ENTITLEMENTS)

puts 'OK: com.apple.developer.applesignin = ["Default"] impostato su Runner.entitlements'
