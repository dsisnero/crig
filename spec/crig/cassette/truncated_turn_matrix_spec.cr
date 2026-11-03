require "../../spec_helper"

# The truncated-turn matrix (upstream
# `crates/rig-cassette/tests/providers/openai/cassette/truncated_turn_matrix.rs`,
# #2538): a reasoning model whose output budget is spent entirely on hidden
# reasoning answers with an empty message and `finish_reason: "length"`. The
# unary path must keep that diagnostic instead of calling the reply malformed,
# the streamed path must agree with it, and the agent surface must report the
# budget in words rather than the old opaque provider error.
#
# Every cell replays a recorded exchange, so the shape under test is the one
# the provider actually sent. `Cassette.matrix` selects the matrix's own
# directory: a cell names its case, not the whole corpus.
private LONG_PROMPT = "Write a 500 word essay about maple trees."
private TINY_CAP    = 16_i64

private def truncation_wire(model : String) : Crig::Providers::OpenAI::Wire::Chat::ChatWire
  Crig::Providers::OpenAI::OpenAIConfig
    .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "sk-test")
    .chat(model)
end

private def truncation_responses_wire(model : String)
  Crig::Providers::OpenAI::OpenAIConfig
    .with_key(Crig::Providers::OpenAI::Wire::Dialects::OPENAI, "sk-test")
    .responses(model)
end

private def truncation_prompt(
  text : String = LONG_PROMPT,
  max_tokens : Int64? = TINY_CAP,
  additional_params : JSON::Any? = nil,
  tools : Array(Crig::Completion::ToolDefinition) = [] of Crig::Completion::ToolDefinition,
) : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user(text)],
    tools: tools,
    max_tokens: max_tokens,
    additional_params: additional_params,
  )
end

# The `add` tool the tools-present cell recorded.
private def truncation_add_tool : Crig::Completion::ToolDefinition
  Crig::Completion::ToolDefinition.new(
    "add",
    "Add x and y together",
    JSON.parse(
      %({"properties":{"x":{"description":"The first number to add","type":"number"},) +
      %("y":{"description":"The second number to add","type":"number"}},"required":["x","y"],"type":"object"})
    ),
  )
end

# Call the recorded cassette of one cell with the wire it was recorded against
# and hand back the folded response, verifying the recording was read whole.
private def replay_call(
  cell : String,
  wire,
  request : Crig::Completion::Request::CompletionRequest,
)
  Crig::Cassette.replay(cell) do |_client, recording|
    model = Crig::Driver::Model.new(
      wire,
      Crig::Driver::HttpTransport.new(Crig::Cassette::ReplayClient.new(recording)),
    )
    response = model.call(request)
    recording.verify!
    response
  end
end

# The streamed shape of the same call: every item read, the terminal record
# folded.
private def replay_stream(
  cell : String,
  wire,
  request : Crig::Completion::Request::CompletionRequest,
)
  Crig::Cassette.replay(cell) do |_client, recording|
    model = Crig::Driver::Model.new(
      wire,
      Crig::Driver::HttpTransport.new(Crig::Cassette::ReplayClient.new(recording)),
    )
    stream = model.stream(request)
    text = String.build do |io|
      while item = stream.next_item
        if (event = item.event) && event.event.text?
          io << (event.text || "")
        end
      end
    end
    response = stream.finish
    recording.verify!
    {text, response}
  end
end

private def length_reason : Crig::Completion::FinishReason
  Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Length)
end

# A completion model over a driver model, so the agent surface can be driven
# from the same recorded transport the wire cells use.
private alias TruncationWire = Crig::Providers::OpenAI::Wire::Chat::ChatWire
private alias TruncationTransport = Crig::Driver::HttpTransport(Crig::Cassette::ReplayClient)
private alias TruncationModel = Crig::Driver::Model(TruncationWire, TruncationTransport)

private struct TruncationCompletionModel
  include Crig::Completion::CompletionModel

  def initialize(@model : TruncationModel)
  end

  def completion(request : Crig::Completion::Request::CompletionRequest)
    @model.call(request)
  end

  def stream(request : Crig::Completion::Request::CompletionRequest)
    @model.stream(request)
  end

  def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
    Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt)
  end
end

private def stop_reason : Crig::Completion::FinishReason
  Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop)
end

