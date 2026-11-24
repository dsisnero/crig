require "../../spec_helper"

# Guarantee 4 (upstream `TYPED_OPTIONS.md` §1, #2704): every public model
# constant has a catalog entry. The constants are `const`s and the catalog is
# data, so no type links them, and upstream's guard is a source walk; this is the
# port's, over this port's sources.
#
# A constant is walked when it is a top-of-line `NAME = "value"` in a provider
# file, its name names a model (a base URL, a credential variable, a version, a
# header, a JSON key and a mime type are told apart by their name, as upstream
# tells them apart), and its value reads as a model id rather than a URL or a
# date. Anything else is not a model constant.
#
# Two sets are registered rather than hidden, and both are checked exactly, so
# neither can grow or go stale silently:
#
# * a provider directory the catalog files nothing under yet (`mira`,
#   `typesafeai`, `internal`, `registry`);
# * a file whose constants have no catalog entry, with the count it had when the
#   guard landed and the work item that closes it.
private GUARANTEE4_ROOT = File.join(__DIR__, "..", "..", "..", "src", "crig", "providers")

# Every provider directory and the vendor the catalog files its models under.
private GUARANTEE4_VENDORS = {
  "anthropic"   => "anthropic",
  "azure"       => "azure.openai",
  "chatgpt"     => "chatgpt",
  "cohere"      => "cohere",
  "copilot"     => "copilot",
  "deepseek"    => "deepseek",
  "doubleword"  => "doubleword",
  "gemini"      => "gcp.gemini",
  "gemini-grpc" => "gemini-grpc",
  "groq"        => "groq",
  "huggingface" => "huggingface",
  "hyperbolic"  => "hyperbolic",
  "llamacpp"    => "llamacpp",
  "minimax"     => "minimax",
  "mistral"     => "mistral",
  "moonshot"    => "moonshot",
  "ollama"      => "ollama",
  "openai"      => "openai",
  "openrouter"  => "openrouter",
  "perplexity"  => "perplexity",
  "together"    => "together",
  "venice"      => "venice",
  "voyageai"    => "voyageai",
  "xai"         => "xai",
  "xiaomimimo"  => "xiaomimimo",
  "zai"         => "zai",
}

# Directories whose constants name no catalogued model: the port's own plumbing,
# and two providers the catalog has no table for.
private GUARANTEE4_UNCATALOGUED = %w[internal mira registry typesafeai]

# Files whose model constants have no catalog entry, with the count they had when
# this guard landed. The count is a ratchet: a new constant in one of these files
# fails until it is catalogued or this record says why not, and a constant that
# becomes catalogued fails until the record shrinks.
private GUARANTEE4_REGISTERED = {
  # #2656: upstream deleted Together's 90 hand-written mirror constants in
  # favour of the OpenAI-compatible wire. `plans/v44.md` Phase 11 retires them.
  "together/completion.cr" => {
    count:  90,
    reason: "retired by #2656; plans/v44.md Phase 11 retires them",
  },
  # Cohere and Ollama are native families here, so `ProviderId.catalog` names
  # neither and the catalog files no models under them; upstream reads both
  # through OpenAI's chat types. Their constants land in the catalog when
  # `plans/v44.md` Phase 11's read-through registers the two selections.
  "cohere.cr" => {
    count:  19,
    reason: "no catalog table until plans/v44.md Phase 11's read-through",
  },
  "ollama.cr" => {
    count:  24,
    reason: "no catalog table until plans/v44.md Phase 11's read-through",
  },
  # Upstream v0.44 keeps only current model ids; these are the port's legacy
  # spellings of models the catalog no longer lists.
  "anthropic/completion.cr" => {
    count:  3,
    reason: "legacy ids upstream dropped; plans/v44.md Phase 10 re-points them",
  },
  "mistral/completion.cr" => {
    count:  3,
    reason: "legacy ids upstream dropped; plans/v44.md Phase 11 re-points them",
  },
  "deepseek.cr" => {
    count:  2,
    reason: "legacy ids upstream dropped; plans/v44.md Phase 11 re-points them",
  },
}

# A name that names no model.
private GUARANTEE4_NOT_MODEL = Regex.new(
  "_URL|URL$|_ENV|API_KEY|_KEY|KEY_|_HEADER|HEADER$|ISSUER|PROVIDER_NAME|_NAME$|" \
  "VERSION|_MIME|MIME$|PREAMBLE|INSTRUCTIONS|ORIGINATOR|USER_AGENT|PREFIX|_PATH|" \
  "PATH$|CLIENT_ID|GATEWAY|_SOURCE|INPUT_TYPE",
)

