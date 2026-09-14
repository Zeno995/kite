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
TEAM_ID = '25T7KR6CEZ'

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
  # Versione allineata all'app host: con valori fissi il watch resta indietro
  # a ogni bump del build number e sul polso gira codice vecchio senza dirlo.
  # Richiede il baseConfigurationReference a Flutter/Watch.xcconfig (sotto).
  s['CURRENT_PROJECT_VERSION'] = '$(FLUTTER_BUILD_NUMBER)'
  s['MARKETING_VERSION'] = '$(FLUTTER_BUILD_NAME)'
  s['TARGETED_DEVICE_FAMILY'] = '4'
  s['SDKROOT'] = 'watchos'
  # Le config Profile/Release di progetto impongono SUPPORTED_PLATFORMS =
  # iphoneos e il target watch le eredita: l'archive non risolve WatchKit.
  # Debug non eredita, quindi `flutter run` non mostra mai il problema.
  s['SUPPORTED_PLATFORMS'] = 'watchos watchsimulator'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['ENABLE_PREVIEWS'] = 'YES'
  # Il catalogo di ios/KiteWatch/Assets.xcassets: senza queste due chiavi la
  # watch app si installa senza icona (quadrante con il placeholder grigio) e
  # senza accent color.
  s['ASSETCATALOG_COMPILER_APPICON_NAME'] = 'AppIcon'
  s['ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME'] = 'AccentColor'
  # La watch app è embedded nell'host: non va installata come prodotto a sé.
  s['SKIP_INSTALL'] = 'YES'
  # Solo Release e Profile, come nel pbxproj attuale: in Debug la firma usa
  # l'account attivo in Xcode e la validazione del prodotto rallenta ogni
  # build senza aggiungere nulla.
  unless cfg.name == 'Debug'
    s['DEVELOPMENT_TEAM'] = TEAM_ID
    s['VALIDATE_PRODUCT'] = 'YES'
  end
end

# Watch.xcconfig include Generated.xcconfig, l'unico posto in cui Flutter
# scrive FLUTTER_BUILD_NUMBER/NAME: senza questo base config le due
# variabili non esistono nello scope del target e le versioni sopra
# risolverebbero a stringa vuota.
flutter_group = proj.main_group.find_subpath('Flutter', true)
xcconfig_ref = flutter_group.files.find { |f| f.display_name == 'Watch.xcconfig' } ||
               flutter_group.new_file('Flutter/Watch.xcconfig')
xcconfig_ref.name = 'Watch.xcconfig'
xcconfig_ref.path = 'Flutter/Watch.xcconfig'
watch.build_configurations.each { |cfg| cfg.base_configuration_reference = xcconfig_ref }

# Gruppo e file sorgente (i .swift devono già esistere in ios/KiteWatch/).
# Glob RICORSIVO: 7 dei 9 sorgenti vivono in Sensors/, Views/, Transfer/ e
# con il glob piatto di prima restavano fuori dal target — la build falliva
# su LocationProvider, TransferManager e le tre view.
group = proj.main_group.new_group(WATCH_NAME, WATCH_NAME)
Dir.glob("ios/#{WATCH_NAME}/**/*.swift").sort.each do |path|
  rel = path.sub("ios/#{WATCH_NAME}/", '')
  dest = group
  File.dirname(rel).split('/').each do |segment|
    next if segment == '.'
    dest = dest.groups.find { |g| g.display_name == segment } ||
           dest.new_group(segment, segment)
  end
  ref = dest.new_file(File.basename(path))
  watch.add_file_references([ref])
end

# Catalogo asset nella Resources phase: senza, la build passa e la watch app
# arriva sul polso senza icona.
assets = group.new_file('Assets.xcassets')
watch.resources_build_phase.add_file_reference(assets)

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
