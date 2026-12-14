#!/usr/bin/env ruby
# frozen_string_literal: true

# Migrate the curated `rust_port_inventory.tsv` ledger into a porting seed.
#
# The legacy ledger names Rust impl functions `func::<name>` (unqualified) and
# tests `test::<name>`, while discovery names them `method::<Owner>.<name>` and
# `test::<module>::<name>`. This script resolves each legacy id against one
# discovery manifest and writes:
#
#   temp/rust_curated_baseline.json  discovery rows selected by the ledger
#   temp/crig_canonical.tsv          decisions keyed by canonical source ids
#   porting.json                     inline planning scope for the curated ids
#   plans/inventory/rust_migration.json  counts, duplicates and unmatched rows
#
# Then `porting import` merges the TSV decisions into the curated baseline.

require "json"
require "optparse"
require "set"
require "fileutils"

KIND_ALIASES = {
  "func" => "function",
  "struct" => "type",
  "enum" => "type",
  "trait" => "interface",
  "type" => "type",
  "const" => "constant",
  "method" => "method",
  "test" => "test",
  "impl" => "interface"
}.freeze

STATUS_ALIASES = {
  "ported" => "ported",
  "missing" => "missing",
  "in_progress" => "in_progress",
  "partial" => "partial",
  "intentional_divergence" => "ported"
}.freeze

options = {
  root: Dir.pwd,
  discovery: "plans/inventory/rust_discovery.json",
  ledger: "plans/inventory/rust_port_inventory.tsv",
  config: "porting.json",
  report: "plans/inventory/rust_migration.json",
  curated: "temp/rust_curated_baseline.json",
  tsv: "temp/crig_canonical.tsv"
}

OptionParser.new do |opts|
  opts.banner = "Usage: generate_porting_seed.rb [options]"
  opts.on("--root DIR", "Project root (default: pwd)") { |v| options[:root] = v }
  opts.on("--discovery FILE", "Rust discovery manifest") { |v| options[:discovery] = v }
  opts.on("--ledger FILE", "Legacy curated TSV ledger") { |v| options[:ledger] = v }
  opts.on("--config FILE", "Project config to update with the scope") { |v| options[:config] = v }
  opts.on("--report FILE", "Migration report output") { |v| options[:report] = v }
  opts.on("--curated FILE", "Curated baseline output") { |v| options[:curated] = v }
  opts.on("--tsv FILE", "Canonical decisions TSV output") { |v| options[:tsv] = v }
end.parse!

root = File.expand_path(options[:root])
path = ->(value) { File.expand_path(value, root) }

discovery_path = path.call(options[:discovery])
ledger_path = path.call(options[:ledger])
config_path = path.call(options[:config])
report_path = path.call(options[:report])
curated_path = path.call(options[:curated])
tsv_path = path.call(options[:tsv])

unless File.file?(discovery_path)
  warn "Missing discovery manifest: #{discovery_path}"
  warn "Run: make porting-discovery"
  exit 1
end
unless File.file?(ledger_path)
  warn "Missing legacy ledger: #{ledger_path}"
  exit 1
end

def strip_generics(name)
  loop do
    stripped = name.gsub(/<[^<>]*>/, "")
    break name if stripped == name
    name = stripped
  end
  name
end

document = JSON.parse(File.read(discovery_path))
rows = document.fetch("rows")
by_id = {}
by_norm_id = {}
by_file = Hash.new { |hash, key| hash[key] = [] }
rows.each do |row|
  id = row.fetch("id")
  subject = row.fetch("subject")
  name = subject.fetch("name")
  entry = {
    id: id,
    kind: subject.fetch("kind"),
    name: name,
    norm_name: strip_generics(name),
    short: name.split(/::|\./).last,
    row: row
  }
  entry[:norm_short] = entry[:norm_name].split(/::|\./).last
  by_id[id] = entry
  by_norm_id[id.split("::", 2).first + "::" + strip_generics(id.split("::", 2).last)] = entry
  by_file[id.split("::", 2).first] << entry
end

lines = File.readlines(ledger_path, chomp: true)
header_index = lines.index { |line| line.start_with?("#") && line.include?("source_id") }
unless header_index
  warn "Legacy ledger has no '# source_id' header: #{ledger_path}"
  exit 1
end
header = lines[header_index].delete_prefix("#").strip.split("\t", -1)
unless header.first == "source_id"
  warn "Unexpected ledger header: #{header.inspect}"
  exit 1
