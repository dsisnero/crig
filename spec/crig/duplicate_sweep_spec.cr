require "../spec_helper"

# **The duplicate-implementation sweep**, at the two places it can be mechanical.
#
# The failure this guards against happened once: the Gemini embedding wire was
# landed while a legacy client already built the same `batchEmbedContents` body,
# so the port briefly had two implementations of one endpoint. A mechanical sweep
# cannot read intent, but it can see both shapes that duplication takes here:
#
# 1. **A wire nothing builds** — a wire landed with no door, so no caller can
#    reach it. (The Gemini wire's first door, `GeminiConfig#embedding`, was itself
#    only called from specs; see the reachability half below.)
# 2. **Two owners of one RPC** — the same endpoint action literal (`:batchEmbedContents`)
#    appearing in more than one file of one provider. That is what a wire beside a
#    hand-rolled client looks like.
#
# Neither replaces the pre-flight sweep in `docs/resuming.md` (grep the upstream
# route and name, read every `crystal_refs` file, and search semantically with
# `chiasmus_search`): a wire can be built *and* still be reachable only from
# specs, which is what `chiasmus_graph`'s `dead-code` pass shows and a grep cannot.
# **The ratchets.** Both allowlists may only shrink, and each entry names the work
# that removes it; a second cell per ratchet fails once an allowlisted entry no
# longer applies, so neither can rot.
private ORPHAN_WIRE_ALLOWLIST = {} of String => String

# RPC actions that several files of one provider legitimately serve: different
# operations over one endpoint, not duplicate implementations.
private SHARED_RPC_ALLOWLIST = {
  "gemini:generateContent" => "completion, image generation and transcription are different operations over one RPC",
} of String => String

# RPC actions that one provider serves twice today, with the work that removes the
# older implementation.
# Empty: the one entry this ratchet ever held (`gemini:batchEmbedContents`, the
# legacy `Gemini::EmbeddingModel`'s hand-rolled body beside the wire) went away
# when that model became a thin wrapper over the wire (2026-11-20).
private DUPLICATE_RPC_ALLOWLIST = {} of String => String

private record ProviderWire, name : String, provider : String, file : String

private SOURCE_ROOT = File.expand_path(File.join(__DIR__, "..", "..", "src"))

private def provider_directories : Array(String)
  Dir.glob(File.join(SOURCE_ROOT, "crig", "providers", "*")).select { |path| File.directory?(path) }
end

private def provider_wires : Array(ProviderWire)
  provider_directories.flat_map do |directory|
    provider = File.basename(directory)
    files = Dir.glob(File.join(directory, "**", "*.cr"))
    files.flat_map do |path|
      text = File.read(path)
      next [] of ProviderWire unless path.includes?(File::SEPARATOR + "wire" + File::SEPARATOR) || text.includes?("Crig::Wire::Wire")

      relative = path.lchop(SOURCE_ROOT + File::SEPARATOR)
      text.lines.compact_map do |line|
        match = line.match(/^\s*(?:abstract\s+)?class\s+([A-Z][A-Za-z0-9_]*)</)
        next unless match

        ProviderWire.new(match[1], provider, relative)
      end
    end
  end
end

# Whether something outside the wire's own file **builds** it: constructs it
# (`.new`), instantiates it as a generic (`X(`), or calls one of the factories the
# port's wires use (`.for_*`, `.from_*`). A bare mention — including a call to one
# of the wire's own class methods, which is how a width lookup briefly made an
# unbuilt wire look alive — does not count.
private def built?(wire : ProviderWire) : Bool
  name = Regex.escape(wire.name)
  pattern = /(?:#{name}\.new\b|#{name}\(|#{name}\.(?:for_|from_)[A-Za-z0-9_]*\()/
  provider_files(wire.provider).any? do |file, text|
    next false if file == wire.file

    # Whole-line comments are stripped first: a doc comment that names the
    # upstream type must not count as a producer.
    body = text.lines.reject(&.lstrip.starts_with?("#")).join('\n')
    body.matches?(pattern)
  end
end

private def provider_files(provider : String) : Hash(String, String)
  directory = File.join(SOURCE_ROOT, "crig", "providers", provider)
  Dir.glob(File.join(directory, "**", "*.cr")).to_h do |path|
    {path.lchop(SOURCE_ROOT + File::SEPARATOR), File.read(path)}
  end
end

# Every RPC an endpoint names, as `provider:action` with the files naming it. An
# action is a `:lowerCamelCase` segment inside a route string.
private def rpc_owners : Hash(String, Array(String))
  owners = {} of String => Array(String)
  provider_directories.each do |directory|
    provider = File.basename(directory)
    Dir.glob(File.join(directory, "**", "*.cr")).each do |path|
      File.read(path).scan(/"([^"]*):([a-z][A-Za-z0-9]*)"/) do |match|
        action = match[2]
        next unless action.matches?(/[A-Z]/)

        key = "#{provider}:#{action}"
        (owners[key] ||= [] of String) << path.lchop(SOURCE_ROOT + File::SEPARATOR)
      end
    end
  end
  owners
end

describe "the duplicate-implementation sweep" do
  it "finds no wire that nothing builds" do
    orphans = provider_wires
      .reject { |wire| built?(wire) || ORPHAN_WIRE_ALLOWLIST.has_key?(wire.name) }
      .map { |wire| "#{wire.name} (#{wire.file})" }

    orphans.should be_empty
  end

  it "finds no endpoint one provider serves twice" do
    duplicates = rpc_owners
      .select { |key, files| files.uniq.size > 1 }
      .reject { |key, _| SHARED_RPC_ALLOWLIST.has_key?(key) || DUPLICATE_RPC_ALLOWLIST.has_key?(key) }
      .map { |key, files| "#{key} (#{files.uniq.join(", ")})" }

    duplicates.should be_empty
  end

  it "keeps the wire allowlist honest" do
    wires = provider_wires
    ORPHAN_WIRE_ALLOWLIST.each_key do |name|
      wire = wires.find { |candidate| candidate.name == name }
      wire.should_not be_nil
      built?(wire.not_nil!).should be_false
    end
  end

  it "keeps the duplicate allowlist honest: the work item is still owed" do
    owners = rpc_owners
    DUPLICATE_RPC_ALLOWLIST.each_key do |key|
      owners.fetch(key, [] of String).uniq.size.should be > 1
    end
    SHARED_RPC_ALLOWLIST.each_key do |key|
      owners.fetch(key, [] of String).uniq.size.should be > 1
    end
  end
end
