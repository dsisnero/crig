require "../spec_helper"

module HistoryParity
  alias H = Crig::Completion::History
  alias C = Crig::Completion

  class Target
    include H::ReplayTarget

    property capabilities : H::Accepts = H::Accepts::ALL
    property policy : H::LaterSystem = H::LaterSystem::InPlace
    property? user_first : Bool = false
    property? alternate : Bool = false
    property? inline_only : Bool = false
    property? narrow : Bool = false
    property? erase_bad : Bool = false
    property? slotted : Bool = false
    property? paired : Bool = false
    property? context_bound : Bool = false
    property? drop_unbound : Bool = false

    def api : C::Api
      C::Api.new("test.api")
    end

    def provider : String
      "test"
    end

    def model : String
      "model-a"
    end

    def accepts(model : String) : H::Accepts
      model == "text-only" ? H::Accepts::TEXT : @capabilities
    end

    def map_options(request : C::Request::CompletionRequest, fields : C::Options::OptionFields) : C::Options::OptionMap
      refuse_unmapped_options(fields, "test")
    end

    def normalize_tool_call_id(id : String, model : String, source : C::Origin?) : String
      return "" if @erase_bad && id == "bad"
      @narrow ? id.chars.first(3).join : id.gsub('|', '_')
    end

    def encodes(model : String, media : H::Media) : Bool
      return true unless @inline_only
      image = media.image
      !!(image && image.data.kind.base64? && image.media_type)
    end

    def call_id_slot : String?
      "/id" if @slotted
    end

    def identity(item : JSON::Any) : Hash(String, JSON::Any)
      fields = {} of String => JSON::Any
      if @slotted && (id = item.as_h?.try(&.["id"]?))
        fields["id"] = id
      end
      fields
    end

    def needs_next?(item : JSON::Any) : Bool
      @paired && item.as_h?.try(&.["type"]?).try(&.as_s?) == "reasoning"
    end

    def hosted_pair(item : JSON::Any) : {H::Pairing, String}?
      return unless @paired
      id = item.as_h?.try(&.["id"]?).try(&.as_s?) || return
      case item["type"]?.try(&.as_s?)
      when "server_use"    then {H::Pairing::Use, id}
      when "server_result" then {H::Pairing::Result, id}
      end
    end

    def starts_with_user? : Bool
      @user_first
    end

    def alternates_roles? : Bool
      @alternate
    end

    def binds_context?(model : String) : Bool
      @context_bound
    end

    def drops_unbound_items?(request : C::Request::CompletionRequest) : Bool
      @drop_unbound
    end

    def later_system(model : String) : H::LaterSystem
      @policy
    end
  end

  def self.origin(model : String = "model-a") : C::Origin
    C::Origin.new("test.api", "test", model)
  end

  def self.turn(parts : Array(C::AssistantContent), model : String = "model-a", stop : C::StopReason = C::StopReason.stop) : C::Message
    C::Message.assistant(C::AssistantMessage.new(parts, origin(model), stop))
  end

  def self.call(id : String) : C::AssistantContent
    C::AssistantContent.tool_call(id, "lookup", JSON.parse("{}"))
  end

  def self.result(id : String, text : String) : C::UserContent
    call = Crig::Completion::CallId.from_wire(id)
    C::UserContent.new(C::UserContent::Kind::ToolResult, tool_result: C::ToolResult.new(call, "lookup", [C::ToolResultContent.text(text)]))
  end

  def self.parts(message : C::Message) : Array(C::AssistantContent)
    message.content.map(&.as(C::AssistantContent))
  end

  def self.hosted(kind : String, id : String) : C::AssistantContent
    C::AssistantContent.opaque(C::Opaque.new(JSON.parse({"type" => kind, "id" => id}.to_json), true))
  end
end