end
ledger = lines[(header_index + 1)..].reject do |line|
  line.strip.empty? || line.start_with?("#")
end.map { |line| line.split("\t", -1) }

ledger_ids = ledger.map { |fields| fields[0] }.to_set

def canonical_id(file, kind, name)
  "#{file}::#{KIND_ALIASES.fetch(kind, kind)}::#{name}"
end

def candidates_for(file, kind, name, by_file)
  rows = by_file[file]
  return [] if rows.empty?

  short = name.split(/::|\./).last
  case kind
  when "func"
    function = rows.find { |row| row[:kind] == "function" && row[:norm_name] == name }
    return [function[:id]] if function

    rows.select { |row| %w[method constructor function].include?(row[:kind]) && row[:norm_short] == short }
        .map { |row| row[:id] }
  when "struct", "enum", "type"
    rows.select { |row| %w[type interface].include?(row[:kind]) && row[:norm_short] == short }.map { |row| row[:id] }
  when "trait"
    rows.select { |row| %w[interface type].include?(row[:kind]) && row[:norm_short] == short }.map { |row| row[:id] }
  when "const"
    rows.select { |row| row[:kind] == "constant" && row[:norm_short] == short }.map { |row| row[:id] }
  when "test"
    rows.select do |row|
      next false unless row[:kind] == "test"

      row[:norm_name] == name || row[:norm_name].split("::").last == name ||
        row[:norm_short] == short || row[:norm_name].split("::").last.split(".").last == name
    end.map { |row| row[:id] }
  when "method"
    rows.select do |row|
      %w[method function].include?(row[:kind]) && (row[:norm_name] == name || row[:norm_short] == short)
    end.map { |row| row[:id] }
  else
    rows.select { |row| row[:norm_short] == short }.map { |row| row[:id] }
  end
end

def normalize_references(value, root)
  return [] if value.nil? || value.strip.empty? || value.strip == "-"

  value.split(/[,;]/).filter_map do |part|
    locator = part.strip
    locator = locator.sub(/\s*\(.*\)\z/, "")
    # The legacy ledger also names Crystal symbols as `path::kind::name`; the
    # porting reference stores the file and lets the ledger keep the symbol
    # evidence in the notes.
    locator = locator.split("::").first.to_s
    locator = locator.sub(/:\d+(?:-\d+)?\z/, "")
    # Audit now requires a file. A legacy directory reference means the crate
    # file of the same name; use it when it exists.
    if File.directory?(File.join(root, locator))
      sibling = "#{locator}.cr"
      locator = File.file?(File.join(root, sibling)) ? sibling : ""
    end
    locator.empty? || locator == "-" ? nil : locator
  end.uniq
end

covered_names = Hash.new { |hash, key| hash[key] = Set.new }
ledger.each do |fields|
  raw_id, _kind, _status, _refs, _notes = fields
  file, id_kind, name = raw_id.split("::", 3)
  next unless file && id_kind && name

  covered_names[file] << strip_generics(name)
end

decisions = {}
duplicates = []
summary_rows = []
unmatched = []
ambiguous = []
invalid_status = []

ledger.each do |fields|
  raw_id, kind, status, refs, notes = fields
  file, id_kind, name = raw_id.split("::", 3)
  unless file && id_kind && name
    unmatched << { id: raw_id, reason: "malformed_id" }
    next
  end

  unless STATUS_ALIASES.key?(status)
    invalid_status << { id: raw_id, status: status }
    next
  end

  canonical = canonical_id(file, id_kind, name)
  normalized = file + "::" + strip_generics(canonical.split("::", 2).last)
  candidates =
    if by_id.key?(canonical)
      [canonical]
    elsif (entry = by_norm_id[normalized])
      [entry[:id]]
    else
      found = candidates_for(file, id_kind, name, by_file)
      found = candidates_for(file, kind, name, by_file) if found.empty?
      found
    end

  if candidates.empty?
    unmatched << { id: raw_id, reason: "no_discovered_symbol" }
    next
  end

  if candidates.size == 1
    targets = [candidates.first]
  else
    names = covered_names[file] || Set.new
    uncovered = candidates.reject { |id| names.include?(by_id[id][:norm_name]) }
    if uncovered.empty?
      duplicates << { id: raw_id, targets: candidates, reason: "qualified_rows_exist" }
      next
    end
    # A summary row over several impls: the qualified rows already carry the
    # decisions for the covered ones, so the decision lands on the rest.
    targets = uncovered
    summary_rows << { id: raw_id, targets: uncovered } if uncovered.size > 1
  end

  mapped_status = STATUS_ALIASES.fetch(status)
  note = notes.to_s.strip
  note = "" if note == "-"
  if status == "intentional_divergence"
    note = note.empty? ? "documented divergence" : "documented divergence: #{note}"
  end

  targets.each do |target|
    decision = decisions[target] ||= { status: mapped_status, refs: [], docs: [], notes: "", sources: [] }
    decision[:sources] << raw_id
    decision[:refs] |= normalize_references(refs, root)
    if decision[:notes].empty?
      decision[:notes] = note
    elsif !note.empty? && !decision[:notes].include?(note)
      decision[:notes] = "#{decision[:notes]} | #{note}"
    end
  end
