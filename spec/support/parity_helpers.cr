class FakeOpenAIChatServer
  getter requests : Array(JSON::Any)
  # The headers each recorded request carried, so a cell can assert the
  # credential and accept the wire chose.
  getter headers : Array(HTTP::Headers)

  def initialize(&@handler : JSON::Any -> NamedTuple(content_type: String, body: String))
    @requests = [] of JSON::Any
    @headers = [] of HTTP::Headers
  end

  def http_server : HTTP::Server
    HTTP::Server.new do |context|
      valid_path = {"/v1/chat/completions", "/chat/completions", "/v1/responses"}.includes?(context.request.path)
      unless context.request.method == "POST" && valid_path
        context.response.status_code = HTTP::Status::NOT_FOUND.code
        context.response.print("Not Found")
        next
      end

      body = context.request.body.try(&.gets_to_end) || ""
      payload = JSON.parse(body)
      @requests << payload
      @headers << context.request.headers

      response = @handler.call(payload)
      context.response.content_type = response[:content_type]
      context.response.print(response[:body])
    end
  end
end

class FakeOpenAIEmbeddingServer
  getter requests : Array(JSON::Any)

  def initialize(&@handler : JSON::Any -> NamedTuple(content_type: String, body: String))
    @requests = [] of JSON::Any
  end

  def http_server : HTTP::Server
    HTTP::Server.new do |context|
      unless context.request.method == "POST" && context.request.path == "/v1/embeddings"
        context.response.status_code = HTTP::Status::NOT_FOUND.code
        context.response.print("Not Found")
        next
      end

      body = context.request.body.try(&.gets_to_end) || ""
      payload = JSON.parse(body)
      @requests << payload

      response = @handler.call(payload)
      context.response.content_type = response[:content_type]
      context.response.print(response[:body])
    end
  end
end

class FakeGeminiGenerateContentServer
  getter requests : Array(JSON::Any)

  def initialize(&@handler : JSON::Any -> NamedTuple(content_type: String, body: String, status_code: Int32?))
    @requests = [] of JSON::Any
  end

  def http_server : HTTP::Server
    HTTP::Server.new do |context|
      valid_path = context.request.method == "POST" &&
                   context.request.path.ends_with?(":generateContent")
      unless valid_path
        context.response.status_code = HTTP::Status::NOT_FOUND.code
        context.response.print("Not Found")
        next
      end

      body = context.request.body.try(&.gets_to_end) || ""
      payload = JSON.parse(body)
      @requests << payload

      response = @handler.call(payload)
      context.response.status_code = response[:status_code] || HTTP::Status::OK.code
      context.response.content_type = response[:content_type]
      context.response.print(response[:body])
    end
  end
end

class FakeOpenRouterChatServer
  getter requests : Array(JSON::Any)

  def initialize(&@handler : JSON::Any -> NamedTuple(content_type: String, body: String))
    @requests = [] of JSON::Any
  end

  def http_server : HTTP::Server
    HTTP::Server.new do |context|
      unless context.request.method == "POST" && context.request.path == "/api/v1/chat/completions"
        context.response.status_code = HTTP::Status::NOT_FOUND.code
        context.response.print("Not Found")
        next
      end

      body = context.request.body.try(&.gets_to_end) || ""
      payload = JSON.parse(body)
      @requests << payload

      response = @handler.call(payload)
      context.response.content_type = response[:content_type]
      context.response.print(response[:body])
    end
  end
end

class FakeOpenRouterEmbeddingServer
  getter requests : Array(JSON::Any)

  def initialize(&@handler : JSON::Any -> NamedTuple(content_type: String, body: String))
    @requests = [] of JSON::Any
  end

  def http_server : HTTP::Server
    HTTP::Server.new do |context|
      unless context.request.method == "POST" && context.request.path == "/api/v1/embeddings"
        context.response.status_code = HTTP::Status::NOT_FOUND.code
        context.response.print("Not Found")
        next
      end

      body = context.request.body.try(&.gets_to_end) || ""
      payload = JSON.parse(body)
      @requests << payload

      response = @handler.call(payload)
      context.response.content_type = response[:content_type]
      context.response.print(response[:body])
    end
  end
