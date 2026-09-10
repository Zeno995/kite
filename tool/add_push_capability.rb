#!/usr/bin/env ruby
# Capability Push Notifications sul target Runner (E10.7).
#
# Due file di entitlements invece di uno: `aps-environment` deve valere
# `development` per i build firmati con un provisioning di sviluppo e
# `production` per quelli App Store/Ad Hoc. Un solo file costringerebbe a
# cambiarlo a mano prima di ogni archive (e a dimenticarselo).
#
# Stesso stile di tool/add_entitlements.rb: apre il progetto con xcodeproj,
# scrive CODE_SIGN_ENTITLEMENTS per configurazione, salva. Il *contenuto*
# dei plist e' versionato (ios/Runner/Runner.entitlements e
# ios/Runner/RunnerRelease.entitlements), qui si scrive solo il wiring, con
# la gem `plist` per la chiave aps-environment del file di debug.
# Idempotente: rieseguirlo e' un no-op.
# Uso: ruby tool/add_push_capability.rb   (dalla root del repo)
require 'xcodeproj'
begin
  require 'plist'
rescue LoadError
  abort("gem 'plist' non trovata — installa con: gem install plist")
end

PROJ_PATH = 'ios/Runner.xcodeproj'
DEBUG_ENTITLEMENTS = 'Runner/Runner.entitlements'
RELEASE_ENTITLEMENTS = 'Runner/RunnerRelease.entitlements'

abort("#{PROJ_PATH} non trovato: eseguire dalla root del repo") unless File.directory?(PROJ_PATH)
[DEBUG_ENTITLEMENTS, RELEASE_ENTITLEMENTS].each do |rel|
  abort("file mancante: ios/#{rel}") unless File.exist?(File.join('ios', rel))
end

# aps-environment=development nel file di debug (il file di release e'
# versionato gia' con `production`).
debug_path = File.join('ios', DEBUG_ENTITLEMENTS)
debug = Plist.parse_xml(debug_path)
debug['aps-environment'] = 'development'
Plist::Emit.save_plist(debug, debug_path)

proj = Xcodeproj::Project.open(PROJ_PATH)
runner = proj.targets.find { |t| t.name == 'Runner' }
abort('Runner non trovato') unless runner

runner.build_configurations.each do |cfg|
  cfg.build_settings['CODE_SIGN_ENTITLEMENTS'] =
    cfg.name == 'Release' ? RELEASE_ENTITLEMENTS : DEBUG_ENTITLEMENTS
end

runner_group = proj.main_group.groups.find { |g| g.display_name == 'Runner' }
if runner_group && !runner_group.files.any? { |f| f.path == 'RunnerRelease.entitlements' }
  runner_group.new_file('RunnerRelease.entitlements')
end

proj.save

puts 'OK: aps-environment development/production e CODE_SIGN_ENTITLEMENTS per configurazione'
