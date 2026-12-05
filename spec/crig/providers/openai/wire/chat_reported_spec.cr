require "../../../../spec_helper"

# Ported from `providers/openai/wire/chat/reported/tests.rs` (v0.44.0):
# citations and reported cost on the Chat wire, from the recordings that carry
# them (Perplexity, Venice, OpenRouter) and from hand-built frames for the
# shapes no recording carries yet: the `url_citation` annotations, Mistral
# `reference` chunks, Z.AI `web_search`, xAI's `cost_in_usd_ticks` and a
# gateway's top-level `cost`.
#
# Every cell that can be checked both ways asserts that a streamed reply and
# the unary document it rebuilds give the same citations and cost.
private alias RpC = Crig::Completion
private alias RpW = Crig::Providers::OpenAI::Wire
private alias RpChat = Crig::Providers::OpenAI::Wire::Chat

private def rp_wire(dialect : RpW::Dialect, model : String) : RpChat::ChatWire
  Crig::Providers::OpenAI::OpenAIConfig.with_key(dialect, "key").chat(model)
end

# Each text block's citations, in order.
private def rp_citations(response : RpC::CompletionResponse(JSON::Any)) : Array(Array(RpC::Citation))
  response.choice.compact_map { |content| content.text.try(&.citations) }
end

# A citation of a whole block by the page at `url`.
private def rp_url(url : String) : RpC::Source
  RpC::Source.new(RpC::SourceLocation.url(url))
end

# Fold a stream, then its rebuilt unary document as a unary reply, and check
# both give the same citations and cost.
private def rp_streamed_and_refolded(
  wire : RpChat::ChatWire,
  frames : Array(Crig::HttpClient::WireFrame),
) : RpC::CompletionResponse(JSON::Any)
  streamed = extension_streamed_reply(wire, frames)
  refolded = extension_reply(wire, streamed.raw.to_json)
  rp_citations(streamed).should eq(rp_citations(refolded))
  streamed.usage.cost.should eq(refolded.usage.cost)
  streamed
end

# `chunks` as the frames of one stream, `[DONE]` included (upstream
# `chat_stream`).
private def rp_stream(chunks : Array(String)) : Array(Crig::HttpClient::WireFrame)
  extension_chat_stream(chunks + [CHAT_DONE])
end

# The message annotations OpenAI, OpenRouter's web plugin and MiMo send. No
# Chat recording carries one yet, so the frames are built by hand from the
# documented shape.
private def rp_annotations : JSON::Any
  JSON.parse(<<-JSON)
    [{"type": "url_citation", "url_citation": {"start_index": 0, "end_index": 4,
        "url": "https://rig.rs", "title": "Rig"}},
     {"type": "url_citation", "url_citation": {"start_index": 5, "end_index": 9,
        "url": "https://docs.rig.rs", "title": "Docs", "content": "Rig docs"}},
     {"type": "file_citation", "file_citation": {"file_id": "f"}}]
    JSON
end

private def rp_annotated : Array(RpC::Citation)
  [
    RpC::Citation.new([rp_url("https://rig.rs").title("Rig")]),
    RpC::Citation.new([rp_url("https://docs.rig.rs").title("Docs").cited_text("Rig docs")]),
  ]
end

# A Mistral `reference` chunk's sources: one document per id, in order.
private def rp_reference_citation(ids : Array(String)) : RpC::Citation
  RpC::Citation.new(ids.map { |id| RpC::Source.new(RpC::SourceLocation.document(id: id)) })
end

private def rp_chat_reply(extra : String) : String
  extension_chat_reply(JSON.parse(extra))
end

# The body a request's own fields send, as the driver prepares and encodes it.
private def rp_turn_body(
  wire : RpChat::ChatWire,
  history : Array(RpC::Message),
) : JSON::Any
  request = RpC::Request::CompletionRequest.new(chat_history: history)
  extension_encoded_body(wire, request, Crig::Wire::Mode::Unary)
end

