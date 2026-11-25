require "../spec_helper"

# A model-listing page, as upstream's `Catalogue` test wire reads it
# (`driver/tests.rs`): the model ids in listing order and the next cursor.
class WireSpecCataloguePage
  include JSON::Serializable

  property data : Array(String)
  property next : String?

  def initialize(@data : Array(String) = [] of String, @next : String? = nil)
  end
end

# Listing provider models, one page per call.
class WireSpecCatalogueOp < Crig::Wire::Operation
  alias Request = String?
  alias Event = Crig::Wire::Infallible
  alias End = Crig::Operation::ModelPage
  alias Response = Crig::Operation::ModelPage
  alias Fold = Crig::Operation::Whole(WireSpecCatalogueOp)

  def fold(_request : Request, _call : Crig::Wire::Call) : Fold
    Fold.new
  end
end

alias WireSpecCatalogueOut = Crig::Wire::Out(
  WireSpecCatalogueOp,
  Crig::Wire::Infallible,
  Crig::Operation::ModelPage,
  Crig::Operation::Whole(WireSpecCatalogueOp),
)

# One page per frame; the page ends the reply.
class WireSpecCatalogueDecoder < Crig::Wire::Decoder(
  WireSpecCatalogueOp,
  WireSpecCataloguePage,
  Crig::HttpClient::WireFrame,
  WireSpecCatalogueOut,
)
  def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(WireSpecCataloguePage)
    Crig::Wire::WireEvent(WireSpecCataloguePage).known(WireSpecCataloguePage.from_json(frame.as_str))
  rescue error : JSON::ParseException
    Crig::Wire::WireEvent(WireSpecCataloguePage).corrupt(error)
  end

  def decode(event : WireSpecCataloguePage, writer : WireSpecCatalogueOut) : Crig::Wire::Flow
    models = event.data.map { |id| Crig::Model::Model.from_id(id) }
    writer.end(Crig::Operation::ModelPage.new(Crig::ModelList.new(models), event.next))
  end
end

# The wire that reads one listing page per cursor, addressing the page in the
# query as upstream's test wire does.
class WireSpecCatalogue
  include Crig::Wire::Wire

  alias Op = WireSpecCatalogueOp
  alias Frame = Crig::HttpClient::WireFrame

  include Crig::Wire::Document::Reassembling(Frame)

  # The spec wire's reply carries the transport's document and nothing
  # rebuilt (a completion wire states its own reassembler).
  def reassembler : Crig::Wire::Document::Reassemble(Frame)
    Crig::Wire::Document::Unreassembled(Frame).new
  end

  alias Payload = Crig::Wire::Encoded

  def describe : Crig::Wire::Descriptor
    Crig::Wire::Descriptor.new("echo")
  end

  def encode(cursor : Op::Request, mode : Crig::Wire::Mode) : Payload
    uri = cursor ? "https://echo.invalid/v1/models?after=#{cursor}" : "https://echo.invalid/v1/models"
    Crig::Wire::Encoded.new(HTTP::Request.new("GET", uri), Crig::HttpClient::Framing::Whole)
  end

  def decoder : WireSpecCatalogueDecoder
    WireSpecCatalogueDecoder.new
  end

  # One listing reply carrying `ids` and the cursor after them, as the test
  # wire above reads it.
  def self.page(ids : Array(String), next_cursor : String? = nil) : Array(Crig::HttpClient::WireFrame)
    body = JSON.build do |json|
      json.object do
        json.field "data" do
          json.array { ids.each { |id| json.string(id) } }
        end
        json.field "next", next_cursor unless next_cursor.nil?
      end
    end
    [Crig::HttpClient::WireFrame.text(body)]
  end
end

# A transport with one prepared reply per call, in order, recording the
# requests it was asked to send.
class WireSpecSequencedTransport
  include Crig::Wire::Transport

  getter requests = [] of HTTP::Request

  def initialize(@replies : Array(Array(Crig::HttpClient::WireFrame)))
  end

  def send(payload : Crig::Wire::Encoded, exchange : Crig::Wire::Exchange) : Crig::Wire::Opening(Crig::HttpClient::WireFrame)
    @requests << payload.request
    frames = @replies.shift?
    if frames.nil?
      return Crig::Wire::Opening(Crig::HttpClient::WireFrame).failed(
        RuntimeError.new("the test transport had no reply left")
      )
    end
    Crig::Wire::Opening.ready(Crig::Wire::Opened(Crig::HttpClient::WireFrame).new(frames))
  end
end
