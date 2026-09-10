#!/usr/bin/env ruby
# Registra i due PrivacyInfo.xcprivacy nelle Resources dei target Runner e
# KiteWatch (senza, il file resta nel repo ma non entra nel bundle e il
# Privacy Report di Xcode continua a essere vuoto). Idempotente: rieseguirlo
# non duplica nulla. Uso: ruby tool/add_privacy_manifests.rb
# Stesso stile di tool/add_l10n_resources.rb (gem xcodeproj già richiesta da
# tool/add_watch_target.rb).
require 'xcodeproj'

PROJ_PATH = 'ios/Runner.xcodeproj'
MANIFEST = 'PrivacyInfo.xcprivacy'

proj = Xcodeproj::Project.open(PROJ_PATH)

def add_manifest(proj, target, dir)
  abort("manca ios/#{dir}/#{MANIFEST}") unless File.exist?("ios/#{dir}/#{MANIFEST}")
  group = proj.main_group.find_subpath(dir, true)
  ref = group.files.find { |f| f.display_name == MANIFEST } || group.new_file(MANIFEST)
  return if target.resources_build_phase.files_references.include?(ref)

  target.resources_build_phase.add_file_reference(ref, true)
end

runner = proj.targets.find { |t| t.name == 'Runner' } or abort('target Runner assente')
watch = proj.targets.find { |t| t.name == 'KiteWatch' } or abort('target KiteWatch assente (ruby tool/add_watch_target.rb)')

add_manifest(proj, runner, 'Runner')
add_manifest(proj, watch, 'KiteWatch')

proj.save
puts 'ok'
