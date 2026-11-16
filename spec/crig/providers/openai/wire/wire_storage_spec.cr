require "../../../../spec_helper"

# The OpenAI family's wires as storable values (upstream derives
# `Serialize`/`Deserialize` on every wire, #2538): each holds the provider's
# configuration rather than a credential, so a stored wire reloads without one
# and takes it again through `OpenAIConfig#with_api_key`.
#
# The port's wires also carry the calling client's identity headers (a
# gateway's session envelope). Those are **not** part of the stored form:
# upstream's structs have no such field, and a session token is a credential. A
# host that needs them re-stamps the wire it builds, which is what the client
# does.
private alias StoredOpenAIConfig = Crig::Providers::OpenAI::OpenAIConfig
private alias StoredOpenAIDialects = Crig::Providers::OpenAI::Wire::Dialects

private def stored_openai_config : StoredOpenAIConfig
  StoredOpenAIConfig.with_key(StoredOpenAIDialects::OPENAI, "sk-stored-openai")
end

private def stored_openai_transcription_request : Crig::TranscriptionRequest
  Crig::TranscriptionRequest.new("audio bytes".to_slice, "audio.mp3")
end

describe "a stored OpenAI wire" do
  it "writes each wire the way upstream derives it" do
    config = stored_openai_config

    verify = JSON.parse(Crig::Providers::OpenAI::Wire::Verify.new(config).to_json)
    verify.as_h.keys.should eq(["provider"])
    verify["provider"]["api_key"].as_s.should eq("[redacted]")
    verify["provider"]["dialect"].as_s.should eq("openai")

    models = JSON.parse(Crig::Providers::OpenAI::Wire::Models.new(config).to_json)
    models.as_h.keys.should eq(["provider"])

    speech = JSON.parse(Crig::Providers::OpenAI::Wire::Speech.new(config, "tts-1").to_json)
    speech.as_h.keys.should eq(%w[provider model])
    speech["model"].as_s.should eq("tts-1")

    transcriptions = JSON.parse(
      Crig::Providers::OpenAI::Wire::Transcriptions.new(config, "whisper-1").to_json,
    )
    transcriptions.as_h.keys.should eq(%w[provider model])
    transcriptions["model"].as_s.should eq("whisper-1")

    embeddings = JSON.parse(
      Crig::Providers::OpenAI::Wire::Embeddings.new(
        config,
        "text-embedding-3-small",
        ndims: 256,
        encoding_format: Crig::Providers::OpenAI::EncodingFormat::Base64,
        user: "user-7",
      ).to_json,
    )
    embeddings.as_h.keys.should eq(%w[provider model ndims encoding_format user])
    embeddings["ndims"].as_i.should eq(256)
    # The encoding names itself the way the wire's enum does.
    embeddings["encoding_format"].as_s.should eq("base64")
    embeddings["user"].as_s.should eq("user-7")

    # No key material anywhere.
    [
      Crig::Providers::OpenAI::Wire::Verify.new(config),
      Crig::Providers::OpenAI::Wire::Models.new(config),
      Crig::Providers::OpenAI::Wire::Speech.new(config, "tts-1"),
      Crig::Providers::OpenAI::Wire::Transcriptions.new(config, "whisper-1"),
      Crig::Providers::OpenAI::Wire::Embeddings.new(config, "text-embedding-3-small"),
    ].each do |wire|
      wire.to_json.should_not contain("sk-stored-openai")
    end
  end

  it "writes an absent option as null rather than dropping the key" do
    stored = JSON.parse(
      Crig::Providers::OpenAI::Wire::Embeddings.new(
        stored_openai_config,
        "text-embedding-3-small",
      ).to_json,
    )

    stored["ndims"].raw.should be_nil
    stored["encoding_format"].raw.should be_nil
    stored["user"].raw.should be_nil
  end

  it "reloads without the credential, and takes one again" do
    live = Crig::Providers::OpenAI::Wire::Transcriptions.new(stored_openai_config, "whisper-1")
    reloaded = Crig::Providers::OpenAI::Wire::Transcriptions.from_json(live.to_json)

    reloaded.model.should eq("whisper-1")
    reloaded.provider.api_key.expose.should be_empty

    restored = Crig::Providers::OpenAI::Wire::Transcriptions.new(
      reloaded.provider.with_api_key("sk-live-openai"),
      reloaded.model,
    )
    encoded = restored.encode(stored_openai_transcription_request, Crig::Wire::Mode::Unary)
    encoded.request.headers["Authorization"].should eq("Bearer sk-live-openai")
  end

  it "stores the Responses wire, and rebuilds the same request" do
    config = StoredOpenAIConfig.with_key(
      Crig::Providers::OpenAI::Wire::Dialects::XAI,
      "xai-stored-key",
    )
    live = config.responses("grok-4")

    stored = live.to_json
    stored.should_not contain("xai-stored-key")
    shape = JSON.parse(stored)
    shape.as_h.keys.sort.should eq(%w[model provider strict_tools system_instructions tools])
    shape["model"].as_s.should eq("grok-4")
    shape["tools"].as_a.should be_empty
    shape["strict_tools"].as_bool.should be_false
    shape["system_instructions"].as_s.should eq("input_system_messages")

    reloaded = Crig::Providers::OpenAI::Responses.from_json(stored)
    reloaded.provider.api_key.expose.should be_empty
    reloaded.model.should eq("grok-4")
    # The dialect carries the contract, the path and the endpoint's quirks, so a
    # reloaded wire addresses the same place the live one did.
    reloaded.contract.should eq(Crig::Providers::OpenAI::Wire::ResponsesContract::Xai)
    reloaded.path.should eq("/v1/responses")
    reloaded.system_instructions.should eq(
      Crig::Providers::OpenAI::SystemInstructionsPlacement::InputSystemMessages,
    )

    restored = Crig::Providers::OpenAI::Responses.new(
      reloaded.provider.with_api_key("xai-stored-key"),
      reloaded.model,
      tools: reloaded.tools,
      strict_tools: reloaded.strict_tools?,
      system_instructions: reloaded.system_instructions,
    )
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("say hi")],
    )
    live_encoded = live.encode(request, Crig::Wire::Mode::Unary)
    restored_encoded = restored.encode(request, Crig::Wire::Mode::Unary)

    restored_encoded.request.resource.should eq(live_encoded.request.resource)
    restored_encoded.request.headers["Authorization"].should eq("Bearer xai-stored-key")
    JSON.parse(String.new(restored_encoded.body.bytes.not_nil!)).should eq(
      JSON.parse(String.new(live_encoded.body.bytes.not_nil!)),
    )
  end

  it "stores the Chat wire, and rebuilds the same request" do
    config = stored_openai_config
    live = config.chat("gpt-4.1-nano").with_strict_tools.with_tool_result_array_content

    stored = live.to_json
    stored.should_not contain("sk-stored-openai")
    shape = JSON.parse(stored)
    shape.as_h.keys.sort.should eq(
      %w[model prompt_caching provider strict_tools tool_result_array_content],
    )
    shape["model"].as_s.should eq("gpt-4.1-nano")
    shape["strict_tools"].as_bool.should be_true
    shape["tool_result_array_content"].as_bool.should be_true
    shape["prompt_caching"].as_bool.should be_false

    reloaded = Crig::Providers::OpenAI::Wire::Chat::ChatWire.from_json(stored)
    reloaded.provider.api_key.expose.should be_empty
    reloaded.model.should eq("gpt-4.1-nano")
    # The configuration carries the dialect, so every endpoint fact a reloaded
    # wire needs is the one the live wire had.
    reloaded.provider_name.should eq("openai")
    reloaded.quirks.should eq(config.dialect.quirks.chat)
    reloaded.request_id_header.should eq("x-request-id")
    reloaded.strict_tools?.should be_true
    reloaded.tool_result_array_content?.should be_true
    reloaded.prompt_caching?.should be_false

    restored = Crig::Providers::OpenAI::Wire::Chat::ChatWire.new(
      reloaded.provider.with_api_key("sk-stored-openai"),
      reloaded.model,
      strict_tools: reloaded.strict_tools?,
      tool_result_array_content: reloaded.tool_result_array_content?,
      prompt_caching: reloaded.prompt_caching?,
    )
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("say hi")],
    )
    live_encoded = live.encode(request, Crig::Wire::Mode::Unary)
    restored_encoded = restored.encode(request, Crig::Wire::Mode::Unary)

    restored_encoded.request.resource.should eq(live_encoded.request.resource)
    restored_encoded.request.headers["Authorization"].should eq("Bearer sk-stored-openai")
    restored_encoded.route.should eq(live_encoded.route)
    JSON.parse(String.new(restored_encoded.body.bytes.not_nil!)).should eq(
      JSON.parse(String.new(live_encoded.body.bytes.not_nil!)),
    )
  end

  it "does not store the Chat wire's calling client envelope" do
    stamped = stored_openai_config.chat("gpt-4.1-nano")
      .with_headers({"session_id" => "copilot-session-token"})

    stored = stamped.to_json
    stored.should_not contain("copilot-session-token")
    stamped.encode(
      Crig::Completion::Request::CompletionRequest.new(
        chat_history: [Crig::Completion::Message.user("say hi")],
      ),
      Crig::Wire::Mode::Unary,
    ).request.headers["session_id"].should eq("copilot-session-token")

    reloaded = Crig::Providers::OpenAI::Wire::Chat::ChatWire.from_json(stored)
    reloaded.headers.should be_empty
    reloaded.with_headers({"session_id" => "copilot-session-token"}).headers[
      "session_id",
    ].should eq("copilot-session-token")
  end

  it "does not store the calling client's identity headers" do
    # A gateway's session envelope rides on the wire the client builds, not on
    # the stored one: it is a credential, and upstream's structs have no such
    # field.
    stamped = Crig::Providers::OpenAI::Wire::Transcriptions.new(
      stored_openai_config,
      "whisper-1",
    ).with_headers({"session_id" => "copilot-session-token"})

    stored = stamped.to_json
    stored.should_not contain("copilot-session-token")
    pushed = stamped.encode(stored_openai_transcription_request, Crig::Wire::Mode::Unary)
    pushed.request.headers["session_id"].should eq("copilot-session-token")

    reloaded = Crig::Providers::OpenAI::Wire::Transcriptions.from_json(stored)
    reloaded.headers.should be_empty
    restored = reloaded.with_headers({"session_id" => "copilot-session-token"})
    restored.encode(stored_openai_transcription_request, Crig::Wire::Mode::Unary)
      .request.headers["session_id"].should eq("copilot-session-token")
  end

  it "encodes the same request after a store and reload" do
    config = stored_openai_config
    live = Crig::Providers::OpenAI::Wire::Embeddings.new(
      config,
      "text-embedding-3-small",
      ndims: 256,
    )
    reloaded = Crig::Providers::OpenAI::Wire::Embeddings.from_json(live.to_json)
    reloaded.ndims.should eq(256)

    restored = Crig::Providers::OpenAI::Wire::Embeddings.new(
      reloaded.provider.with_api_key("sk-stored-openai"),
      reloaded.model,
      ndims: reloaded.ndims,
      encoding_format: reloaded.encoding_format,
      user: reloaded.user,
    )
    request = ["one", "two"]
    live_encoded = live.encode(request, Crig::Wire::Mode::Unary)
    restored_encoded = restored.encode(request, Crig::Wire::Mode::Unary)

    restored_encoded.request.resource.should eq(live_encoded.request.resource)
    JSON.parse(String.new(restored_encoded.body.bytes.not_nil!)).should eq(
      JSON.parse(String.new(live_encoded.body.bytes.not_nil!)),
    )
  end
end
