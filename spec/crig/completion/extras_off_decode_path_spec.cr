require "../../spec_helper"

# Guarantee 3 (upstream `TYPED_OPTIONS.md` §1, v0.44 #2750): the decoding path
# cannot depend on typed views. Upstream keeps every provider's `Options` and
# `Extras` in a `providers::<p>::extension` module that no other provider module
# names; Rust has no visibility that hides a module from its siblings while
# keeping it public, so the guarantee's mechanism is the `extras-off-decode-path`
# source guard. This is the port's: a source walk over the provider tree.
#
# No provider file outside an `extension` module may name `ExtensionOptions`,
# `ReplyExtras` or `ProviderExtension`, and none may name another module as
# `Extension` — so an encoder or a decoder cannot read a typed view, and a
# provider phase cannot wire one into the decode path by accident.
private GUARANTEE3_ROOT = File.join(__DIR__, "..", "..", "..", "src", "crig", "providers")

# The names only an extension module may use: the vocabulary itself, and the
# module a provider's extension is called.
private GUARANTEE3_NAMES = %w[ExtensionOptions ReplyExtras ProviderExtension]

private record ExtrasViolation, file : String, line : Int32, name : String

# A provider file that is not an extension module, its violations.
private def extras_off_decode_path : Tuple(Int32, Array(ExtrasViolation))
  scanned = 0
  violations = [] of ExtrasViolation

  Dir.glob(File.join(GUARANTEE3_ROOT, "**", "*.cr")).each do |path|
    relative = path[(GUARANTEE3_ROOT.size + 1)..]
    segments = relative.split('/')
    # An extension module is `providers/<p>/extension.cr` or
    # `providers/<p>/extension/<file>.cr`: the one place a typed view lives.
    next if segments.includes?("extension.cr") || segments.includes?("extension")

    scanned += 1
    File.read(path, encoding: "utf-8", invalid: :skip).each_line.with_index(1) do |line, number|
      code = line.strip
      next if code.starts_with?('#') || code.empty?

      GUARANTEE3_NAMES.each do |name|
        violations << ExtrasViolation.new(relative, number, name) if code.includes?(name)
      end
      # Another provider's extension module, read through its own path
      # (`Anthropic::Extension`), or declared outside an extension file. A
      # provider's own `struct Extension` that has nothing to do with typed views
      # (Gemini's cache-extension plan entry) is not a module and is not matched.
      if code.includes?("::Extension") || code.matches?(/^\s*(private\s+|protected\s+)?module\s+Extension\b/)
        violations << ExtrasViolation.new(relative, number, "Extension")
      end
    end
  end

  {scanned, violations}
end

describe "guarantee 3: the decode path names no typed view" do
  it "keeps every extension module out of the provider tree's other files" do
    scanned, violations = extras_off_decode_path

    # The walk found the provider tree, so a broken glob fails loudly.
    scanned.should be > 200
    violations.map { |violation| "#{violation.file}:#{violation.line} names #{violation.name}" }
      .should be_empty
  end
end
