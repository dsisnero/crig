require "../../../spec_helper"

# Cohere's chat request conversion (upstream `providers/cohere/completion.rs`'s
# `TryFrom<(&str, CompletionRequest)> for CohereCompletionRequest`): every
# message of the history reaches the wire — a system message included — a
# document's data is written in sorted key order so the same document always
# encodes to the same bytes, and every tool call and result is spelled the way
# the request's `WireIds` plans it (a provider's id as it is, an id rig issued
# as a request-local alias) so a call and the result answering it pair up.
private alias CohereBody = JSON::Any

private def cohere_converted(
  history : Array(Crig::Completion::Message),
  documents : Array(Crig::Completion::Request::Document) = [] of Crig::Completion::Request::Document,
) : CohereBody
  request = Crig::Completion::Request::CompletionRequest.new(
    chat_history: history,
    documents: documents,
  )
  Crig::Providers::Cohere::CohereCompletionRequest
    .from_request("command-a-03-2025", request)
    .to_json_value
end

private def cohere_messages(body : CohereBody) : Array(JSON::Any)
  body["messages"].as_a
end

private def cohere_call_message(id : String, provider : String? = nil) : Crig::Completion::Message
  call = Crig::Completion::ToolCall.new(
    id,
    Crig::Completion::ToolFunction.new("add", JSON.parse(%({"a":1}))),
    provider: provider.try { |value| Crig::Completion::ProviderCallId.new(value) },
  )
  Crig::Completion::Message.from(call)
end

private def cohere_result_message(id : String, provider : String? = nil) : Crig::Completion::Message
  result = Crig::Completion::ToolResult.new(
    id,
    "add",
    [Crig::Completion::ToolResultContent.text("5")],
    provider.try { |value| Crig::Completion::ProviderCallId.new(value) },
  )
  Crig::Completion::Message.from(result)
end

describe "Cohere chat request conversion" do
  it "converts a system message in the chat history" do
    body = cohere_converted([
      Crig::Completion::Message.system("be brief"),
      Crig::Completion::Message.user("hi"),
    ])

    messages = cohere_messages(body)
    messages.size.should eq(2)
    messages[0]["role"].as_s.should eq("system")
    messages[0]["content"].as_s.should eq("be brief")
    messages[1]["role"].as_s.should eq("user")
  end

  # upstream `Document`'s `serialize_map_sorted`: keys in lexicographic order at
  # every document, so identical content is identical bytes.
  it "writes a document's data in sorted key order" do
    body = cohere_converted(
      [Crig::Completion::Message.user("hi")],
      [
        Crig::Completion::Request::Document.new(
          "doc_1",
          "Definition of glarb-glarb.",
          {"zeta" => "z", "alpha" => "a"},
        ),
      ],
    )

    data = body["documents"].as_a.first["data"].as_h
    data.keys.should eq(["alpha", "text", "zeta"])
    data["text"].as_s.should eq("Definition of glarb-glarb.")
    data["zeta"].as_s.should eq("z")
  end

  it "spells an id rig issued as a request-local alias a call and its result share" do
    body = cohere_converted([
      cohere_call_message("local-one"),
      cohere_result_message("local-one"),
    ])

    messages = cohere_messages(body)
    call_id = messages[0]["tool_calls"].as_a.first["id"].as_s
    call_id.should eq("tool-0")
    messages[1]["role"].as_s.should eq("tool")
    messages[1]["tool_call_id"].as_s.should eq("tool-0")
  end

  it "sends a provider's own tool id as it is" do
    body = cohere_converted([
      cohere_call_message("local-one", provider: "call_9"),
      cohere_result_message("local-one", provider: "call_9"),
    ])

    messages = cohere_messages(body)
    messages[0]["tool_calls"].as_a.first["id"].as_s.should eq("call_9")
    messages[1]["tool_call_id"].as_s.should eq("call_9")
  end

  # The aliases make the request independent of the ids rig happened to issue,
  # so two builds of one conversation encode to the same body.
  it "encodes a history whose ids rig issued to the same bytes every time" do
    first = cohere_converted([
      cohere_call_message("local-one"),
      Crig::Completion::Message.assistant("one moment"),
      cohere_result_message("local-one"),
    ])
    second = cohere_converted([
      cohere_call_message("local-two"),
      Crig::Completion::Message.assistant("one moment"),
      cohere_result_message("local-two"),
    ])

    first.to_json.should eq(second.to_json)
  end

  it "round-trips a system message back to a system message" do
    converted = Crig::Providers::Cohere::Message.system("be brief")

    converted.to_core_message.role.system?.should be_true
    converted.to_core_message.rag_text.should eq("be brief")
  end
end
