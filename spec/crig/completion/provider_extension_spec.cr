require "../../spec_helper"

# Ported from `completion/provider_options/tests.rs` (upstream v0.44 #2750)
# through a test-only extension for a fake provider with two routes,
# `fake.chat` and `fake.responses`: the provider-options layer, its refusals and
# a typed view of a reply's provider document.
private alias POOptions = Crig::Completion::Options::ProviderOptions
private alias POMapper = Crig::Completion::Options::Mapper
private alias PORequest = Crig::Completion::Request::CompletionRequest
private alias POMapping = Crig::Completion::Options::Mapping
private alias POMap = Crig::Completion::Options::OptionMap

# The fake provider's shared, route and refusal-checked options.
private class FakeOptions
  include Crig::Completion::Options::ExtensionOptions

  # The shared section, read by both routes.
  property top_k : Int32?
  # The chat route's own field.
  property logit_bias : JSON::Any?
  # The responses route's own field.
  property truncation : String?

  def initialize(@top_k : Int32? = nil, @logit_bias : JSON::Any? = nil, @truncation : String? = nil)
  end

  def provider : String
    "fake"
  end

  def sections : Hash(String, JSON::Any)
    shared = {} of String => JSON::Any
    shared["top_k"] = JSON::Any.new(@top_k.not_nil!.to_i64) if @top_k
    chat = {} of String => JSON::Any
    chat["logit_bias"] = @logit_bias.not_nil! if @logit_bias
    responses = {} of String => JSON::Any
    responses["truncation"] = JSON::Any.new(@truncation.not_nil!) if @truncation
    sections = {} of String => JSON::Any
    sections[POOptions::SHARED] = JSON::Any.new(shared)
    sections["fake.chat"] = JSON::Any.new(chat)
    sections["fake.responses"] = JSON::Any.new(responses)
    sections
  end

  # The chat route takes neither the shared `top_k` nor its own `logit_bias`,
  # so a refusal is reported from each section.
  def unsupported(target : POMapper, request : PORequest) : Array(Tuple(String, String))
    refused = [] of Tuple(String, String)
    if target.describe.api == "fake.chat"
      refused << {"top_k", "the chat route takes no top_k"}
      refused << {"logit_bias", "the model takes no bias"}
    end
    refused
  end
end

# Sections that are not an object of objects.
private class BrokenOptions
  include Crig::Completion::Options::ExtensionOptions

  def provider : String
    "broken"
  end

  def sections : Hash(String, JSON::Any)
    {POOptions::SHARED => JSON::Any.new("not an object")}
  end
end

# A wire on one of the fake provider's two routes.
private class FakeWire
  include POMapper

  def initialize(@api : String?)
  end

  def describe : Crig::Wire::Descriptor
    descriptor = Crig::Wire::Descriptor.new("fake").model("fake-1")
    @api.try { |api| descriptor.api(api) } || descriptor
  end

  def map_options(request : PORequest, fields : Crig::Completion::Options::OptionFields) : POMap
    POMap.new(
      POMapping.of(fields.reasoning) { |_| POMapping.omit("unused here") },
      POMapping.of(fields.cache) { |_| POMapping.omit("unused here") },
      POMapping.of(fields.service_tier) { |_| POMapping.omit("unused here") },
      POMapping.of(fields.verbosity) { |_| POMapping.omit("unused here") },
      POMapping.of(fields.parallel_tool_calls) { |_| POMapping.omit("unused here") },
      POMapping.of(fields.top_p) { |_| POMapping.omit("unused here") },
      POMapping.of(fields.seed) { |_| POMapping.omit("unused here") },
      POMapping.of_stop(fields.stop) { |_| POMapping.omit("unused here") },
    )
  end
end

private def po_body(wire : FakeWire, request : PORequest) : Crig::Completion::Options::FinalBody
  Crig::Completion::Options::FinalBody.request_params(wire, request) do |_input|
    {} of String => JSON::Any
  end
end

private def po_request : PORequest
  PORequest.new([Crig::Completion::Message.user("hi")])
end

