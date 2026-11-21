require "../spec_helper"
require "./wire_stream"

# Fold one `generateContent` body through the real GenerateContent wire and its
# decoder (upstream `providers/gemini/completion/tests.rs`'s `unary`).
def gemini_unary(
  body : String,
  model : String = "gemini-2.5-flash",
) : Crig::Completion::CompletionResponse(JSON::Any)
  transport = WireSpecStreamTransport.new([Crig::HttpClient::WireFrame.text(body)])
  wire = Crig::Providers::Gemini::GeminiConfig.new("test-key").completion(model)
  Crig::Driver::Model.new(wire, transport).call(gemini_wire_request)
end

# Fold a `streamGenerateContent` SSE body, one raw JSON frame per entry, through
# the same wire and decoder (upstream's `streamed`).
def gemini_stream(
  frames : Array(String),
  model : String = "gemini-2.5-flash",
) : Crig::Completion::CompletionResponse(JSON::Any)
  stream = gemini_stream_items(frames, model)
  while stream.next_item
  end
  stream.finish
end

# The streamed reply, unread, so a cell can inspect the events it yields.
def gemini_stream_items(
  frames : Array(String),
  model : String = "gemini-2.5-flash",
)
  transport = WireSpecStreamTransport.new(frames.map { |frame| Crig::HttpClient::WireFrame.text(frame) })
  Crig::Driver::Model.new(
    Crig::Providers::Gemini::GeminiConfig.new("test-key").completion(model),
    transport,
  ).stream(gemini_wire_request)
end

# The request every cell below sends: the decoder is what they exercise, so the
# request only has to be well-formed.
def gemini_wire_request(prompt : String = "probe") : Crig::Completion::Request::CompletionRequest
  Crig::Completion::Request::CompletionRequest.new(
    chat_history: [Crig::Completion::Message.user(prompt)],
  )
end

# The texts a folded reply carries, in order.
def gemini_texts(response : Crig::Completion::CompletionResponse(JSON::Any)) : Array(String)
  response.choice.compact_map { |part| part.text.try(&.text) }
end
