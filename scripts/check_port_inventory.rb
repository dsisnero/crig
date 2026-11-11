#!/usr/bin/env ruby
# frozen_string_literal: true

require "optparse"
require "set"
require "tempfile"
require_relative "parity_inventory_lib"

VALID_STATUS = Set.new(%w[missing in_progress ported partial skipped intentional_divergence]).freeze

options = {
  root_dir: Dir.pwd,
  manifest: nil,
  source_path: ENV["PORT_SOURCE_DIR"],
  language: ENV["PORT_LANGUAGE"] || "go",
  parser: ENV["PORT_PARSER"] || "auto"
}

OptionParser.new do |opts|
  opts.banner = "Usage: check_port_inventory.rb [options]"
  opts.on("--root DIR", "Project root (default: pwd)") { |v| options[:root_dir] = v }
  opts.on("--manifest FILE", "Inventory TSV path") { |v| options[:manifest] = v }
  opts.on("--source PATH", "Source path (absolute or relative to root)") { |v| options[:source_path] = v }
  opts.on("--language LANG", "Language: go|rust|crystal|java|ruby") { |v| options[:language] = v }
  opts.on("--parser MODE", "Parser: auto|regex|tree-sitter") { |v| options[:parser] = v }
end.parse!

language = options[:language]
manifest = options[:manifest] || File.join(options[:root_dir], "plans/inventory/#{language}_port_inventory.tsv")
raise "Missing manifest: #{manifest}" unless File.file?(manifest)

_, items = ParityInventory.discover_items(
  root_dir: options[:root_dir],
  source_path: options[:source_path],
  language: language,
  parser_mode: options[:parser]
)

discovered_ids = items.map(&:id).to_set
manifest_ids = Set.new
errors = []

ParityInventory.load_manifest_rows(manifest, min_cols: 5).each do |cols|
  id, _kind, status, refs, = cols

  errors << "Duplicate source_id: #{id}" if manifest_ids.include?(id)
  manifest_ids << id

  unless VALID_STATUS.include?(status)
    errors << "Invalid status for #{id}: #{status}"
  end

  if %w[ported partial].include?(status) && refs.to_s.empty?
    errors << "crystal_refs required when status=#{status} for #{id}"
  end

  # A curated ledger joins two trees that both churn, so its Crystal half rots
  # silently: a file renamed, split or deleted leaves the row pointing nowhere
  # and nothing notices. Every ref must name a file that exists today. Line
  # anchors (`path:12-18`) are advisory and are not compared — they rot within a
  # single release.
  refs.to_s.split(",").map(&:strip).each do |ref|
    next if ref.empty? || ref == "-"

    path = ref.split(":").first
    next if path.nil? || path.empty?
    next if File.exist?(File.join(options[:root_dir], path))

    errors << "crystal_refs names a missing file for #{id}: #{path}"
  end
end

unless errors.empty?
  warn errors.join("\n")
  exit 2
end

missing = discovered_ids - manifest_ids
stale = manifest_ids - discovered_ids

if missing.any?
  warn "Source items missing from inventory:"
  missing.to_a.sort.each { |id| warn "  - #{id}" }
  exit 1
end

if stale.any?
  warn "Inventory has stale items not present in source:"
  stale.to_a.sort.each { |id| warn "  - #{id}" }
  exit 1
end

puts "Port inventory check passed (#{discovered_ids.size} items tracked)."
