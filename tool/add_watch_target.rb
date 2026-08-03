#!/usr/bin/env ruby
# Aggiunge il target watchOS "KiteWatch" al Runner.xcodeproj di Flutter,
# collega il package locale KiteWatchCore e genera lo scheme condiviso.
# Verificato con xcodeproj 1.27.0 + Xcode 26.5 (spike 2026-08-03).
# Idempotente: abortisce se il target esiste già.
# Uso: ruby tool/add_watch_target.rb   (dalla root del repo)
require 'xcodeproj'

PROJ_PATH = 'ios/Runner.xcodeproj'
WATCH_NAME = 'KiteWatch'
IOS_BUNDLE = 'com.enzocorsiero.kite'
WATCH_BUNDLE = "#{IOS_BUNDLE}.watchkitapp"
DEPLOYMENT = '10.0'

proj = Xcodeproj::Project.open(PROJ_PATH)

abort('target già esistente') if proj.targets.any? { |t| t.name == WATCH_NAME }

watch = proj.new_target(:application, WATCH_NAME, :watchos, DEPLOYMENT)

watch.build_configurations.each do |cfg|
  s = cfg.build_settings
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['PRODUCT_BUNDLE_IDENTIFIER'] = WATCH_BUNDLE
  s['GENERATE_INFOPLIST_FILE'] = 'YES'
  s['INFOPLIST_KEY_WKApplication'] = 'YES'
  s['INFOPLIST_KEY_WKCompanionAppBundleIdentifier'] = IOS_BUNDLE
  s['INFOPLIST_KEY_CFBundleDisplayName'] = 'Kite'
  s['SWIFT_VERSION'] = '5.0'
  s['CURRENT_PROJECT_VERSION'] = '1'
  s['MARKETING_VERSION'] = '1.0.0'
  s['TARGETED_DEVICE_FAMILY'] = '4'
  s['SDKROOT'] = 'watchos'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['ENABLE_PREVIEWS'] = 'YES'
end

# Gruppo e file sorgente (i .swift devono già esistere in ios/KiteWatch/)
group = proj.main_group.new_group(WATCH_NAME, WATCH_NAME)
Dir.glob("ios/#{WATCH_NAME}/*.swift").sort.each do |path|
  ref = group.new_file(File.basename(path))
  watch.add_file_references([ref])
end

# Package locale KiteWatchCore
pkg = proj.new(Xcodeproj::Project::Object::XCLocalSwiftPackageReference)
pkg.relative_path = 'KiteWatchCore'
proj.root_object.package_references << pkg
dep = proj.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
dep.product_name = 'KiteWatchCore'
watch.package_product_dependencies << dep

# Embed nel Runner iOS
runner = proj.targets.find { |t| t.name == 'Runner' }
abort('Runner non trovato') unless runner
runner.add_dependency(watch)
embed = runner.new_copy_files_build_phase('Embed Watch Content')
embed.dst_subfolder_spec = '16'
embed.dst_path = '$(CONTENTS_FOLDER_PATH)/Watch'
bf = embed.add_file_reference(watch.product_reference)
bf.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }

# La fase va posizionata subito dopo la Resources phase (come fa la GUI di
# Xcode), non in coda: se resta ultima finisce dopo "Thin Binary" di Flutter
# e crea un ciclo di dipendenze in Runner.
resources_idx = runner.build_phases.index { |p| p.isa == 'PBXResourcesBuildPhase' }
runner.build_phases.delete(embed)
runner.build_phases.insert(resources_idx + 1, embed)

proj.save

# Scheme condiviso (necessario: i build via -target non risolvono i package SwiftPM)
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(watch)
scheme.save_as(PROJ_PATH, WATCH_NAME, true)

puts "OK: target #{WATCH_NAME} + package + scheme"
