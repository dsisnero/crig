require "../spec_helper"
require "../support/serde_wall"

# Upstream `tests/driver_adoption.rs::encoders_read_provider_items_only_through_replay`:
# every provider encoder reads a stored block's provider item only through
# `AssistantContent#replay`, so the core alone decides what a current, edited or
# foreign item becomes. A provider that reads `native_item`, `stale_item` or the
# `native` slot itself bypasses that decision.
#
# A decoder may *build* a native item from the payload it decodes, so a
# definition or a `with_native` call is not a read. The pending list below is the
# remaining debt and only shrinks; it is empty since feature 6C.2 moved the last
# encoder (the typed Responses one) onto the wire's own `ResponsesInput`.
module ProviderReplayAdoption
  ROOT = "crig/providers/"

  # Provider files that still read a stored block's provider item directly. The
  # list only shrinks: 6C.2 moved the last one (the typed Responses encoder) onto
  # the wire's own `ResponsesInput`, so it is empty.
  PENDING_REPLAY_ADOPTION = [] of String

  # `code`, with every string literal blanked so text inside quotes is no code.
  def self.without_literals(code : String) : String
    blanked = String.build do |io|
      quote = nil
      code.each_char do |char|
        if quote
          io << ' '
          quote = nil if char == quote
          next
        end
        if char == '"' || char == '\''
          quote = char
          io << ' '
          next
        end
        io << char
      end
    end
    blanked
  end

  # The sites in `source` that read a provider item directly, by line number.
  def self.reads(source : String) : Array(Int32)
    sites = [] of Int32
    source.lines.each_with_index do |line, index|
      code = without_literals(line.split('#', 2)[0].to_s)
      next if code.matches?(/\bdef\b/)

      read = code.matches?(/\.(native_item|stale_item)\b/) || code.matches?(/\.native\b(?!\?|\s*=)/)
      next unless read
      next if code.includes?(".with_native") || code.includes?(".native?")

      sites << (index + 1)
    end
    sites
  end

  def self.pending?(path : String) : Bool
    PENDING_REPLAY_ADOPTION.any? { |entry| path.ends_with?(entry) }
  end
end

describe "encoders_read_provider_items_only_through_replay (pinned driver_adoption.rs)" do
  it "finds a direct read in code but not in a comment, a literal or a definition" do
    ProviderReplayAdoption.reads("x = block.native_item\nblock.stale_item\n").should eq([1, 2])
    ProviderReplayAdoption.reads("# block.native_item\ns = \"block.native_item\"\n").should eq([] of Int32)
    ProviderReplayAdoption.reads("private def self.native(item)\ncopy.native = nil\nblock.native?\nblock.with_native(item)\n").should eq([] of Int32)
  end

  it "walks every shipped provider file and finds no unlisted read" do
    sources = SerdeWall.shipped_sources
    providers = sources.select { |(path, _)| path.starts_with?(ProviderReplayAdoption::ROOT) }
    providers.size.should be > 100
    providers.map(&.[0]).should contain("crig/providers/openai/wire/chat/history_encoder.cr")
    providers.map(&.[0]).should contain("crig/providers/openai/responses_api/responses_input.cr")

    offenders = providers.flat_map do |(path, source)|
      next [] of String if ProviderReplayAdoption.pending?(path)

      ProviderReplayAdoption.reads(source).map { |line| "#{path}:#{line}" }
    end
    offenders.should be_empty
  end

  it "fails when a listed file stops reading provider items, so the list can shrink" do
    sources = SerdeWall.shipped_sources.to_h
    stale = ProviderReplayAdoption::PENDING_REPLAY_ADOPTION.reject do |entry|
      source = sources[entry]? || ""
      !ProviderReplayAdoption.reads(source).empty?
    end
    stale.should be_empty
  end
end
