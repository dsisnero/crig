module Crig::Providers::Cohere::Wire
  # Route selection happens before history preparation and option merging.
  class RoutedReplayTarget
    include Crig::Completion::History::ReplayTarget

    @compatibility : Crig::Providers::OpenAI::Wire::Chat::ReplayTarget
    @native : NativeReplayTarget

    def initialize(@wire : Crig::Providers::Cohere::CohereChat)
      @compatibility = @wire.compatibility_api.replay_target || raise "Cohere Compatibility target missing"
      @native = @wire.native_api.replay_target
    end

    def api : Crig::Completion::Api
      @compatibility.api
    end

    def provider : String
      @compatibility.provider
    end

    def model : String
      @wire.model
    end

    def accepts(model : String) : Crig::Completion::History::Accepts
      @compatibility.accepts(model)
    end

    def route(request : Crig::Operation::Completion::Request) : Crig::Completion::History::ReplayTarget?
      if @wire.native_for?(request)
        return @native.as(Crig::Completion::History::ReplayTarget)
      end
      @compatibility.as(Crig::Completion::History::ReplayTarget)
    end

    def map_options(request : Crig::Operation::Completion::Request, fields : Crig::Completion::Options::OptionFields) : Crig::Completion::Options::OptionMap
      @wire.map_options(request, fields)
    end
  end
end