describe "Crig::Cassette.matrix" do
  it "selects one matrix directory's cells" do
    cells = Crig::Cassette.matrix("openai/truncated_turn_matrix")

    cells.should contain("chat_blocking_reasoning_budget_exhausted")
    cells.should contain("responses_blocking_partial_text_truncation")
    # A matrix spec names only its own directory, never the whole corpus.
    cells.size.should eq(16)
    cells.should eq(cells.sort)
  end

  it "fails when the directory holds no cassette" do
    expect_raises(Crig::Cassette::ParseError, /no cassette matrix/) do
      Crig::Cassette.matrix("openai/no_such_matrix")
    end
  end
end

describe "truncated turn matrix — Chat Completions blocking" do
  it "keeps the reason and the empty choice of a reasoning budget cut" do
    response = replay_call(
      "openai/truncated_turn_matrix/chat_blocking_reasoning_budget_exhausted",
      truncation_wire("gpt-5-nano"),
      truncation_prompt,
    )

    response.finish_reason.should eq(length_reason)
    response.choice.should be_empty
    response.usage.output_tokens.should eq(TINY_CAP)
  end

  it "does the same for o4-mini" do
    response = replay_call(
      "openai/truncated_turn_matrix/chat_blocking_o4_mini_budget_exhausted",
      truncation_wire("o4-mini"),
      truncation_prompt,
    )

    response.finish_reason.should eq(length_reason)
    response.choice.should be_empty
  end

  it "does the same for gpt-5.1 at high effort" do
    response = replay_call(
      "openai/truncated_turn_matrix/chat_blocking_gpt_5_1_budget_exhausted",
      truncation_wire("gpt-5.1"),
      truncation_prompt(additional_params: JSON.parse(%({"reasoning_effort":"high"}))),
    )

    response.finish_reason.should eq(length_reason)
    response.choice.should be_empty
  end

  it "keeps the usage, including the reasoning tokens that spent the cap" do
    response = replay_call(
      "openai/truncated_turn_matrix/chat_blocking_usage_survives_the_empty_turn",
      truncation_wire("gpt-5-nano"),
      truncation_prompt,
    )

    response.usage.input_tokens.try { |n| n > 0_i64 }.should be_true
    response.usage.output_tokens.should eq(TINY_CAP)
    response.usage.reasoning_tokens.try { |n| n > 0_i64 }.should be_true
    response.finish_reason.should eq(length_reason)
  end

  it "reports the same turn through raw and the normalized view" do
    response = replay_call(
      "openai/truncated_turn_matrix/chat_blocking_raw_and_normalized_agree",
      truncation_wire("gpt-5-nano"),
      truncation_prompt,
    )

    raw = response.raw_response
    raw["choices"].as_a.first["finish_reason"].as_s.should eq("length")
    raw["choices"].as_a.first["message"]["content"].as_s.should eq("")
    response.finish_reason.should eq(length_reason)
  end

  it "treats an empty choice as a cut, not a refusal to answer, when tools were present" do
    response = replay_call(
      "openai/truncated_turn_matrix/chat_blocking_tools_present_budget_exhausted",
      truncation_wire("gpt-5-nano"),
      truncation_prompt(text: "What is 3 + 4? Use the add tool.", tools: [truncation_add_tool]),
    )

    response.finish_reason.should eq(length_reason)
    response.choice.should be_empty
  end

  it "keeps the partial text of a non-reasoning truncation" do
    response = replay_call(
      "openai/truncated_turn_matrix/chat_blocking_partial_text_truncation",
      truncation_wire("gpt-4o-mini"),
      truncation_prompt,
    )

    response.finish_reason.should eq(length_reason)
    text = response.choice.compact_map(&.text).map(&.text).join
    text.strip.empty?.should be_false
  end

  it "leaves an ordinary completed turn alone" do
    response = replay_call(
      "openai/truncated_turn_matrix/chat_blocking_completed_turn_is_unaffected",
      truncation_wire("gpt-4o-mini"),
      truncation_prompt(text: "Reply with the word OK.", max_tokens: nil),
    )

    response.finish_reason.should eq(stop_reason)
    response.choice.should_not be_empty
  end
end

