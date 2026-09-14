#!/usr/bin/env ruby
# Aggiunge entitlement HealthKit + permessi runtime (Health/Location/Motion) e
# background mode workout ai target Runner e KiteWatch del Runner.xcodeproj.
# Stesso stile di tool/add_watch_target.rb (apre il progetto con xcodeproj,
# scrive build settings, salva). Verificato con xcodeproj 1.27.0 + Xcode
# 26.5 (spike 2026-08-03).
# Idempotente: risettare gli stessi valori è un no-op innocuo, safe da
# rieseguire quante volte serve.
# Uso: ruby tool/add_entitlements.rb   (dalla root del repo)
require 'xcodeproj'
require 'fileutils'

PROJ_PATH = 'ios/Runner.xcodeproj'
RUNNER_ENTITLEMENTS = 'Runner/Runner.entitlements'
WATCH_ENTITLEMENTS = 'KiteWatch/KiteWatch.entitlements'
WATCH_INFO_PLIST = 'KiteWatch/Info.plist'

HEALTH_SHARE_TEXT =
  'Kite reads your heart rate during sport sessions to show it on the ' \
  'watch and save it with your session.'
HEALTH_UPDATE_TEXT =
  'Kite saves your sport sessions (kite/wing foil) as workouts in Health.'
LOCATION_TEXT =
  'Kite uses your location while the app is open to track speed, ' \
  'distance and route during a sport session.'
# Stringa su una riga sola (non spezzata come le altre *_TEXT sopra): il
# test 'il testo di NSMotionUsageDescription è identico nei due posti' cerca
# questo testo come sottostringa contigua nel sorgente ruby, e uno split con
# continuazione di riga la spezzerebbe in due literal non adiacenti nel file.
MOTION_TEXT = 'Kite uses the barometer and motion sensors to measure jump height and airtime during a session.'

abort("#{PROJ_PATH} non trovato: eseguire dalla root del repo") unless File.directory?(PROJ_PATH)

[File.join('ios', RUNNER_ENTITLEMENTS), File.join('ios', WATCH_ENTITLEMENTS),
 File.join('ios', WATCH_INFO_PLIST)].each do |path|
  abort("file mancante: #{path}") unless File.exist?(path)
end

proj = Xcodeproj::Project.open(PROJ_PATH)

runner = proj.targets.find { |t| t.name == 'Runner' }
watch = proj.targets.find { |t| t.name == 'KiteWatch' }
abort('Runner non trovato') unless runner
abort('KiteWatch non trovato') unless watch

runner.build_configurations.each do |cfg|
  cfg.build_settings['CODE_SIGN_ENTITLEMENTS'] = RUNNER_ENTITLEMENTS
end

watch.build_configurations.each do |cfg|
  s = cfg.build_settings
  s['CODE_SIGN_ENTITLEMENTS'] = WATCH_ENTITLEMENTS
  s['INFOPLIST_KEY_NSHealthShareUsageDescription'] = HEALTH_SHARE_TEXT
  s['INFOPLIST_KEY_NSHealthUpdateUsageDescription'] = HEALTH_UPDATE_TEXT
  s['INFOPLIST_KEY_NSLocationWhenInUseUsageDescription'] = LOCATION_TEXT
  # CMAltimeter e CMMotionManager senza questa chiave: SIGABRT al primo
  # Start, sul device e solo lì (in simulatore i sensori non partono).
  s['INFOPLIST_KEY_NSMotionUsageDescription'] = MOTION_TEXT
  # WKBackgroundModes NON ha un mapping INFOPLIST_KEY_ (verificato
  # empiricamente: con GENERATE_INFOPLIST_FILE=YES e solo
  # INFOPLIST_KEY_WKBackgroundModes impostato, la chiave sparisce dal plist
  # generato — a differenza delle tre INFOPLIST_KEY_NSHealth*/NSLocation*
  # sopra, che sono chiavi scalari note e passano). Le chiavi array-valued
  # non coperte richiedono un Info.plist fisico referenziato via
  # INFOPLIST_FILE; con GENERATE_INFOPLIST_FILE=YES ancora YES, Xcode
  # fonde quel file fisico con tutte le INFOPLIST_KEY_* generate (stesso
  # test empirico: le chiavi sopra restano nel plist finale insieme a
  # WKBackgroundModes come array) — nessuna migrazione delle chiavi
  # esistenti necessaria. Vedi ios/KiteWatch/Info.plist.
  s['GENERATE_INFOPLIST_FILE'] = 'YES'
  s['INFOPLIST_FILE'] = WATCH_INFO_PLIST
end

# Riferimenti nel navigator (comodità di editing in Xcode, non necessari al
# build: CODE_SIGN_ENTITLEMENTS punta comunque al path su disco). Aggiunti
# solo se non già presenti, per restare idempotente.
runner_group = proj.main_group.groups.find { |g| g.display_name == 'Runner' }
watch_group = proj.main_group.groups.find { |g| g.display_name == 'KiteWatch' }

if runner_group && !runner_group.files.any? { |f| f.path == 'Runner.entitlements' }
  runner_group.new_file('Runner.entitlements')
end
if watch_group && !watch_group.files.any? { |f| f.path == 'KiteWatch.entitlements' }
  watch_group.new_file('KiteWatch.entitlements')
end
if watch_group && !watch_group.files.any? { |f| f.path == 'Info.plist' }
  watch_group.new_file('Info.plist')
end

proj.save

puts 'OK: entitlements + usage description + background mode impostati su Runner e KiteWatch'