# Every extension marker this build ships, by path so a macro can read its
# constants, with the API its extras read. A provider's `extension` module states
# the three names upstream states as associated types, so this walk is what makes
# a marker that names nothing fail — it is the port's statement of upstream's
# trait bound, and the list is the whole registry until a provider phase adds its
# own. The API is the one the provider's own wire states: Anthropic's extras
# refuse another route's document, which is why the walk carries it.
EXTENSION_WALK = {
  "Crig::Providers::Groq::Extension"       => "openai.chat",
  "Crig::Providers::LlamaCpp::Extension"   => "openai.chat",
  "Crig::Providers::OpenAI::Extension"     => "openai.chat",
  "Crig::Providers::OpenRouter::Extension" => "openai.chat",
  "Crig::Providers::Anthropic::Extension"  => "anthropic.messages",
  "Crig::Providers::Gemini::Extension"     => "gemini.generate_content",
  "Crig::Providers::XiaomiMimo::Extension" => "openai.chat",
  "Crig::Providers::DeepSeek::Extension"   => "openai.chat",
  "Crig::Providers::Perplexity::Extension" => "openai.chat",
  "Crig::Providers::ChatGPT::Extension"    => "openai.responses",
  "Crig::Providers::Copilot::Extension"    => "openai.chat",
  "Crig::Providers::XAI::Extension"        => "openai.chat",
  "Crig::Providers::Together::Extension"   => "openai.chat",
  "Crig::Providers::Moonshot::Extension"   => "openai.chat",
  "Crig::Providers::Azure::Extension"      => "openai.chat",
  "Crig::Providers::MiniMax::Extension"    => "openai.chat",
  "Crig::Providers::ZAI::Extension"        => "openai.chat",
  "Crig::Providers::Mistral::Extension"    => "openai.chat",
  "Crig::Providers::Cohere::Extension"     => "cohere.chat",
  "Crig::Providers::Venice::Extension"     => "openai.chat",
  "Crig::Providers::Ollama::Extension"     => "ollama.chat",
}

# The provider keys this build serves **natively** where the release registers an
# OpenAI-shaped selection. Cohere is one: `ProviderId.catalog("cohere")` names
# neither a selection nor a catalog-only id, so `Catalog.builtin` drops the
# vendor's whole section (1,422 of the data's 1,492 rows). Phase 11's *Cohere and
# Ollama join the registry as OpenAI-shaped selections* registers both, and this
# list goes with it; the provider's own spec asserts that its key is the name its
# wire reports, which is what the merge reads the entry by.
private EXTENSION_WALK_NATIVE_ONLY_KEYS = %w[cohere ollama]

describe "the provider extensions this build ships" do
  it "answers for its provider, its options and its extras" do
    {% begin %}
      {% for path, api in {"Crig::Providers::Groq::Extension" => "openai.chat", "Crig::Providers::LlamaCpp::Extension" => "openai.chat", "Crig::Providers::OpenAI::Extension" => "openai.chat", "Crig::Providers::OpenRouter::Extension" => "openai.chat", "Crig::Providers::Anthropic::Extension" => "anthropic.messages", "Crig::Providers::Gemini::Extension" => "gemini.generate_content", "Crig::Providers::XiaomiMimo::Extension" => "openai.chat", "Crig::Providers::DeepSeek::Extension" => "openai.chat", "Crig::Providers::Perplexity::Extension" => "openai.chat", "Crig::Providers::ChatGPT::Extension" => "openai.responses", "Crig::Providers::Copilot::Extension" => "openai.chat", "Crig::Providers::XAI::Extension" => "openai.chat", "Crig::Providers::Together::Extension" => "openai.chat", "Crig::Providers::Moonshot::Extension" => "openai.chat", "Crig::Providers::Azure::Extension" => "openai.chat", "Crig::Providers::MiniMax::Extension" => "openai.chat", "Crig::Providers::ZAI::Extension" => "openai.chat", "Crig::Providers::Mistral::Extension" => "openai.chat", "Crig::Providers::Cohere::Extension" => "cohere.chat", "Crig::Providers::Venice::Extension" => "openai.chat", "Crig::Providers::Ollama::Extension" => "ollama.chat"} %}
        begin
          provider = {{ (path + "::PROVIDER").id }}
          # The key is the vendor the model catalog files the provider under, and
          # the one a request's entries are keyed by.
          unless EXTENSION_WALK_NATIVE_ONLY_KEYS.includes?(provider)
            Crig::Providers::Registry::ProviderId.catalog(provider).should_not be_nil
          end
          {{ (path + "::Options").id }}.new.provider.should eq(provider)
          # The view reads an empty document without failing, so an extras type
          # cannot pass this walk by never reading.
          {{ (path + "::Extras").id }}.from_reply({{ api }}, JSON.parse("{}")).should_not be_nil
        end
      {% end %}
    {% end %}
  end
end