describe "truncated turn matrix — agent surface" do
  it "reports the budget instead of an opaque provider error" do
    Crig::Cassette.replay("openai/truncated_turn_matrix/chat_blocking_agent_reports_the_truncation") do |_client, recording|
      model = Crig::Driver::Model.new(
        truncation_wire("gpt-5-nano"),
        Crig::Driver::HttpTransport.new(Crig::Cassette::ReplayClient.new(recording)),
      )
      agent = Crig::AgentBuilder(TruncationCompletionModel).new(
        TruncationCompletionModel.new(model)
      ).max_tokens(TINY_CAP).build

      error = expect_raises(Crig::Completion::PromptError) do
        agent.prompt(LONG_PROMPT).send
      end
      recording.verify!

      message = error.message.to_s
      message.should contain("finish_reason=Length")
      message.should contain("max_tokens")
      # The opaque provider-layer wording must no longer be what surfaces.
      message.should_not contain("no message or tool call")
    end
  end
end

describe "truncated turn matrix — Responses API controls" do
  # The rule the Chat surface copied: an incomplete Responses turn keeps its
  # length reason instead of failing as empty.
  it "keeps the length reason of an incomplete blocking reply" do
    response = replay_call(
      "openai/truncated_turn_matrix/responses_blocking_reasoning_budget_exhausted",
      truncation_responses_wire("gpt-5-nano"),
      truncation_prompt,
    )

    response.finish_reason.should eq(length_reason)
  end

  it "keeps it on the streamed reply too" do
    _, terminal = replay_stream(
      "openai/truncated_turn_matrix/responses_streaming_reasoning_budget_exhausted",
      truncation_responses_wire("gpt-5-nano"),
      truncation_prompt,
    )

    terminal.finish_reason.should eq(length_reason)
  end

  it "keeps the partial text of a non-reasoning truncation" do
    response = replay_call(
      "openai/truncated_turn_matrix/responses_blocking_partial_text_truncation",
      truncation_responses_wire("gpt-4o-mini"),
      truncation_prompt,
    )

    response.finish_reason.should eq(length_reason)
    text = response.choice.compact_map(&.text).map(&.text).join
    text.strip.empty?.should be_false
  end

  it "agrees across both API surfaces on one prompt, cap and cassette" do
    Crig::Cassette.replay("openai/truncated_turn_matrix/cross_surface_truncation_parity") do |_client, recording|
      transport = Crig::Driver::HttpTransport.new(Crig::Cassette::ReplayClient.new(recording))
      responses = Crig::Driver::Model.new(truncation_responses_wire("gpt-5-nano"), transport).call(truncation_prompt)
      chat = Crig::Driver::Model.new(truncation_wire("gpt-5-nano"), transport).call(truncation_prompt)
      recording.verify!

      responses.finish_reason.should eq(length_reason)
      chat.finish_reason.should eq(responses.finish_reason)
    end
  end
end

describe "truncated turn matrix — Chat Completions streaming" do
  it "yields no text but a length terminal record" do
    text, terminal = replay_stream(
      "openai/truncated_turn_matrix/chat_streaming_reasoning_budget_exhausted",
      truncation_wire("gpt-5-nano"),
      truncation_prompt,
    )

    text.should eq("")
    terminal.finish_reason.should eq(length_reason)
  end

  it "keeps partial text on the streamed non-reasoning truncation" do
    text, terminal = replay_stream(
      "openai/truncated_turn_matrix/chat_streaming_partial_text_truncation",
      truncation_wire("gpt-4o-mini"),
      truncation_prompt,
    )

    text.empty?.should be_false
    terminal.finish_reason.should eq(length_reason)
  end

  it "agrees with the blocking transport on one prompt, cap and cassette" do
    # One cassette holds both shapes of the turn: the unary body first, then
    # the stream. Both are read from the same recording, in order.
    Crig::Cassette.replay("openai/truncated_turn_matrix/chat_transports_agree_on_truncation") do |_client, recording|
      model = Crig::Driver::Model.new(
        truncation_wire("gpt-5-nano"),
        Crig::Driver::HttpTransport.new(Crig::Cassette::ReplayClient.new(recording)),
      )

      blocking = model.call(truncation_prompt)
      stream = model.stream(truncation_prompt)
      text = String.build do |io|
        while item = stream.next_item
          if (event = item.event) && event.event.text?
            io << (event.text || "")
          end
        end
      end
      terminal = stream.finish
      recording.verify!

      blocking.finish_reason.should eq(length_reason)
      terminal.finish_reason.should eq(blocking.finish_reason)
      blocking.choice.compact_map(&.text).map(&.text).join.should eq(text)
    end
  end
end
