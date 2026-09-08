#!/usr/bin/env ruby
# Registra nel Runner.xcodeproj le risorse di localizzazione (E7.6/E7.7):
# - knownRegions += it
# - ios/Runner/{en,it}.lproj/InfoPlist.strings  → target Runner (variant group)
# - ios/KiteWatch/{en,it}.lproj/InfoPlist.strings → target KiteWatch
# - ios/KiteWatch/Localizable.xcstrings          → target KiteWatch (se esiste)
# Idempotente: salta ciò che è già registrato. Uso: ruby tool/add_l10n_resources.rb
require 'xcodeproj'

PROJ_PATH = 'ios/Runner.xcodeproj'
LANGS = %w[en it].freeze

proj = Xcodeproj::Project.open(PROJ_PATH)
# Xcode tiene sempre "Base" per ultimo in knownRegions: unione poi
# riaccodiamo Base così l'ordine resta (en, it, Base) invece di
# (en, Base, it) che `|=` produrrebbe partendo dal progetto Flutter stock.
regions = (proj.root_object.known_regions - ['Base']) | LANGS
regions << 'Base'
proj.root_object.known_regions = regions

def variant_group(proj, target, dir, basename)
  group = proj.main_group.find_subpath(dir, true)
  existing = group.children.find { |c| c.is_a?(Xcodeproj::Project::Object::PBXVariantGroup) && c.name == basename }
  return existing if existing

  vg = group.new_variant_group(basename)
  LANGS.each do |lang|
    path = "#{lang}.lproj/#{basename}"
    abort("manca ios/#{dir}/#{path}") unless File.exist?("ios/#{dir}/#{path}")
    ref = vg.new_reference(path)
    ref.name = lang
  end
  target.resources_build_phase.add_file_reference(vg, true)
  vg
end

runner = proj.targets.find { |t| t.name == 'Runner' } or abort('target Runner assente')
watch = proj.targets.find { |t| t.name == 'KiteWatch' } or abort('target KiteWatch assente (ruby tool/add_watch_target.rb)')

variant_group(proj, runner, 'Runner', 'InfoPlist.strings')
variant_group(proj, watch, 'KiteWatch', 'InfoPlist.strings')

xcstrings = 'ios/KiteWatch/Localizable.xcstrings'
if File.exist?(xcstrings)
  group = proj.main_group.find_subpath('KiteWatch', true)
  ref = group.files.find { |f| f.display_name == 'Localizable.xcstrings' } || group.new_file('Localizable.xcstrings')
  already = watch.resources_build_phase.files_references.include?(ref)
  watch.resources_build_phase.add_file_reference(ref, true) unless already
end

proj.save
puts 'ok'