end

# A documented divergence names where the decision is recorded, so audit has a
# reference to verify even when no Crystal implementation exists.
plan = File.join(root, "plans", "parity.md")
plans = File.file?(plan) ? [File.join("plans", "parity.md")] : []
decisions.each_value do |decision|
  next unless decision[:refs].empty?
  next unless decision[:notes].start_with?("documented divergence")

  referenced = decision[:notes].scan(%r{plans/[A-Za-z0-9_./-]+\.md}).flatten
  existing = referenced.select { |path| File.file?(File.join(root, path)) }
  decision[:docs] |= (existing.empty? ? plans : existing)
end

curated_ids = decisions.keys.sort
curated_rows = curated_ids.map do |id|
  row = JSON.parse(JSON.generate(by_id.fetch(id).fetch(:row)))
  row["decision"] = { "recorded_status" => "missing" }
  row["references"] = []
  row
end

curated_document = {
  "schema_version" => document.fetch("schema_version"),
  "baseline" => document["baseline"],
  "scope" => document["scope"],
  "kinds" => document.fetch("kinds"),
  "rows" => curated_rows
}.compact

FileUtils.mkdir_p(File.dirname(curated_path))
File.write(curated_path, JSON.pretty_generate(curated_document) + "\n")

FileUtils.mkdir_p(File.dirname(tsv_path))
File.open(tsv_path, "w") do |io|
  io.puts(["id", "status", "crystal_refs", "documentation_refs", "notes"].join("\t"))
  curated_ids.each do |id|
    decision = decisions.fetch(id)
    io.puts([id, decision[:status], decision[:refs].join(","), decision[:docs].join(","),
             decision[:notes]].join("\t"))
  end
end

# Reconcile normalizes the planning scope into the config, so the seed writes
# the same shape; a file reference would go stale after the first reconcile.
document = JSON.parse(File.read(config_path))
workflow = document["workflow"].is_a?(Hash) ? document["workflow"] : {}
planning = workflow["planning"].is_a?(Hash) ? workflow["planning"] : {}
planning["scope"] = curated_ids
workflow["planning"] = planning
document["workflow"] = workflow
File.write(config_path, JSON.pretty_generate(document) + "\n")

status_counts = decisions.values.group_by { |decision| decision[:status] }.transform_values(&:size)
report = {
  "discovery" => options[:discovery],
  "ledger" => options[:ledger],
  "ledger_rows" => ledger.size,
  "curated_rows" => curated_ids.size,
  "statuses" => status_counts,
  "duplicates" => duplicates,
  "summary_rows" => summary_rows,
  "unmatched" => unmatched,
  "ambiguous" => ambiguous,
  "invalid_status" => invalid_status
}
FileUtils.mkdir_p(File.dirname(report_path))
File.write(report_path, JSON.pretty_generate(report) + "\n")

puts "ledger rows:      #{ledger.size}"
puts "curated rows:     #{curated_ids.size}"
puts "statuses:         #{status_counts.sort.to_h}"
puts "duplicates:       #{duplicates.size}"
puts "summary rows:     #{summary_rows.size}"
puts "unmatched:        #{unmatched.size}"
puts "ambiguous:        #{ambiguous.size}"
puts "invalid statuses: #{invalid_status.size}"
puts "wrote #{curated_path}"
puts "wrote #{tsv_path}"
puts "wrote #{config_path} (planning scope)"
puts "wrote #{report_path}"