# Names that are a JSON body key rather than a model, whatever their value.
private GUARANTEE4_NOT_MODEL_NAMES = %w[TEXT IMAGE AUDIO DOCUMENT FILE REFUSAL]

private record ModelConstant,
  file : String,
  line : Int32,
  name : String,
  value : String,
  vendor : String?

private def guarantee4_constants : Array(ModelConstant)
  pattern = /^(\s*)([A-Z][A-Z0-9_]*)[ ]*=[ ]*"([^"]*)"/

  Dir.glob(File.join(GUARANTEE4_ROOT, "**", "*.cr")).flat_map do |path|
    relative = path[(GUARANTEE4_ROOT.size + 1)..]
    directory = relative.includes?('/') ? relative.split('/').first : relative.chomp(".cr")
    vendor = GUARANTEE4_VENDORS[directory]?

    found = [] of ModelConstant
    File.read(path, encoding: "utf-8", invalid: :skip).each_line.with_index(1) do |line, number|
      match = pattern.match(line)
      next unless match

      name = match[2]
      value = match[3]
      next unless guarantee4_model?(name, value)

      found << ModelConstant.new(relative, number, name, value, vendor)
    end
    found
  end
end

private def guarantee4_model?(name : String, value : String) : Bool
  return false if GUARANTEE4_NOT_MODEL_NAMES.includes?(name)
  return false if GUARANTEE4_NOT_MODEL.matches?(name)
  # An `anthropic-beta` flag: a `_BETA` name whose value is a dated flag
  # (`fast-mode-2026-02-01`). The date is what tells it from a model id that
  # ends in `_BETA` and states the provider's own spelling
  # (`HuggingFaceH4/zephyr-7b-beta`), which is a model.
  return false if name.ends_with?("_BETA") && value.matches?(/-\d{4}-\d{2}-\d{2}\z/)
  return false if value.starts_with?("http://") || value.starts_with?("https://")
  return false if value.starts_with?("/")
  return false if value.includes?(' ')
  return false if value.matches?(/\A\d{4}-\d{2}-\d{2}/)

  true
end

describe "guarantee 4: every public model constant has a catalog entry" do
  it "resolves every model constant in the catalog, or names the work that will" do
    catalog = Crig::Catalog::Catalog.builtin
    checked = 0
    registered = Hash(String, Int32).new(0)
    missing = [] of String
    seen_directories = [] of String

    guarantee4_constants.each do |constant|
      directory = constant.file.split('/').first.chomp(".cr")
      seen_directories << directory
      # A directory the catalog files nothing under contributes none of its own.
      next if GUARANTEE4_UNCATALOGUED.includes?(directory)

      vendor = constant.vendor
      provider = vendor.try { |name| Crig::Providers::Registry::ProviderId.catalog(name) }
      if provider.nil?
        # A vendor the catalog files nothing under cannot resolve its constants;
        # the file's registration says which work item fixes that.
        if GUARANTEE4_REGISTERED.has_key?(constant.file)
          registered[constant.file] += 1
        else
          missing << "#{constant.file}:#{constant.line} #{constant.name} " \
                     "(#{constant.value.inspect}) names a model in `#{directory}`, " \
                     "which the catalog files no models under"
        end
      elsif catalog.get(provider, constant.value)
        checked += 1
      elsif GUARANTEE4_REGISTERED.has_key?(constant.file)
        registered[constant.file] += 1
      else
        missing << "#{constant.file}:#{constant.line} #{constant.name} " \
                   "(#{constant.value.inspect}) has no catalog entry under `#{vendor}`"
      end
    end

    # The walk found the constants, so a broken pattern fails loudly rather than
    # passing over everything (upstream asserts the same floor).
    checked.should be > 300
    missing.should be_empty

    # Both registrations are exact: nothing grew, nothing went stale.
    observed = GUARANTEE4_REGISTERED.transform_values { |record| record[:count] }
    registered.should eq(observed)
    seen_directories.uniq.sort.each do |directory|
      (GUARANTEE4_VENDORS.keys + GUARANTEE4_UNCATALOGUED).should contain(directory)
    end
  end

  # #2704 adds two constants with the catalog entries this release generated.
  it "includes the constants this release adds" do
    {
      {Crig::Providers::DeepSeek::DEEPSEEK_FLASH, "deepseek-flash"}   => "deepseek",
      {Crig::Providers::Gemini::GEMINI_3_8_FLASH, "gemini-3.8-flash"} => "gcp.gemini",
    }.each do |(value, expected), vendor|
      value.should eq(expected)

      provider = Crig::Providers::Registry::ProviderId.catalog(vendor).not_nil!
      spec = Crig::Catalog::Catalog.builtin.get(provider, expected).not_nil!
      spec.pricing.should_not be_nil
    end
  end
end
