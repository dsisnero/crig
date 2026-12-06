require "../../../spec_helper"
require "log/spec"

# Ported from `providers/openai/options/tests.rs` (v0.44.0, #2616): GPT-6's
# sampling and Chat Completions tool rules, read off the catalog's own data.
# The four GPT-6 models' sampling is `reasoning_off`, Astra and 6.1 Sol cannot
# turn reasoning off, and their documented default effort is `medium`.
#
# The check reads the final body, so a key `additional_params` sets is sent as
# written while a field rig wrote from a typed source is left out under
# `OnUnsupported::Ignore`.
private alias OcC = Crig::Completion
private alias OcOptions = Crig::Providers::OpenAI::OpenAiOptions
private alias OcChat = Crig::Providers::OpenAI::ChatOptions
private alias OcGen = Crig::Completion::Options::GenerationOptions
private alias OcPolicy = Crig::Completion::Options::OnUnsupported
private alias OcO = Crig::Providers::OpenAI

private def oc_chat_wire(model : String) : OcO::Wire::Chat::ChatWire
  OcO::OpenAIConfig.with_key(OcO::Wire::Dialects::OPENAI, "sk-test").chat(model)
end

private def oc_responses_wire(model : String) : OcO::Responses
  OcO::OpenAIConfig.with_key(OcO::Wire::Dialects::OPENAI, "sk-test").responses(model)
end

private def oc_request(additional : JSON::Any? = nil, temperature : Float64? = nil) : OcC::Request::CompletionRequest
  OcC::Request::CompletionRequest.new(
    chat_history: [OcC::Message.user("hi")],
    additional_params: additional,
    temperature: temperature,
  )
end

private def oc_with_tool(request : OcC::Request::CompletionRequest) : OcC::Request::CompletionRequest
  OcC::Request::CompletionRequest.new(
    chat_history: request.chat_history,
    additional_params: request.additional_params,
    temperature: request.temperature,
    tools: [
      OcC::ToolDefinition.new(
        "lookup",
        "Look something up.",
        JSON.parse(%({"type":"object","properties":{}})),
      ),
    ],
  )
end

# `request` with its policy stated, so the catalog's refusals apply: a request
# that sets no generation option is sent as built. (The `reasoning` option is
# not mapped on this wire yet — that is the registered options-mapping slice —
# so an effort is stated in `additional_params`, where the body check reads it.)
private def oc_checks_on(request : OcC::Request::CompletionRequest) : OcC::Request::CompletionRequest
  request.options(OcGen.new.on_unsupported(OcPolicy::Error))
end

# `request` with the `Ignore` policy and no other option.
private def oc_lenient(request : OcC::Request::CompletionRequest) : OcC::Request::CompletionRequest
  request.options(OcGen.new.on_unsupported(OcPolicy::Ignore))
end

private def oc_refusal(wire, request : OcC::Request::CompletionRequest) : String
  error = expect_raises(Crig::EncodeError) { extension_encoded_body(wire, request, Crig::Wire::Mode::Unary) }
  error.message.to_s
end

