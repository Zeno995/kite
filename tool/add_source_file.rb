#!/usr/bin/env ruby
# Registra un file sorgente in un target del Runner.xcodeproj (i file .swift
# fuori dal package KiteWatchCore non sono raccolti automaticamente).
# Uso: ruby tool/add_source_file.rb <target> <gruppo/sotto/gruppo> <path relativo a ios/>
#   es. ruby tool/add_source_file.rb KiteWatch KiteWatch/Sensors KiteWatch/Sensors/Foo.swift
#       ruby tool/add_source_file.rb Runner Runner Runner/WatchInbox.swift
# Idempotente: se il file è già nel target non fa nulla.
require 'xcodeproj'

target_name, group_path, file_path = ARGV
abort('uso: add_source_file.rb <target> <gruppo> <path>') unless file_path

proj = Xcodeproj::Project.open('ios/Runner.xcodeproj')
target = proj.targets.find { |t| t.name == target_name } or abort("target #{target_name} non trovato")
group = proj.main_group.find_subpath(group_path, true)
group.set_source_tree('<group>')
basename = File.basename(file_path)
if target.source_build_phase.files_references.any? { |r| r.display_name == basename }
  puts "già presente: #{basename}"
  exit 0
end
ref = group.files.find { |f| f.display_name == basename } || group.new_file(basename)
target.add_file_references([ref])
proj.save
puts "OK: #{file_path} → #{target_name}"
