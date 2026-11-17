require "../../../../spec_helper"

# The Chat Completions wire's request encoding (ported from
# `providers/openai/wire/chat/tests.rs`, upstream #2538, #2617): the mode
# decides whether the body asks for a stream and how the reply is framed, the
# dialect decides the output-cap spelling, and a dialect that does not accept
# provider file ids refuses one before a request is built.
private def chat_wire(
  provider : String = "openai",
  model : String = "gpt-4.1-nano",
  quirks : Crig::Providers::OpenAI::Wire::Chat::Quirks = Crig::Providers::OpenAI::Wire::Chat::Quirks.openai,
  request_id_header : String? = "x-request-id",
) : Crig::Providers::OpenAI::Wire::Chat::ChatWire
  chat_wire_config(
    provider: provider,
    quirks: quirks,
    request_id_header: request_id_header,
  ).chat(model)
end

private def chat_prompt(text : String = "Reply with exactly the single word: pong") : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user(text)],
    temperature: 0.0,
    max_tokens: 16,
  )
end

private def encoded_body(encoded : Crig::Wire::Encoded) : JSON::Any
  bytes = encoded.body.bytes || raise "a chat request body is bytes"
  JSON.parse(String.new(bytes))
end

private def encoding_wire(
  model : String,
  quirks : Crig::Providers::OpenAI::Wire::Chat::Quirks,
  request : Crig::Completion::Request::CompletionRequest = chat_prompt,
  mode : Crig::Wire::Mode = Crig::Wire::Mode::Unary,
) : JSON::Any
  encoded_body(chat_wire(model: model, quirks: quirks).encode(request, mode))
end

describe Crig::Providers::OpenAI::Wire::Chat::ChatWire do
  it "asks for a stream only when the mode streams" do
    unary = encoding_wire("gpt-4.1-nano", Crig::Providers::OpenAI::Wire::Chat::Quirks.openai)
    unary["stream"]?.should be_nil
    unary["stream_options"]?.should be_nil

    streaming = encoding_wire(
      "gpt-4.1-nano",
      Crig::Providers::OpenAI::Wire::Chat::Quirks.openai,
      mode: Crig::Wire::Mode::Streaming,
    )
    streaming["stream"].as_bool.should be_true
    streaming["stream_options"].should eq(JSON.parse(%({"include_usage":true})))
  end

  it "keeps a caller's explicit stream options" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("hi")],
      additional_params: JSON.parse(%({"stream_options":{"include_usage":false}})),
    )

    body = encoding_wire(
      "gpt-4.1-nano",
      Crig::Providers::OpenAI::Wire::Chat::Quirks.openai,
      request: request,
      mode: Crig::Wire::Mode::Streaming,
    )

    body["stream_options"]["include_usage"].as_bool.should be_false
    body["stream"].as_bool.should be_true
  end

  it "leaves stream options out for a dialect that does not send them" do
    body = encoding_wire(
      "openai/gpt-5.2",
      Crig::Providers::OpenAI::Wire::Chat::Quirks.openrouter,
      mode: Crig::Wire::Mode::Streaming,
    )

    body["stream"].as_bool.should be_true
    body["stream_options"]?.should be_nil
  end

  it "frames the reply by the mode" do
    prompt = chat_prompt
    unary = chat_wire.encode(prompt, Crig::Wire::Mode::Unary)
    streaming = chat_wire.encode(prompt, Crig::Wire::Mode::Streaming)

    unary.framing.should eq(Crig::HttpClient::Framing::Whole)
    streaming.framing.should eq(Crig::HttpClient::Framing::Sse)
  end

  it "spells the output cap by the model family and the dialect" do
    openai = Crig::Providers::OpenAI::Wire::Chat::Quirks.openai
    groq = Crig::Providers::OpenAI::Wire::Chat::Quirks.groq

    encoding_wire("gpt-5.2", openai).as_h.has_key?("max_completion_tokens").should be_true
    encoding_wire("o3-mini", openai).as_h.has_key?("max_completion_tokens").should be_true
    encoding_wire("gpt-4.1-nano", openai).as_h.has_key?("max_tokens").should be_true

    # A dialect whose endpoint was never observed to reject the legacy field
    # keeps sending it, whatever the model is called.
    legacy = encoding_wire("gpt-5.2", groq)
    legacy.as_h.has_key?("max_tokens").should be_true
    legacy.as_h.has_key?("max_completion_tokens").should be_false
  end

  it "lets additional_params override the typed fields on the wire" do
    request = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [Crig::Completion::Message.user("hi")],
      temperature: 0.1,
      additional_params: JSON.parse(%({"temperature": 0.9, "top_p": 0.5})),
    )
    params = Crig::Providers::OpenAI::Chat::OpenAIRequestParams.new("gpt-4o-mini", request)
    body = Crig::Providers::OpenAI::Chat::CompletionRequest
      .from_openai_request_params(params)
      .to_body(false)

    body["temperature"].as_f.should eq(0.9)
    body["top_p"].as_f.should eq(0.5)
  end

  it "refuses a document that is only a provider file id where the dialect does not accept one" do
    with_file_id = Crig::Completion::Request::CompletionRequest.new(
      chat_history: [
        Crig::Completion::Message.new(
          Crig::Completion::Message::Role::User,
          Crig::OneOrMany(Crig::Completion::UserContent | Crig::Completion::AssistantContent).many([
            Crig::Completion::UserContent.document_file_id("file-abc")
              .as(Crig::Completion::UserContent | Crig::Completion::AssistantContent),
          ]),
        ),
      ],
    )

    error = expect_raises(Crig::EncodeError) do
      chat_wire(
        model: "openai/gpt-4o",
        quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.openrouter,
      ).encode(with_file_id, Crig::Wire::Mode::Unary)
    end
    error.message.to_s.should contain("Provider file IDs are not supported for OpenRouter document inputs")

    # Every other dialect on this wire accepts them, so the refusal is
    # OpenRouter's and not the wire's.
    chat_wire(model: "gpt-4.1-nano").encode(with_file_id, Crig::Wire::Mode::Unary)
  end

  it "reports the endpoint it addresses" do
    wire = chat_wire(model: "gpt-4.1-nano")
    encoded = wire.encode(chat_prompt, Crig::Wire::Mode::Unary)

    encoded.request.method.should eq("POST")
    encoded.request.path.should eq("/v1/chat/completions")
    encoded.route.should eq("/chat/completions")
    encoded.request_id_header.should eq("x-request-id")
    encoded.request.headers["Content-Type"].should eq("application/json")

    descriptor = wire.describe
    descriptor.name.should eq("openai")
    descriptor.model.should eq("gpt-4.1-nano")
    descriptor.capabilities.completion.composes_native_output_with_tools?.should be_true
  end

  it "names the decoder of the dialect it belongs to" do
    wire = chat_wire(
      provider: "openrouter",
      quirks: Crig::Providers::OpenAI::Wire::Chat::Quirks.openrouter,
    )

    decoder = wire.decoder
    decoder.should be_a(Crig::Providers::OpenAI::Wire::Chat::StreamDecoder)
    decoder.as(Crig::Providers::OpenAI::Wire::Chat::StreamDecoder).quirks.native_finish_reason?.should be_true
  end
end
