module Crig::Completion::History
  # The pinned history.rs contract. Each target must answer every option;
  # provider adoption replaces the legacy issuer readers in later P6 slices.
  module ReplayTarget
    include Crig::Completion::Options::Mapper

    abstract def api : Crig::Completion::Api
    abstract def provider : String
    abstract def model : String
    abstract def accepts(model : String) : Accepts

    def describe : Crig::Wire::Descriptor
      Crig::Wire::Descriptor.new(provider, model, api: api.as_str)
    end

    def encodes(model : String, media : Media) : Bool
      true
    end

    def normalize_tool_call_id(id : String, model : String, source : Crig::Completion::Origin?) : String
      id
    end

    def continues_stored?(request : Crig::Completion::Request::CompletionRequest) : Bool
      false
    end

    def declares_tools?(request : Crig::Completion::Request::CompletionRequest) : Bool
      History.declares_tools?(request)
    end

    def identity(item : JSON::Any) : Hash(String, JSON::Any)
      {} of String => JSON::Any
    end

    def call_id_slot : String?
      nil
    end

    def states_finish_reason? : Bool
      true
    end

    def binds_context?(model : String) : Bool
      false
    end

    def drops_unbound_items?(request : Crig::Completion::Request::CompletionRequest) : Bool
      false
    end

    def route(request : Crig::Completion::Request::CompletionRequest) : ReplayTarget?
      nil
    end

    def takes_documents? : Bool
      false
    end

    def needs_next?(item : JSON::Any) : Bool
      false
    end

    def hosted_pair(item : JSON::Any) : {Pairing, String}?
      nil
    end

    def starts_with_user? : Bool
      false
    end

    def later_system(model : String) : LaterSystem
      LaterSystem::InPlace
    end

    def alternates_roles? : Bool
      false
    end

    def hosted_needs_tools? : Bool
      false
    end

    def result_parts?(model : String) : Bool
      false
    end

    def sends_alone?(block : Crig::Completion::AssistantContent) : Bool
      true
    end
  end
end
