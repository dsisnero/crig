require "../spec_helper"

# The harness Gemini's caching cells share: a stub transport that records its
# sends and answers from a script (a stand-in for Google, so every request the
# caching transport makes is pinned without a server), a policy with small
# thresholds, and the body/lease builders that keep the cells readable.
#
# The caching transport's own cells were the first user
# (`spec/crig/providers/gemini/caching/caching_transport_spec.cr`); the second
# is `Model#caching`'s wiring cell, which needs the same scripted sends.

# A transport that records its sends and answers from a script, in order.
class CachingTransportStub
  include Crig::Wire::Transport

  record Sent, method : String, resource : String, body : String do
    # The request's path, without scheme, authority or query.
    def path : String
      URI.parse(resource).path
    end

    # The request's query, without the `?`.
    def query : String?
      URI.parse(resource).query
    end
  end

  getter sends = [] of Sent
  @steps = [] of Array(String) | Crig::ProviderError

  # Script one reply per send, in order: the frames of a reply, or the failure
  # it raises.
  def script(*steps : Array(String) | Crig::ProviderError) : Nil
    items = [] of Array(String) | Crig::ProviderError
    steps.each { |step| items << step }
    @steps = items
  end

  def send(
    payload : Crig::Wire::Encoded,
    exchange : Crig::Wire::Exchange,
  ) : Crig::Wire::Opening(Crig::HttpClient::WireFrame)
    @sends << Sent.new(
      payload.request.method,
      payload.request.resource,
      String.new(payload.body.bytes || Bytes.empty),
    )
    step = @steps.shift? || raise "no scripted reply for send #{@sends.size}"
    Crig::Wire::Opening(Crig::HttpClient::WireFrame).new(-> { open(step) })
  end

  private def open(step : Array(String) | Crig::ProviderError) : Crig::Wire::Opened(Crig::HttpClient::WireFrame)
    case step
    in Crig::ProviderError
      raise step
    in Array(String)
      Crig::Wire::Opened(Crig::HttpClient::WireFrame).new(
        step.map { |text| Crig::HttpClient::WireFrame.text(text) }
      )
    end
  end
end

CACHING_MODEL = "gemini-2.5-flash"

# A policy with small thresholds and implicit caching out of the way, so the
# transport's decisions are readable at hand-written sizes.
def caching_transport_policy : Crig::Providers::Gemini::Caching::AutoCache
  Crig::Providers::Gemini::Caching::AutoCache.new(
    implicit_floor: 1_000_000_u64,
    implicit_ceiling: 1_000_000_u64,
    min_tokens: 10_u64,
    min_gain: 5_u64,
  )
end

def caching_transport_body(
  contents : Array(String),
  system : String = %({"parts":[{"text":"be brief"}]}),
) : String
  %({"contents":[#{contents.join(",")}],"systemInstruction":#{system}})
end

def caching_transport_user(text : String) : String
  %({"role":"user","parts":[{"text":"#{text}"}]})
end

def caching_transport_model(text : String) : String
  %({"role":"model","parts":[{"text":"#{text}"}]})
end

def caching_transport_parsed(body : String)
  parsed = Crig::Providers::Gemini::Caching::RequestBody.parse(body.to_slice)
  raise "the body parses" unless parsed
  {parsed, Crig::Providers::Gemini::Caching::RequestBody.digests(CACHING_MODEL, parsed)}
end

def caching_transport_lease(
  name : String,
  digest : String,
  expires_at : UInt64,
  covers : Int32 = 1,
  tokens : UInt64 = 500_u64,
) : Crig::Providers::Gemini::Caching::Lease
  Crig::Providers::Gemini::Caching::Lease.new(
    name: name,
    digest: digest,
    covers: covers,
    tokens: tokens,
    expires_at: expires_at,
    model: CACHING_MODEL,
  )
end

# The transport under test, over a stub and a book reading `clock`.
def caching_transport(
  inner : CachingTransportStub,
  book : Crig::Providers::Gemini::Caching::CacheBook,
  replay : Crig::Providers::Gemini::ThoughtReplay = Crig::Providers::Gemini::ThoughtReplay::All,
) : Crig::Providers::Gemini::Caching::Transport(CachingTransportStub)
  Crig::Providers::Gemini::Caching::Transport.new(
    inner,
    Crig::Providers::Gemini::GeminiConfig.new("test-key", "http://127.0.0.1:1"),
    book,
    replay,
  )
end

def caching_transport_payload(
  body : String,
  verb : String = "generateContent",
  path : String = "/v1beta/models/#{CACHING_MODEL}:#{verb}",
) : Crig::Wire::Encoded
  Crig::Wire::Encoded.new(
    HTTP::Request.new("POST", "#{path}?key=test-key"),
    Crig::HttpClient::Framing::Whole,
    body: Crig::Wire::Body.new(body.to_slice),
  )
end

# Send one payload and read every frame of the reply.
def caching_transport_reply(
  transport : Crig::Providers::Gemini::Caching::Transport(CachingTransportStub),
  payload : Crig::Wire::Encoded,
) : Array(String)
  opened = transport.send(payload, Crig::Wire::Exchange.new(Crig::Wire::Mode::Unary)).open
  texts = [] of String
  opened.frames.each { |frame| texts << frame.as_str }
  texts
end

# A reply that ends, reporting how many of the input's tokens the cache served.
def caching_transport_final(cached : UInt64) : String
  %({"candidates":[{"finishReason":"STOP"}],"usageMetadata":{"cachedContentTokenCount":#{cached}}})
end
