#!/usr/bin/env ruby
# Aggiunge il target watchOS di unit test "KiteWatchTests" al Runner.xcodeproj
# e lo inserisce nei <Testables> dello scheme KiteWatch (N5: oggi lo scheme
# non ha alcun test target e la logica del polso non è esercitabile senza
# device). Idempotente: abortisce se il target esiste già.
# Uso: ruby tool/add_watch_test_target.rb   (dalla root del repo)
require 'xcodeproj'

PROJ_PATH = 'ios/Runner.xcodeproj'
NAME = 'KiteWatchTests'
HOST = 'KiteWatch'

proj = Xcodeproj::Project.open(PROJ_PATH)
abort('target già esistente') if proj.targets.any? { |t| t.name == NAME }
host = proj.targets.find { |t| t.name == HOST } or abort("target #{HOST} non trovato")

tests = proj.new_target(:unit_test_bundle, NAME, :watchos, '10.0')
tests.build_configurations.each do |cfg|
  s = cfg.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.enzocorsiero.kite.watchkitapp.tests'
  s['SDKROOT'] = 'watchos'
  # Senza questo il bundle si chiamerebbe ".xctest": le config di progetto non
  # definiscono PRODUCT_NAME (stessa aggiunta di tool/add_watch_target.rb).
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  # Stessa ragione del target app: le config Profile/Release di progetto
  # impongono SUPPORTED_PLATFORMS = iphoneos e il target la erediterebbe.
  s['SUPPORTED_PLATFORMS'] = 'watchos watchsimulator'
  s['TARGETED_DEVICE_FAMILY'] = '4'
  s['SWIFT_VERSION'] = '5.0'
  s['GENERATE_INFOPLIST_FILE'] = 'YES'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  # `@testable import KiteWatch` richiede host + bundle loader.
  s['TEST_HOST'] = "$(BUILT_PRODUCTS_DIR)/#{HOST}.app/#{HOST}"
  s['BUNDLE_LOADER'] = '$(TEST_HOST)'
end

group = proj.main_group.new_group(NAME, NAME)
Dir.glob("ios/#{NAME}/*.swift").sort.each do |path|
  tests.add_file_references([group.new_file(File.basename(path))])
end

dep = proj.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
dep.product_name = 'KiteWatchCore'
tests.package_product_dependencies << dep
tests.add_dependency(host)
proj.save

scheme_path = File.join(Xcodeproj::XCScheme.shared_data_dir(PROJ_PATH).to_s, "#{HOST}.xcscheme")
scheme = Xcodeproj::XCScheme.new(scheme_path)
scheme.add_test_target(tests)
scheme.save_as(PROJ_PATH, HOST, true)

puts "OK: target #{NAME} + Testables in #{HOST}.xcscheme"