describe "the provider-options layer" do
  it "stores one entry per provider, its sections the stored form" do
    options = POOptions.new.set(FakeOptions.new(top_k: 3, truncation: "auto"))

    options.contains?("fake").should be_true
    options.empty?.should be_false
    sections = options.get("fake").not_nil!
    sections.keys.sort!.should eq(["*", "fake.responses"])
    sections[POOptions::SHARED].as_h.not_nil!["top_k"].as_i.should eq(3)
    # An empty section is dropped, and options that write nothing leave no entry.
    options.get("fake").not_nil!.has_key?("fake.chat").should be_false
    POOptions.new.set(FakeOptions.new).empty?.should be_true

    options.remove("fake")
    options.contains?("fake").should be_false
  end

  it "round-trips through its stored form, and drops what it cannot read" do
    options = POOptions.new.set(FakeOptions.new(top_k: 3, logit_bias: JSON.parse(%({"a":1}))))

    read = POOptions.from_json_value(JSON.parse(options.to_json))
    read.should eq(options)
    read.get("fake").not_nil![POOptions::SHARED].as_h.not_nil!["top_k"].as_i.should eq(3)

    # An entry that is not an object of objects is refused by name.
    expect_raises(Crig::Completion::Options::OptionsError) do
      POOptions.from_json(%({"fake": {"*": 3}}))
    end
  end

  it "refuses options that are not sections, and keeps the error until an encode" do
    # `set` cannot fail: the entry holds the error, and the request carrying it
    # never encodes.
    stored = POOptions.new.set(BrokenOptions.new)
    stored.contains?("broken").should be_true
    stored.get("broken").should be_nil
    stored.failure.not_nil!.provider.should eq("broken")
    expect_raises(Crig::Completion::Options::OptionsError) { stored.to_json }

    request = po_request.provider_option(BrokenOptions.new)
    error = expect_raises(Crig::EncodeError) { Crig::Completion::Options::Merge.check(FakeWire.new("fake.chat"), request) }
    error.message.to_s.should contain("broken options must serialize to an object of sections")

    # `insert` and `with` report it at once.
    expect_raises(Crig::Completion::Options::OptionsError) { POOptions.new.insert(BrokenOptions.new) }
  end

  it "overlays one provider's entry with another's for the same provider" do
    base = POOptions.new.set(FakeOptions.new(top_k: 1))
    over = POOptions.new.set(FakeOptions.new(top_k: 2))

    base.overlay(over).get("fake").not_nil![POOptions::SHARED].as_h.not_nil!["top_k"].as_i.should eq(2)
    # The original is untouched.
    base.get("fake").not_nil![POOptions::SHARED].as_h.not_nil!["top_k"].as_i.should eq(1)
  end

  it "merges the shared section, then the route's, above the options and below additional_params" do
    # `Ignore` keeps the cell about the body: the chat route's refusals are a
    # separate cell.
    request = PORequest.new(
      [Crig::Completion::Message.user("hi")],
      additional_params: JSON.parse(%({"top_k": 9})),
    ).provider_option(FakeOptions.new(top_k: 7, truncation: "auto", logit_bias: JSON.parse(%({"a":1}))))

    chat = po_body(FakeWire.new("fake.chat"), request)
    # The layer's own `top_k` is refused for this route, so `additional_params`
    # is what the body keeps.
    chat["top_k"].not_nil!.as_i.should eq(9)
    # The route's own section is read; the other route's is skipped.
    chat["logit_bias"].should be_nil
    chat["truncation"].should be_nil

    responses = po_body(FakeWire.new("fake.responses"), request)
    responses["truncation"].not_nil!.as_s.should eq("auto")
    responses["logit_bias"].should be_nil, "the chat route's field"
    responses["top_k"].not_nil!.as_i.should eq(9)

    # A wire that states no api reads the shared section only.
    shared_only = po_body(FakeWire.new(nil), request)
    shared_only["truncation"].should be_nil
    shared_only["top_k"].not_nil!.as_i.should eq(9)

    # `param` agrees with the body the merge sends.
    Crig::Completion::Options::Merge.param(FakeWire.new("fake.responses"), request, "truncation")
      .not_nil!.as_s.should eq("auto")
    Crig::Completion::Options::Merge.param(FakeWire.new("fake.responses"), request, "top_k")
      .not_nil!.as_i.should eq(9), "the provider layer sits below additional_params"
  end

  it "reports a refused field under the section it came from, and does not send it" do
    request = po_request.provider_option(FakeOptions.new(top_k: 5))

    # The shared section's field, refused by the chat route: under the default
    # policy the refusal is a failure naming the section it came from.
    error = expect_raises(Crig::EncodeError) do
      Crig::Completion::Options::Merge.check(FakeWire.new("fake.chat"), request)
    end
    error.message.to_s.should contain("fake.*.top_k")

    # The responses route does not refuse it, so it reaches no failure and the
    # body carries it.
    Crig::Completion::Options::Merge.check(FakeWire.new("fake.responses"), request).should be_nil
    po_body(FakeWire.new("fake.responses"), request)["top_k"].not_nil!.as_i.should eq(5)
  end
end
