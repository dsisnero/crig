require "../../spec_helper"

# The telemetry view of a request's conversation (upstream
# `CompletionRequest::normalized_documents`/`chat_history_with_documents`/
# `messages_for_telemetry`, #2390): a request's documents become one user
# message placed after any leading system messages, so telemetry and the sent
# request agree on where the document context sits.
private alias TelemetryRequest = Crig::Completion::Request::CompletionRequest
private alias TelemetryDocument = Crig::Completion::Request::Document
private alias TelemetryMessage = Crig::Completion::Message

private def telemetry_document(id : String = "doc-1", text : String = "retrieved context") : TelemetryDocument
  TelemetryDocument.new(id, text)
end

private def telemetry_roles(messages : Array(TelemetryMessage)) : Array(String)
  messages.map(&.role.to_s.downcase)
end

private def telemetry_document_texts(message : TelemetryMessage) : Array(String)
  message.content.compact_map do |part|
    content = part.as?(Crig::Completion::UserContent)
    next unless content && content.kind.document?

    content.document.try(&.data.string_value)
  end
end

describe Crig::Completion::Request::CompletionRequest do
  it "places the documents after leading system messages" do
    request = TelemetryRequest.new(
      [TelemetryMessage.system("follow policy"), TelemetryMessage.user("question")],
      documents: [telemetry_document],
    )

    history = request.messages_for_telemetry
    telemetry_roles(history).should eq(["system", "user", "user"])
    history[0].rag_text.should eq("follow policy")
    telemetry_document_texts(history[1]).first.should contain("retrieved context")
    history[2].rag_text.should eq("question")
  end

  it "appends the documents when the history is all system messages" do
    request = TelemetryRequest.new(
      [TelemetryMessage.system("follow policy")],
      documents: [telemetry_document],
    )

    history = request.messages_for_telemetry
    telemetry_roles(history).should eq(["system", "user"])
    telemetry_document_texts(history.last).first.should contain("retrieved context")
  end

  it "states one document part per document" do
    request = TelemetryRequest.new(
      [TelemetryMessage.user("question")],
      documents: [telemetry_document("doc-1", "first"), telemetry_document("doc-2", "second")],
    )

    documents_message = request.messages_for_telemetry.first
    documents_message.content.to_a.size.should eq(2)
    # upstream `test_normalize_documents_with_documents`: each document goes to
    # the provider as the text `Display` renders, wrapper and newlines included.
    telemetry_document_texts(documents_message).should eq([
      "<file id: doc-1>\nfirst\n</file>\n",
      "<file id: doc-2>\nsecond\n</file>\n",
    ])
    request.normalized_documents.should_not be_nil
  end

  it "leaves a conversation without documents unchanged" do
    request = TelemetryRequest.new([TelemetryMessage.user("question")])

    request.normalized_documents.should be_nil
    telemetry_roles(request.messages_for_telemetry).should eq(["user"])
    request.messages_for_telemetry.first.rag_text.should eq("question")
  end

  it "records the documents as text parts in the content DTOs" do
    request = TelemetryRequest.new(
      [TelemetryMessage.user("question")],
      documents: [telemetry_document("doc-1", "retrieved context")],
    )

    input = JSON.parse(
      Crig::Telemetry::SemanticContent.input_messages(request.messages_for_telemetry)
    )
    input[0]["parts"][0]["type"].as_s.should eq("text")
    input[0]["parts"][0]["content"].as_s.should contain("retrieved context")
    input[1]["parts"][0]["content"].as_s.should eq("question")
  end
end