describe "OpenAI Chat wire citations and reported cost" do
  it "cites Perplexity's URL list and reports its cost" do
    body = extension_recorded_reply("perplexity/agent/completion_smoke")
    recorded = JSON.parse(body)
    response = extension_reply(rp_wire(RpW::Dialects::PERPLEXITY, "sonar"), body)

    cited = rp_citations(response)
    cited.size.should eq(1)
    urls = recorded["citations"].as_a
    cited[0].size.should eq(18)
    cited[0].size.should eq(urls.size)
    cited[0].zip(urls) do |(citation, recorded_url)|
      citation.span.should be_nil
      citation.sources.size.should eq(1)
      citation.sources[0].location.should eq(RpC::SourceLocation.url(recorded_url.as_s))
      citation.sources[0].title.should_not be_nil
    end
    cited[0][0].sources[0].should eq(
      rp_url("https://learn.microsoft.com/en-us/windows/dev-environment/rust/overview")
        .title("Get Started With Rust")
    )

    cost = response.usage.cost.not_nil!
    cost.input.should eq(0.00003)
    cost.output.should eq(0.00007)
    cost.total.should eq(0.0051)
    # Perplexity prices no cache, so those parts are unknown, not free.
    {cost.cache_read, cost.cache_write}.should eq({nil, nil})
    # Cost is no token arithmetic: the counters are the recorded ones.
    response.usage.input_tokens.should eq(27)
    response.usage.output_tokens.should eq(74)
  end

  it "cites Perplexity's URL list once across a stream" do
    response = rp_streamed_and_refolded(
      rp_wire(RpW::Dialects::PERPLEXITY, "sonar"),
      extension_recorded_stream(
        "perplexity/raw_stream_capture_matrix/stream_raw_exposes_terminal_usage_and_object"
      ),
    )
    cited = rp_citations(response)
    cited.size.should eq(1)
    cited[0].size.should eq(18)
    cited[0][0].sources[0].location.should eq(
      RpC::SourceLocation.url("https://www.dodorouter.com/docs/integrations/claude-code/")
    )
    cost = response.usage.cost.not_nil!
    {cost.input, cost.output, cost.total}.should eq({0.00001, 0.0, 0.00501})
  end

  it "cites Venice's web search and reports its cost" do
    response = extension_reply(
      rp_wire(RpW::Dialects::VENICE, "qwen3-5-9b"),
      extension_recorded_reply("venice/venice_parameters/web_search_on"),
    )

    cited = rp_citations(response)
    cited.size.should eq(1)
    cited[0].size.should eq(10)
    first = cited[0][0]
    first.span.should be_nil
    first.sources[0].location.should eq(
      RpC::SourceLocation.url("https://en.wikipedia.org/wiki/Rust_(programming_language)")
    )
    first.sources[0].title.should eq("Rust (programming language) - Wikipedia")
    first.sources[0].cited_text.should_not be_nil
    response.usage.cost.should eq(RpC::Cost.from_total(0.0105599))
  end

  it "reports Venice's streamed cost" do
    response = rp_streamed_and_refolded(
      rp_wire(RpW::Dialects::VENICE, "qwen3-5-9b"),
      extension_recorded_stream("venice/streaming/streaming_smoke"),
    )
    response.usage.cost.should eq(RpC::Cost.from_total(0.000_239_400_000_000_000_02))
    rp_citations(response).should eq([[] of RpC::Citation])
  end

  it "reports OpenRouter's cost on both reply shapes" do
    unary = extension_reply(
      rp_wire(RpW::Dialects::OPENROUTER, "openai/gpt-4o-mini"),
      extension_recorded_reply("openrouter/agent/completion_smoke"),
    )
    unary.usage.cost.should eq(RpC::Cost.from_total(0.0000351))
    unary.usage.input_tokens.should eq(38)
    unary.usage.output_tokens.should eq(49)

    streamed = rp_streamed_and_refolded(
      rp_wire(RpW::Dialects::OPENROUTER, "openai/gpt-4o-mini"),
      extension_recorded_stream("openrouter/streaming/example_streaming_prompt"),
    )
    streamed.usage.cost.should eq(RpC::Cost.from_total(0.0000258))
  end

  it "cites url citations as the whole text on both reply shapes" do
    [RpW::Dialects::OPENAI, RpW::Dialects::OPENROUTER, RpW::Dialects::XIAOMIMIMO].each do |dialect|
      unary = extension_reply(
        rp_wire(dialect, "model"),
        rp_chat_reply(%({"choices":[{"message":{"content":"Rig is a crate",) +
                      %("annotations":#{rp_annotations.to_json}}}]})),
      )
      rp_citations(unary).should eq([rp_annotated])

      # OpenAI streams the annotations on a delta after the text.
      streamed = rp_streamed_and_refolded(
        rp_wire(dialect, "model"),
        rp_stream([
          chat_chunk(%({"content":"Rig is "})),
          chat_chunk(%({"content":"a crate"})),
          chat_chunk(%({"annotations":#{rp_annotations.to_json}}), "stop"),
        ]),
      )
      rp_citations(streamed).should eq(rp_citations(unary))
    end
  end

  it "cites Mistral references on the text before them" do
    content = JSON.parse(<<-JSON)
      [{"type": "text", "text": "Rig is a crate"},
       {"type": "reference", "reference_ids": [1, 2]},
       {"type": "text", "text": " for agents"},
       {"type": "reference", "reference_ids": [3]}]
      JSON
    expected = [
      [rp_reference_citation(%w[1 2])],
      [rp_reference_citation(%w[3])],
    ]

    unary = extension_reply(
      rp_wire(RpW::Dialects::MISTRAL, "mistral-medium-latest"),
      rp_chat_reply(%({"choices":[{"message":{"content":#{content.to_json}}}]})),
    )
    rp_citations(unary).should eq(expected)
    # Each reference stays its own replayed block.
    unary.choice.count { |content| content.kind.opaque? }.should eq(2)

    chunks = content.as_a.map { |part| chat_chunk(%({"content":[#{part.to_json}]})) }
    chunks << chat_chunk("{}", "stop")
    streamed = extension_streamed_reply(
      rp_wire(RpW::Dialects::MISTRAL, "mistral-medium-latest"),
      rp_stream(chunks),
    )
    rp_citations(streamed).should eq(expected)
  end

  it "cites Z.AI's web search" do
    response = extension_reply(
      rp_wire(RpW::Dialects::ZAI, "glm-4.6"),
      rp_chat_reply(%({"web_search": [
        {"title": "Rig", "link": "https://rig.rs", "content": "Rig is", "refer": "ref_1"},
        {"title": "Untitled"}
      ]})),
    )
    rp_citations(response).should eq(
      [[RpC::Citation.new([rp_url("https://rig.rs").title("Rig").cited_text("Rig is")])]]
    )
  end

  it "reads xAI's cost ticks as dollars" do
    response = extension_reply(
      rp_wire(RpW::Dialects::XAI, "grok-4"),
      rp_chat_reply(%({"usage": {"cost_in_usd_ticks": 158500000}})),
    )
    response.usage.cost.should eq(RpC::Cost.from_total(0.01585))
    response.usage.input_tokens.should eq(1)
  end

  it "reads a gateway's cost chunk as the turn's cost" do
    response = extension_streamed_reply(
      rp_wire(RpW::Dialects::OPENAI, "gpt-4.1-nano"),
      rp_stream([
        %({"choices":[{"delta":{"content":"Hello","tool_calls":[]}}],"usage":null}),
        %({"choices":[{"delta":{},"finish_reason":"stop"}]}),
        %({"choices":[],"usage":{"prompt_tokens":10,"completion_tokens":5,"total_tokens":15}}),
        %({"choices":[],"x-opencode-type":"inference-cost","cost":"0.00006972"}),
      ]),
    )
    response.usage.cost.should eq(RpC::Cost.from_total(0.00006972))
    response.usage.input_tokens.should eq(10)
    response.usage.output_tokens.should eq(5)
    response.usage.total_tokens.should eq(15)
  end

  it "reads a top-level cost as a string or a number" do
    fields = ->(reply : JSON::Any) { reply.as_h?.try(&.dup) || {} of String => JSON::Any }

    RpChat::Reported.cost(nil, fields.call(JSON.parse(%({"cost": "0.00006972"}))))
      .should eq(RpC::Cost.from_total(0.00006972))
    RpChat::Reported.cost(nil, fields.call(JSON.parse(%({"cost": 0.001}))))
      .should eq(RpC::Cost.from_total(0.001))
    RpChat::Reported.cost(nil, fields.call(JSON.parse(%({"usage": null})))).should be_nil
    RpChat::Reported.cost(nil, fields.call(JSON.parse(%({"cost": "not a number"})))).should be_nil
  end

  it "replays a cited turn unchanged" do
    {
      {RpW::Dialects::OPENAI, "gpt-4.1-nano",
       %({"choices": [{"message": {"content": "Rig is a crate",
           "annotations": #{rp_annotations.to_json}}}]})},
      {RpW::Dialects::MISTRAL, "mistral-medium-latest",
       %({"choices": [{"message": {"content": [
           {"type": "text", "text": "Rig"},
           {"type": "reference", "reference_ids": [1]}]}}]})},
    }.each do |(dialect, model, reply)|
      wire = rp_wire(dialect, model)
      response = extension_reply(wire, rp_chat_reply(reply))
      rp_citations(response).any? { |cited| !cited.empty? }.should be_true

      uncited = response.choice.map do |block|
        text = block.text
        next block unless text

        copy = text
        copy.clear_citations
        RpC::AssistantContent.new(RpC::AssistantContent::Kind::Text, text: copy)
      end
      body = ->(content : Array(RpC::AssistantContent)) do
        rp_turn_body(wire, [
          RpC::Message.user("q"),
          RpC::Message.assistant(response.head.with_content(content)),
        ])
      end
      body.call(response.choice).should eq(body.call(uncited))
    end
  end
end