end

class FakeOpenAIImageGenerationServer
  getter requests : Array(JSON::Any)

  def initialize(&@handler : JSON::Any -> NamedTuple(content_type: String, body: String, status_code: Int32?))
    @requests = [] of JSON::Any
  end

  def http_server : HTTP::Server
    HTTP::Server.new do |context|
      unless context.request.method == "POST" && context.request.path == "/v1/images/generations"
        context.response.status_code = HTTP::Status::NOT_FOUND.code
        context.response.print("Not Found")
        next
      end

      body = context.request.body.try(&.gets_to_end) || ""
      payload = JSON.parse(body)
      @requests << payload

      response = @handler.call(payload)
      context.response.status_code = response[:status_code] || HTTP::Status::OK.code
      context.response.content_type = response[:content_type]
      context.response.print(response[:body])
    end
  end
end

class FakeOpenAITranscriptionServer
  getter parts : Array(NamedTuple(name: String, body: String, filename: String?))

  def initialize(&@handler : Array(NamedTuple(name: String, body: String, filename: String?)) -> NamedTuple(content_type: String, body: String, status_code: Int32?))
    @parts = [] of NamedTuple(name: String, body: String, filename: String?)
  end

  def http_server : HTTP::Server
    HTTP::Server.new do |context|
      unless context.request.method == "POST" && context.request.path == "/v1/audio/transcriptions"
        context.response.status_code = HTTP::Status::NOT_FOUND.code
        context.response.print("Not Found")
        next
      end

      request_parts = [] of NamedTuple(name: String, body: String, filename: String?)
      HTTP::FormData.parse(context.request) do |part|
        request_parts << {
          name:     part.name || "",
          body:     part.body.gets_to_end,
          filename: part.filename,
        }
      end
      @parts.concat(request_parts)

      response = @handler.call(request_parts)
      context.response.status_code = response[:status_code] || HTTP::Status::OK.code
      context.response.content_type = response[:content_type]
      context.response.print(response[:body])
    end
  end
end

class FakeOpenAIAudioGenerationServer
  getter requests : Array(JSON::Any)

  def initialize(&@handler : JSON::Any -> NamedTuple(content_type: String, body: String, status_code: Int32?))
    @requests = [] of JSON::Any
  end

  def http_server : HTTP::Server
    HTTP::Server.new do |context|
      unless context.request.method == "POST" && context.request.path == "/v1/audio/speech"
        context.response.status_code = HTTP::Status::NOT_FOUND.code
        context.response.print("Not Found")
        next
      end

      body = context.request.body.try(&.gets_to_end) || ""
      payload = JSON.parse(body)
      @requests << payload

      response = @handler.call(payload)
      context.response.status_code = response[:status_code] || HTTP::Status::OK.code
      context.response.content_type = response[:content_type]
      context.response.print(response[:body])
    end
  end
end

class FakeXAIAudioGenerationServer
  getter requests : Array(JSON::Any)

  def initialize(&@handler : JSON::Any -> NamedTuple(content_type: String, body: String, status_code: Int32?))
    @requests = [] of JSON::Any
  end

  def http_server : HTTP::Server
    HTTP::Server.new do |context|
      unless context.request.method == "POST" && context.request.path == "/v1/tts"
        context.response.status_code = HTTP::Status::NOT_FOUND.code
        context.response.print("Not Found")
        next
      end

      body = context.request.body.try(&.gets_to_end) || ""
      payload = JSON.parse(body)
      @requests << payload

      response = @handler.call(payload)
      context.response.status_code = response[:status_code] || HTTP::Status::OK.code
      context.response.content_type = response[:content_type]
      context.response.print(response[:body])
    end
  end
