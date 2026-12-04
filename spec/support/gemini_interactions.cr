require "../spec_helper"
require "./wire_stream"

# Fold an Interactions resource body through the real wire and its decoder, as
# a unary reply (upstream `providers/gemini/interactions_api/tests.rs`'s
# `fold_resource`).
def gemini_interactions_unary(
  body : String,
  model : String = "gemini-2.5-pro",
) : Crig::Completion::CompletionResponse(JSON::Any)
  # A unary HTTP reply delivers its body as one document, which is the reply's
  # `raw`; a stream has no single body, so its `raw` is the decoder's record.
  transport = WireSpecLocalTransport.new(
    [Crig::HttpClient::WireFrame.text(body)],
    document: JSON.parse(body),
  )
  Crig::Driver::Model.new(gemini_interactions_wire(model), transport).call(gemini_interactions_request)
end

# Fold an Interactions SSE body, one raw JSON frame per entry, through the same
# wire and decoder.
def gemini_interactions_stream(
  frames : Array(String),
  model : String = "gemini-2.5-pro",
) : Crig::Completion::CompletionResponse(JSON::Any)
  stream = gemini_interactions_stream_items(frames, model)
  while stream.next_item
  end
  stream.finish
end

# The streamed reply, unread, so a cell can inspect the items it yields.
def gemini_interactions_stream_items(
  frames : Array(String),
  model : String = "gemini-2.5-pro",
)
  transport = WireSpecStreamTransport.new(frames.map { |frame| Crig::HttpClient::WireFrame.text(frame) })
  Crig::Driver::Model.new(gemini_interactions_wire(model), transport).stream(gemini_interactions_request)
end

def gemini_interactions_wire(model : String = "gemini-2.5-pro") : Crig::Providers::Gemini::Interactions::Wire::Interactions
  Crig::Providers::Gemini::GeminiConfig.new("test-key").interactions(model)
end

# The request every cell below sends: the decoder is what they exercise, so the
# request only has to be well-formed.
def gemini_interactions_request(prompt : String = "probe") : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user(prompt)],
  )
end

# Drain a stream into its items and the failure that ended it, if any.
def gemini_interactions_drain(stream) : {Array(Crig::Streaming::Item(Crig::Streaming::StreamEvent)), Crig::ProviderError?}
  items = [] of Crig::Streaming::Item(Crig::Streaming::StreamEvent)
  error = nil
  begin
    while item = stream.next_item
      items << item
    end
  rescue failure : Crig::ProviderError
    error = failure
  end
  {items, error}
end

# The answer-text fragments among `items`, in order.
def gemini_interactions_texts(items : Array(Crig::Streaming::Item(Crig::Streaming::StreamEvent))) : Array(String)
  items.compact_map do |item|
    item.event.try { |event| event.event.text? ? event.text : nil }
  end
end

# The parts that ended, in order.
def gemini_interactions_ended(items : Array(Crig::Streaming::Item(Crig::Streaming::StreamEvent))) : Array(Crig::Completion::AssistantContent)
  items.compact_map do |item|
    item.event.try { |event| event.event.end? ? event.content : nil }
  end
end

# The whole calls among `items`, in order.
def gemini_interactions_calls(items : Array(Crig::Streaming::Item(Crig::Streaming::StreamEvent))) : Array(Crig::Completion::ToolCall)
  gemini_interactions_ended(items).compact_map(&.tool_call)
end

# The reasoning blocks among `items`, in order.
def gemini_interactions_reasoning(items : Array(Crig::Streaming::Item(Crig::Streaming::StreamEvent))) : Array(Crig::Completion::Reasoning)
  gemini_interactions_ended(items).compact_map(&.reasoning)
end

# The block kinds a folded reply carries, and the signature on its reasoning
# block: the shape two transports must agree on.
def gemini_interactions_shape(response : Crig::Completion::CompletionResponse(JSON::Any)) : {Array(String), String?}
  kinds = response.choice.map do |item|
    case item.kind
    in .text?      then "text"
    in .reasoning? then "reasoning"
    in .tool_call? then "tool_call"
    in .image?     then "image"
    in .opaque?    then "opaque"
    end
  end
  signature = response.choice.find(&.kind.reasoning?).try(&.native_item).try(&.as_h?).try(&.["signature"]?).try(&.as_s?)
  {kinds, signature}
end
