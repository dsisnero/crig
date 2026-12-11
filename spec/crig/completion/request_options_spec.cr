require "../../spec_helper"

# A completion request carries the portable generation options (upstream
# `CompletionRequest::options`, v0.44 #2750): they are the request's own field,
# stated once and mapped per wire, and upstream's serde writes them only when they
# differ from the default, so a request that sets none is byte-for-byte the
# document v0.43 wrote.
private alias Request = Crig::Completion::Request::CompletionRequest
private alias Options = Crig::Completion::Options::GenerationOptions
private alias Effort = Crig::Completion::Options::Effort

private def a_request_without_options : Request
  Request.new([Crig::Completion::Message.user("hi")])
end

private def an_optioned_request : Request
  Request.new(
    [Crig::Completion::Message.user("hi")],
    model: "gpt-4.1-nano",
    temperature: 0.5,
    options: Options.new.reasoning(Effort::High).top_p(0.9).seed(7_u64),
  )
end

describe "a completion request's generation options" do
  it "carries them, defaulting to none set" do
    a_request_without_options.options.default?.should be_true
    a_request_without_options.options.unsupported_policy.should eq(
      Crig::Completion::Options::OnUnsupported::Error,
    )

    request = an_optioned_request
    request.options.reasoning.should eq(Crig::Completion::Options::Reasoning.effort(Effort::High))
    request.options.top_p.should eq(0.9)
    request.options.seed.should eq(7_u64)
  end

  # Upstream writes the field only when it is not the default
  # (`skip_serializing_if = "GenerationOptions::is_default"`), so a v0.43 document
  # stays exactly what it was.
  it "stays off the wire while the options are default" do
    payload = JSON.parse(a_request_without_options.to_json).as_h

    payload.has_key?("options").should be_false
  end

  it "is written in the options' own shape when it carries any" do
    payload = JSON.parse(an_optioned_request.to_json).as_h

    payload["options"].should eq(JSON.parse(%({
      "reasoning": {"effort": "high"},
      "cache": null,
      "service_tier": null,
      "verbosity": null,
      "parallel_tool_calls": null,
      "top_p": 0.9,
      "seed": 7
    })))
  end

  it "reads its options back, and starts without them when a document states none" do
    roundtrip = Request.from_json(an_optioned_request.to_json)
    roundtrip.options.should eq(an_optioned_request.options)
    roundtrip.options.default?.should be_false

    stored = Request.from_json(a_request_without_options.to_json)
    stored.options.default?.should be_true
    stored.to_json.should eq(a_request_without_options.to_json)
  end

  # The builder-style door upstream states as `.options(options)`: a copy with the
  # one field replaced, so a caller can start from a model's request and overlay
  # its own options.
  it "gives back a copy with the options replaced" do
    request = an_optioned_request.options(Options.new.verbosity(Crig::Completion::Options::Verbosity::Low))

    request.options.verbosity.should eq(Crig::Completion::Options::Verbosity::Low)
    request.options.reasoning.should be_nil
    # Every other field is the original's.
    request.model.should eq("gpt-4.1-nano")
    request.temperature.should eq(0.5)
    request.chat_history.size.should eq(1)
  end
end

# The request builder's generation-option shortcuts and its provider-options
# door (upstream's `CompletionRequest` builders in `completion/request.rs`): a
# shortcut sets its one option on a copy of the request's options, and
# `.options` after a shortcut replaces every field.
describe "a completion request's option shortcuts" do
  it "sets one option per shortcut, keeping the others" do
    request = a_request_without_options
      .reasoning(Crig::Completion::Options::Effort::Low)
      .cache(Crig::Completion::Options::CacheRetention::Short)
      .service_tier(Crig::Completion::Options::ServiceTier::Priority)
      .verbosity(Crig::Completion::Options::Verbosity::High)
      .parallel_tool_calls(true)
      .top_p(0.5)
      .seed(3_u64)
      .stop(["x"])
      .on_unsupported(Crig::Completion::Options::OnUnsupported::Error)

    options = request.options
    options.reasoning.should eq(Crig::Completion::Options::Reasoning.effort(Crig::Completion::Options::Effort::Low))
    options.cache.should eq(Crig::Completion::Options::CacheRetention::Short)
    options.service_tier.should eq(Crig::Completion::Options::ServiceTier::Priority)
    options.verbosity.should eq(Crig::Completion::Options::Verbosity::High)
    options.parallel_tool_calls.should eq(true)
    options.top_p.should eq(0.5)
    options.seed.should eq(3_u64)
    options.stop.should eq(["x"])
    options.unsupported_policy.should eq(Crig::Completion::Options::OnUnsupported::Error)
  end

  # upstream `calls_apply_in_order`: `.options` after a shortcut replaces every
  # field, and a shortcut after `.options` sets its one field on top.
  it "applies the options door and the shortcuts in call order" do
    shared = Options.new.reasoning(Crig::Completion::Options::Effort::High).seed(1_u64)

    replaced = a_request_without_options.seed(7_u64).top_p(0.2).options(shared)
    replaced.options.should eq(shared)

    layed = a_request_without_options.options(shared).seed(7_u64)
    layed.options.should eq(shared.seed(7_u64))
  end

  it "replaces the whole provider-options map through its door" do
    options = Crig::Completion::Options::ProviderOptions.new
    request = a_request_without_options.provider_options(options)

    request.provider_options.should eq(options)
    request.options.default?.should be_true
  end

  it "keeps the options a plain constructor leaves unset" do
    Options.new.default?.should be_true
  end
end
