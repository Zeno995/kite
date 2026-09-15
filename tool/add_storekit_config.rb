#!/usr/bin/env ruby
# Registra ios/Kite.storekit nel Runner.xcodeproj e lo collega allo scheme
# Runner (LaunchAction -> StoreKitConfigurationFileReference), così
# `flutter run` sul simulatore usa lo store locale invece di StoreKit
# reale. Non tocca gli scheme di release: la configurazione StoreKit è
# ignorata dai build di distribuzione (Xcode la applica solo al Run).
# Idempotente: rieseguirlo non duplica né il file reference né l'elemento
# nello scheme.
#
# Lo scheme è modificato testualmente, non riserializzato: REXML (sia
# `doc.write`, sia `Formatters::Pretty`) riscrive l'intero file — virgolette
# singole, attributi su una riga, in `doc.write` anche riordinati in ordine
# alfabetico — trasformando un'aggiunta di 4 righe in un diff di oltre 100 e
# in una fonte di churn a ogni apertura di Xcode. Qui si inserisce il solo
# elemento mancante nello stile che Xcode stesso scrive, e si rilegge il
# risultato con REXML per verificare che sia ancora XML valido.
# Uso: ruby tool/add_storekit_config.rb   (dalla root del repo)
require 'xcodeproj'
require 'rexml/document'

PROJ_PATH = 'ios/Runner.xcodeproj'
SCHEME_PATH = 'ios/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme'
STOREKIT_FILE = 'Kite.storekit'
IDENTIFIER = "../../../#{STOREKIT_FILE}".freeze

abort("#{PROJ_PATH} non trovato: eseguire dalla root del repo") unless File.directory?(PROJ_PATH)
abort("ios/#{STOREKIT_FILE} non trovato") unless File.exist?(File.join('ios', STOREKIT_FILE))
abort("#{SCHEME_PATH} non trovato") unless File.exist?(SCHEME_PATH)

proj = Xcodeproj::Project.open(PROJ_PATH)
group = proj.main_group
unless group.files.any? { |f| f.path == STOREKIT_FILE }
  group.new_file(STOREKIT_FILE)
  puts "aggiunto file reference #{STOREKIT_FILE}"
end
proj.save

scheme = File.read(SCHEME_PATH)
# Rientro di 6 spazi e attributo su riga propria: la forma che Xcode stesso
# scrive per i figli di LaunchAction.
element = [
  '      <StoreKitConfigurationFileReference',
  %(         identifier = "#{IDENTIFIER}">),
  '      </StoreKitConfigurationFileReference>',
  ''
].join("\n")

existing = /[ \t]*<StoreKitConfigurationFileReference\b.*?(?:\/>|<\/StoreKitConfigurationFileReference>)\n/m
if scheme.match?(existing)
  scheme = scheme.sub(existing, element)
else
  closing = "   </LaunchAction>\n"
  abort('LaunchAction non trovata nello scheme Runner') unless scheme.include?(closing)
  scheme = scheme.sub(closing, "#{element}#{closing}")
end

# Rilettura di controllo: XML valido e riferimento agganciato alla LaunchAction.
doc = REXML::Document.new(scheme)
ref = REXML::XPath.first(doc, '//LaunchAction/StoreKitConfigurationFileReference')
abort('lo scheme prodotto non contiene StoreKitConfigurationFileReference nella LaunchAction') if ref.nil?
abort("identifier inatteso: #{ref.attributes['identifier']}") if ref.attributes['identifier'] != IDENTIFIER

File.write(SCHEME_PATH, scheme)
puts "scheme Runner: StoreKitConfigurationFileReference -> #{STOREKIT_FILE}"
