require "../spec_helper"

# The serde policy wall (upstream `tests/driver_adoption.rs`'s
# `provider_streaming_modules_never_raw_parse_the_wire`, v0.44 #2680): provider
# modules may *decode* a frame they classified, but a raw parse anywhere a frame
# is decided is wire triage written a second time. Every parse site therefore
# carries a justification in `spec/serde_policy_allowlist.txt`, and a stale entry
# fails the wall.
#
# The scan is textual on purpose, like upstream's: it is a tripwire against
# drift, not a security boundary.
module SerdeWall
  # One allowlist entry: `path suffix | line snippet | justification`.
  record Entry,
    path_suffix : String,
    snippet : String,
    justification : String

  # An allowlist entry that matches no shipped line: the wall's second failure,
  # so a justification cannot outlive the parse it argued for.
  record Stale,
    path_suffix : String,
    snippet : String

  # A parse site no entry covers.
  record Violation,
    path : String,
    line : Int32,
    text : String

  # The identifiers a file cannot mention without participating in wire
  # handling: a helper that decodes the wire names one of them.
  WIRE_MACHINERY_MARKERS = ["WireEvent", "WireFrame", "triage("]

  # The files where the policy table and the classifiers legitimately live, by
  # full path **relative to `src/`**: the driver (whose read loop owns the
  # policy), the framing half, the wire vocabulary, and the shared classifier.
  ALLOWED_POLICY_HOMES = [
    "crig/driver.cr",
    "crig/driver/http_transport.cr",
    "crig/wire.cr",
    "crig/providers/internal/wire.cr",
  ]

  # Files that keep streaming code under a basename the pattern misses.
  SINGLE_FILE_STREAMING_MODULES = [] of String

  # The parse markers the wall looks for: a raw JSON read of bytes.
  RAW_PARSE = /(?:\bJSON\.parse|\bJSON::PullParser\.new|\.from_json(?:_value)?)(?:\s*\(|[ \t]+)/

  # The sanctioned full-width reader: it keeps an integer past the signed range
  # as the exact digits its wire stated, so a provider module may read a reply
  # through it without a justification of its own (the reader is the one door,
  # and `parse_full_width` is watched by its own cells).
  SANCTIONED_READ = "Crig::JSONUtils.parse_full_width("

  # The root the wall walks: the port's shipped source. Specs are never shipped,
  # and `lib/` is dependencies.
  SOURCE_ROOT = File.expand_path("../../src", __DIR__)

  # Whether `path` is a named policy home.
  def self.policy_home?(path : String) : Bool
    ALLOWED_POLICY_HOMES.any? { |home| path.ends_with?(home) }
  end

  # Whether the wall scans `path`, given its `source`: a streaming, decoder or
  # websocket module by name, or any file that names the wire machinery.
  def self.target?(path : String, source : String) : Bool
    return false if policy_home?(path)

    name = File.basename(path)
    return true if {"streaming", "decoder", "websocket", "classifier", "frame_shape", "projection"}.any? { |marker| name.includes?(marker) }
    return true if SINGLE_FILE_STREAMING_MODULES.any? { |suffix| path.ends_with?(suffix) }

    line_scope = source.lines
      .reject { |line| line.strip.starts_with?("type Frame =") || line.strip.starts_with?("alias Frame =") }
      .join("\n")
    WIRE_MACHINERY_MARKERS.any? { |marker| line_scope.includes?(marker) }
  end

  # Every shipped source file and its text, in path order.
  def self.shipped_sources : Array({String, String})
    files = Dir.glob(File.join(SOURCE_ROOT, "**", "*.cr")).sort
    files.compact_map do |path|
      next if File.basename(path).starts_with?("._")

      {path[SOURCE_ROOT.size..].lchop('/'), File.read(path)}
    end
  end

  # The allowlist entries, read from `spec/serde_policy_allowlist.txt`:
  # `path suffix | line snippet | one-line justification`, `#` lines and blanks
  # skipped.
  def self.allowlist(path : String = DEFAULT_ALLOWLIST) : Array(Entry)
    parse_allowlist(File.read(path))
  end

  # Parse the table without accepting an empty pattern or an unargued exception.
  def self.parse_allowlist(raw : String) : Array(Entry)
    raw.lines.compact_map do |line|
      text = line.strip
      next if text.empty? || text.starts_with?('#')

      fields = text.split('|', 3).map(&.strip)
      if fields.size < 3 || fields.any?(&.empty?)
        raise "an allowlist entry needs `path | snippet | justification`: #{line}"
      end

      Entry.new(fields[0], fields[1], fields[2])
    end
  end

  DEFAULT_ALLOWLIST = File.expand_path("../../spec/serde_policy_allowlist.txt", __DIR__)

  # What the wall found: the parse sites no entry covers, and the entries no
  # site needed.
  record Report,
    violations : Array(Violation),
    stale : Array(Stale),
    scanned : Array(String),
    walked : Int32

  # Scan every shipped source against `entries`.
  def self.scan(entries : Array(Entry)) : Report
    violations = [] of Violation
    stale = [] of Stale
    scanned = [] of String
    used = Set(Int32).new
    sources = shipped_sources
    walked = sources.size
    sources.each do |(path, source)|
      next unless target?(path, source)

      scanned << path
      violations.concat(scan_source(path, source, entries, used))
    end
    entries.each_with_index do |entry, index|
      stale << Stale.new(entry.path_suffix, entry.snippet) unless used.includes?(index)
    end
    Report.new(violations, stale, scanned, walked)
  end

  # One file's uncovered parse sites. A comment may discuss a parse; only code
  # counts, and an entry covers every line of its file that holds its snippet.
  def self.scan_source(
    path : String,
    source : String,
    entries : Array(Entry),
    used : Set(Int32),
  ) : Array(Violation)
    violations = [] of Violation
    source.lines.each_with_index do |line, index|
      text = line.strip
      next if text.starts_with?('#')
      # A serializer's method declaration is not a read. Keep default
      # arguments and a one-line body visible to the scan, however.
      code = text.sub(/\A(?:(?:private|protected)\s+)?def\s+self\.from_json(?:_value)?(?=\s|\()/, "def read")
      code = code.gsub(SANCTIONED_READ, "read_full_width(")
      next unless RAW_PARSE.matches?(code)

      covered = false
      entries.each_with_index do |entry, at|
        next unless path.ends_with?(entry.path_suffix) && line.includes?(entry.snippet)

        used << at
        covered = true
      end
      violations << Violation.new(path, index + 1, text) unless covered
    end
    violations
  end
end
