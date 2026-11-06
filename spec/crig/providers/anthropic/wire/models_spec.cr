require "../../../../spec_helper"

# Anthropic's model-listing wire (upstream `providers/anthropic/wire.rs::Models`,
# #2538): `GET {base_url}/v1/models`, one page per call, cursor-paged by the
# `after_id` query and the page's own `last_id` — which is followed only when
# the page says there is more and the cursor is not empty, so a page cannot
# name a cursor that fetches itself.
private alias ModelsWire = Crig::Providers::Anthropic::Wire::Models
private alias ModelsConfig = Crig::Providers::Anthropic::AnthropicConfig
private alias ModelsDialects = Crig::Providers::Anthropic::Wire::Dialects

private def anthropic_models_wire(
  config : ModelsConfig = ModelsConfig.new("sk-ant-key"),
) : ModelsWire
  config.models
end

# One `GET /v1/models` page, exactly as the provider spells it.
private def anthropic_models_page(
  entries : Array(Tuple(String, String)),
  has_more : Bool = false,
  last_id : String? = nil,
) : Array(Crig::HttpClient::WireFrame)
  body = JSON.build do |json|
    json.object do
      json.field "data" do
        json.array do
          entries.each do |(id, display_name)|
            json.object do
              json.field "id", id
              json.field "display_name", display_name
            end
          end
        end
      end
      json.field "has_more", has_more
      json.field "last_id", last_id unless last_id.nil?
    end
  end
  [Crig::HttpClient::WireFrame.text(body)]
end

describe Crig::Providers::Anthropic::Wire::Models do
  it "lists the model list the way every Messages route is addressed" do
    transport = WireSpecSequencedTransport.new([
      anthropic_models_page([{"claude-haiku-4-5", "Claude Haiku 4.5"}]),
    ])
    page = Crig::Driver::Model.new(anthropic_models_wire, transport).call(nil)

    request = transport.requests.first
    request.method.should eq("GET")
    request.resource.should eq("/v1/models")
    request.headers["x-api-key"].should eq("sk-ant-key")
    request.headers["anthropic-version"].should eq(Crig::Providers::Anthropic::ANTHROPIC_VERSION_LATEST)

    page.models.map(&.id).should eq(["claude-haiku-4-5"])
    page.models.first.name.should eq("Claude Haiku 4.5")
    page.next.should be_nil
  end

  it "names its dialect, and a gateway's own endpoint" do
    config = ModelsConfig.with_dialect("gateway-key", ModelsDialects::MINIMAX)
    wire = anthropic_models_wire(config)
    wire.describe.name.should eq("minimax")

    transport = WireSpecSequencedTransport.new([anthropic_models_page([] of Tuple(String, String))])
    Crig::Driver::Model.new(wire, transport).call(nil)
    transport.requests.first.resource.should eq("/anthropic/v1/models")
  end

  it "follows the cursor the page names" do
    transport = WireSpecSequencedTransport.new([
      anthropic_models_page([{"claude-a", "A"}], has_more: true, last_id: "claude-a"),
      anthropic_models_page([{"claude-b", "B"}]),
    ])
    models = Crig::Driver::Model.new(anthropic_models_wire, transport).list

    models.map(&.id).should eq(["claude-a", "claude-b"])
    transport.requests.map(&.resource).should eq([
      "/v1/models",
      "/v1/models?after_id=claude-a",
    ])
  end

  it "keeps the cursor the provider named in the query, escaped" do
    transport = WireSpecSequencedTransport.new([
      anthropic_models_page([{"a", "A"}], has_more: true, last_id: "a b"),
      anthropic_models_page([{"b", "B"}]),
    ])
    Crig::Driver::Model.new(anthropic_models_wire, transport).list

    transport.requests.last.resource.should eq("/v1/models?after_id=a%20b")
  end

  it "does not follow an absent or empty cursor even when more pages are claimed" do
    # An empty cursor would fetch page one again, so it is not a continuation.
    transport = WireSpecSequencedTransport.new([
      anthropic_models_page([{"a", "A"}], has_more: true, last_id: ""),
    ])
    page = Crig::Driver::Model.new(anthropic_models_wire, transport).call(nil)
    page.next.should be_nil

    # `has_more` without a cursor is the same non-continuation.
    transport = WireSpecSequencedTransport.new([
      anthropic_models_page([{"a", "A"}], has_more: true),
    ])
    Crig::Driver::Model.new(anthropic_models_wire, transport).call(nil).next.should be_nil

    # A cursor with no more pages is not followed either.
    transport = WireSpecSequencedTransport.new([
      anthropic_models_page([{"a", "A"}], has_more: false, last_id: "a"),
    ])
    Crig::Driver::Model.new(anthropic_models_wire, transport).call(nil).next.should be_nil
  end

  it "does not follow the cursor a page repeats" do
    # `after_id=a` answered with a page naming `a` would loop forever.
    transport = WireSpecSequencedTransport.new([
      anthropic_models_page([{"a", "A"}], has_more: true, last_id: "a"),
      anthropic_models_page([{"a", "A"}], has_more: true, last_id: "a"),
      anthropic_models_page([{"never", "Never"}]),
    ])
    models = Crig::Driver::Model.new(anthropic_models_wire, transport).list

    models.map(&.id).should eq(["a", "a"])
    transport.requests.size.should eq(2)
  end
end