end

class FakeXAIImageGenerationServer
  getter requests : Array(JSON::Any)

  def initialize(&@handler : JSON::Any -> NamedTuple(content_type: String, body: String, status_code: Int32?))
    @requests = [] of JSON::Any
  end

  def http_server : HTTP::Server
    HTTP::Server.new do |context|
      unless context.request.method == "POST" && context.request.path == "/v1/images/generations"
        context.response.status_code = HTTP::Status::NOT_FOUND.code
        context.response.print("Not Found")
        next
      end

      body = context.request.body.try(&.gets_to_end) || ""
      payload = JSON.parse(body)
      @requests << payload

      response = @handler.call(payload)
      context.response.status_code = response[:status_code] || HTTP::Status::OK.code
      context.response.content_type = response[:content_type]
      context.response.print(response[:body])
    end
  end
end

# A deliberately route-agnostic server for transport-fidelity examples. These
# examples exercise provider-specific request construction while keeping the
# non-success response contract identical across capability boundaries.
# A scripted `cachedContents` transport: it records the method, request target
# (path plus query), and body of every request and answers them in order from
# the scripted queue. Once the queue runs out it answers 501 with an empty body,
# mirroring upstream's `SequencedHttpClient`.
struct ScriptedCacheResponse
  getter status : Int32
  getter body : String

  def initialize(@status : Int32, @body : String)
  end
end

class FakeGeminiCachedContentsServer
  record Request, method : String, resource : String, body : String

  getter requests = [] of Request

  def initialize(@responses : Array(ScriptedCacheResponse))
  end

  def http_server : HTTP::Server
    HTTP::Server.new do |context|
      body = context.request.body.try(&.gets_to_end) || ""
      @requests << Request.new(context.request.method, context.request.resource, body)
      response = @responses.shift? || ScriptedCacheResponse.new(501, "")
      context.response.status_code = response.status
      context.response.content_type = "application/json"
      context.response.print(response.body)
    end
  end
end

def with_cached_contents_client(
  responses : Array(ScriptedCacheResponse),
  page_size : Int32 = 1000,
  &
)
  server = FakeGeminiCachedContentsServer.new(responses)
  http_server = server.http_server
  address = http_server.bind_tcp("127.0.0.1", 0)
  spawn { http_server.listen }
  Fiber.yield
  client = Crig::Providers::Gemini::Client.new("test-key", "http://127.0.0.1:#{address.port}")
  begin
    yield client.cached_content_client(page_size), server
  ensure
    http_server.close
  end
end

class FakeProviderErrorServer
  def initialize(@status_code : Int32, @body : String, @headers : HTTP::Headers = HTTP::Headers.new)
  end

  def http_server : HTTP::Server
    HTTP::Server.new do |context|
      context.response.status_code = @status_code
      @headers.each { |key, value| context.response.headers[key] = value }
      context.response.content_type = "application/json"
      context.response.print(@body)
    end
  end
end

struct DummyStringifiedJSON
  include JSON::Serializable

  @[JSON::Field(converter: Crig::JSONUtils::StringifiedJSON)]
  getter data : JSON::Any

  def initialize(@data : JSON::Any)
  end
end

struct DummyMaybeStringifiedJSON
  include JSON::Serializable

  @[JSON::Field(ignore_serialize: true)]
  getter data : JSON::Any

  def initialize(@data : JSON::Any)
  end

  def self.new(pull : JSON::PullParser)
    data = JSON.parse(%({}))

    pull.read_begin_object
    until pull.kind.end_object?
      key = pull.read_object_key
      case key
      when "data"
        data = Crig::JSONUtils::StringifiedJSON.deserialize_maybe_stringified(pull)
      else
        pull.skip
      end
    end
    pull.read_end_object

    new(data)
  end
end