describe "OpenAI's catalog body checks" do
  it "refuses GPT-6 sampling while the model reasons by default" do
    [OcO::GPT_6_ASTRA, OcO::GPT_6_SOL, OcO::GPT_6_LUNA].each do |model|
      with_temperature = oc_checks_on(oc_request(temperature: 0.2))
      [oc_chat_wire(model), oc_responses_wire(model)].each do |wire|
        message = oc_refusal(wire, with_temperature)
        message.should contain("`temperature`")
        message.should contain(model)
        message.should contain("openai")
      end
      # A sampling key the request passes raw is refused the same way, by its
      # own name, on both endpoints.
      oc_refusal(oc_responses_wire(model), oc_checks_on(oc_request(additional: JSON.parse(%({"top_p": 0.9})))))
        .should contain("`top_p`")
      {
        "top_p"        => JSON.parse("0.9"),
        "top_logprobs" => JSON.parse("2"),
        "logprobs"     => JSON.parse("true"),
      }.each do |field, value|
        oc_refusal(oc_chat_wire(model), oc_checks_on(oc_request(additional: JSON.parse({field => value}.to_json))))
          .should contain("`#{field}`")
      end
    end
  end

  it "sends a request with no generation option as built" do
    [OcO::GPT_6_ASTRA, OcO::GPT_6_SOL, OcO::GPT_6_LUNA].each do |model|
      body = extension_encoded_body(
        oc_chat_wire(model),
        oc_with_tool(oc_request(additional: JSON.parse(%({"top_p":0.9})), temperature: 0.2)),
        Crig::Wire::Mode::Unary,
      )
      body["temperature"].as_f.should eq(0.2)
      body["top_p"].as_f.should eq(0.9)
      body["tools"][0]["function"]["name"].as_s.should eq("lookup")

      body = extension_encoded_body(
        oc_responses_wire(model),
        oc_request(additional: JSON.parse(%({"top_logprobs":2})), temperature: 0.2),
        Crig::Wire::Mode::Unary,
      )
      body["temperature"].as_f.should eq(0.2)
      body["top_logprobs"].as_i.should eq(2)
    end
  end

  it "turns the checks on when only a policy is set" do
    request = oc_request(temperature: 0.2)
    oc_refusal(oc_chat_wire(OcO::GPT_6_SOL), request.options(OcGen.new.on_unsupported(OcPolicy::Error)))
      .should contain("`temperature`")

    Log.capture do |logs|
      body = extension_encoded_body(oc_chat_wire(OcO::GPT_6_SOL), oc_lenient(request), Crig::Wire::Mode::Unary)
      body["temperature"]?.should be_nil
      logs.check(:warn, /option=temperature/)
    end

    body = extension_encoded_body(oc_chat_wire(OcO::GPT_6_SOL), request, Crig::Wire::Mode::Unary)
    body["temperature"].as_f.should eq(0.2)
  end

  it "warns once per refused field under Ignore, dropping typed ones only" do
    typed = oc_lenient(oc_request(additional: JSON.parse(%({"top_p":0.9})), temperature: 0.2))
    [oc_chat_wire(OcO::GPT_6_SOL), oc_responses_wire(OcO::GPT_6_SOL)].each do |wire|
      Log.capture do |logs|
        body = extension_encoded_body(wire, typed, Crig::Wire::Mode::Unary)
        body["temperature"]?.should be_nil
        # The raw key is sent as written.
        body["top_p"].as_f.should eq(0.9)
        logs.check(:warn, /option=temperature/)
        logs.check(:warn, /option=top_p/)
      end
    end

    # A key additional_params wrote is sent as written, with a warning that says so.
    raw = oc_lenient(oc_request(additional: JSON.parse(%({"top_p":0.9,"logprobs":true}))))
    Log.capture do |logs|
      body = extension_encoded_body(oc_chat_wire(OcO::GPT_6_LUNA), raw, Crig::Wire::Mode::Unary)
      body["top_p"].as_f.should eq(0.9)
      body["logprobs"].as_bool.should be_true
      logs.check(:warn, /sent as written/)
    end

    # A raw key over a typed one is the raw key, so it is sent.
    both = oc_lenient(oc_request(additional: JSON.parse(%({"temperature":0.7})), temperature: 0.2))
    body = extension_encoded_body(oc_chat_wire(OcO::GPT_6_SOL), both, Crig::Wire::Mode::Unary)
    body["temperature"].as_f.should eq(0.7)
  end

  it "samples at effort none on the models that can turn reasoning off" do
    [OcO::GPT_6_SOL, OcO::GPT_6_LUNA].each do |model|
      off = oc_checks_on(oc_request(additional: JSON.parse(%({"reasoning_effort":"none"})), temperature: 0.2))
      body = extension_encoded_body(oc_chat_wire(model), off, Crig::Wire::Mode::Unary)
      body["temperature"].as_f.should eq(0.2)
      body["reasoning_effort"].as_s.should eq("none")

      off = oc_checks_on(oc_request(additional: JSON.parse(%({"reasoning":{"effort":"none"}})), temperature: 0.2))
      body = extension_encoded_body(oc_responses_wire(model), off, Crig::Wire::Mode::Unary)
      body["temperature"].as_f.should eq(0.2)
    end
  end

  it "does not suggest effort none to a model that cannot disable reasoning" do
    message = oc_refusal(oc_responses_wire(OcO::GPT_6_ASTRA), oc_checks_on(oc_request(temperature: 0.2)))
    message.should_not contain("to `none`")
  end

  it "refuses Chat Completions tools where the model cannot turn reasoning off" do
    oc_refusal(oc_chat_wire(OcO::GPT_6_ASTRA), oc_checks_on(oc_with_tool(oc_request)))
      .should contain("Responses")

    Log.capture do |logs|
      body = extension_encoded_body(
        oc_chat_wire(OcO::GPT_6_ASTRA),
        oc_lenient(oc_with_tool(oc_request)),
        Crig::Wire::Mode::Unary,
      )
      body["tools"].as_a.size.should eq(1)
      logs.check(:warn, /option=tools/)
    end

    # Sol can turn reasoning off, so the request reaches the API at its default
    # effort: no refusal names tools.
    body = extension_encoded_body(
      oc_chat_wire(OcO::GPT_6_SOL),
      oc_checks_on(oc_with_tool(oc_request)),
      Crig::Wire::Mode::Unary,
    )
    body["tools"].as_a.size.should eq(1)
  end

  it "refuses a typed logprobs on a reasoning model, and leaves it out under Ignore" do
    options = OcOptions.new.chat(OcChat.new.logprobs(true))
    request = oc_request.provider_option(options)
    oc_refusal(oc_chat_wire(OcO::GPT_6_SOL), oc_checks_on(request)).should contain("`logprobs`")

    lenient = request.options(OcGen.new.on_unsupported(OcPolicy::Ignore))
    body = extension_encoded_body(oc_chat_wire(OcO::GPT_6_SOL), lenient, Crig::Wire::Mode::Unary)
    body["logprobs"]?.should be_nil

    unset = extension_encoded_body(oc_chat_wire(OcO::GPT_6_SOL), request, Crig::Wire::Mode::Unary)
    unset["logprobs"].as_bool.should be_true

    off = oc_checks_on(oc_request(additional: JSON.parse(%({"reasoning_effort":"none"}))))
      .provider_option(options)
    body = extension_encoded_body(oc_chat_wire(OcO::GPT_6_SOL), off, Crig::Wire::Mode::Unary)
    body["logprobs"].as_bool.should be_true
  end

  it "still rejects sampling when the body states an effort other than none" do
    chat_request = oc_checks_on(oc_request(additional: JSON.parse(%({"reasoning_effort":"high"})), temperature: 0.2))
    oc_refusal(oc_chat_wire(OcO::GPT_6_SOL), chat_request).should contain("`temperature`")

    responses_request = oc_checks_on(oc_request(additional: JSON.parse(%({"reasoning":{"effort":"low"}})), temperature: 0.2))
    oc_refusal(oc_responses_wire(OcO::GPT_6_LUNA), responses_request).should contain("`temperature`")
  end

  it "carries Responses tools at any effort" do
    # The tool refusal is a Chat Completions rule: Astra's Responses route takes
    # the tools its Chat route cannot.
    body = extension_encoded_body(
      oc_responses_wire(OcO::GPT_6_ASTRA),
      oc_checks_on(oc_with_tool(oc_request)),
      Crig::Wire::Mode::Unary,
    )
    body["tools"].as_a.size.should eq(1)
  end

  it "leaves a model without those catalog rules unchecked" do
    body = extension_encoded_body(
      oc_chat_wire("gpt-4o"),
      oc_checks_on(oc_request(temperature: 0.2)),
      Crig::Wire::Mode::Unary,
    )
    body["temperature"].as_f.should eq(0.2)
  end

  it "follows a per-request model override" do
    # The check reads the body's model, so a request that overrides the wire's
    # model is checked against the model it actually addresses.
    request = oc_checks_on(oc_request(temperature: 0.2))
    request = OcC::Request::CompletionRequest.new(
      chat_history: request.chat_history,
      temperature: request.temperature,
      options: request.options,
      model: OcO::GPT_6_SOL,
    )
    oc_refusal(oc_chat_wire("gpt-4o"), request).should contain("`temperature`")
  end
end
