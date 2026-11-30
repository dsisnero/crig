module Crig
  module Providers
    module Copilot
      struct CompletionModel
        include Crig::Completion::CompletionModel

        getter client : Client
        getter model : String
        getter intent : Intent
        # Whether tool schemas are sanitized for strict mode on the Chat route
        # (upstream `CopilotWire::with_strict_tools`; the Responses route's
        # dialect already asks for it).
        getter? strict_tools : Bool
        # Whether tool-result content serializes as arrays on the Chat route
        # (upstream `CopilotWire::with_tool_result_array_content`).
        getter? tool_result_array_content : Bool

        def initialize(
          @client : Client,
          @model : String,
          @intent : Intent = Intent::Panel,
          @strict_tools : Bool = false,
          @tool_result_array_content : Bool = false,
        )
        end

        def self.make(client : Client, model : String) : self
          new(client, model)
        end

        def with_intent(intent : Intent) : self
          self.class.new(@client, @model, intent, @strict_tools, @tool_result_array_content)
        end

        def with_panel_intent : self
          with_intent(Intent::Panel)
        end

        def with_edits_intent : self
          with_intent(Intent::Edits)
        end

        # Sanitize tool schemas for strict mode on the Chat route (upstream
        # `CopilotWire::with_strict_tools`).
        def with_strict_tools : self
          self.class.new(@client, @model, @intent, true, @tool_result_array_content)
        end

        # Serialize tool-result content as arrays on the Chat route (upstream
        # `CopilotWire::with_tool_result_array_content`); the Responses route
        # has one content encoding, so the flag does not reach it.
        def with_tool_result_array_content : self
          self.class.new(@client, @model, @intent, @strict_tools, true)
        end

        def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
          Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt).model(@model)
        end

        def completion(request : Crig::Completion::Request::CompletionRequest)
          wire_model.call(request)
        end

        def stream(request : Crig::Completion::Request::CompletionRequest)
          choices, final = Crig::Streaming::WireChoices.from(wire_model.stream(request))
          Crig::StreamingCompletionResponse(Crig::Client::FinalCompletionResponse)
            .stream_raw_choices(choices, final)
        end

        def into_agent_builder : Crig::AgentBuilder(self)
          Crig::AgentBuilder(self).new(self)
        end

        # One driver owns both routes. The host envelope sees the prepared
        # request, including native/media/history adaptation, at encoding time.
        private def wire_model : Crig::Driver::Model(
          Crig::Providers::OpenAI::Wire::OpenAiWire,
          Crig::Driver::HttpTransport(Crig::HttpClient::Native),
        )
          wire = @client.config.completion(@model)
          wire = wire.with_strict_tools if @strict_tools
          wire = wire.with_tool_result_array_content if @tool_result_array_content
          intent = @intent
          wire = wire.with_headers do |provider, request, headers|
            provider.headers.each { |name, value| headers[name] = value }
            Copilot.default_headers(
              provider.api_key.expose,
              Copilot.request_initiator(request),
              Copilot.request_has_vision(request),
              intent,
            ).each { |name, value| headers[name] = value }
          end
          Crig::Driver::Model.new(
            wire,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
            ),
          )
        end
      end
    end
  end
end
