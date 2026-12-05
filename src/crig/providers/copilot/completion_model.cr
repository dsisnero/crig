module Crig
  module Providers
    module Copilot
      # A Copilot completion model: the route's wire, wrapped in Copilot's
      # envelope, stored once on the client's transport (upstream
      # `Model<CopilotWire>`).
      #
      # The wire is held, not rebuilt: a host that stored its configuration gets
      # the wire that configuration describes, and every option setter returns a
      # new model around a new wire rather than mutating a shared one.
      struct CompletionModel
        include Crig::Completion::CompletionModel

        getter client : Client
        # The wire this model sends: Copilot's intent and editor envelope around
        # the route's own wire.
        getter wire : CopilotWire

        def initialize(@client : Client, @wire : CopilotWire)
        end

        # The model this wire addresses.
        def model : String
          @wire.model
        end

        # The conversation intent this turn declares.
        def intent : Intent
          @wire.intent
        end

        def with_intent(intent : Intent) : self
          self.class.new(@client, @wire.with_intent(intent))
        end

        def with_panel_intent : self
          with_intent(Intent::Panel)
        end

        def with_edits_intent : self
          with_intent(Intent::Edits)
        end

        # Sanitize tool schemas for strict mode on the Chat route (the Responses
        # route's dialect already asks for it).
        def with_strict_tools : self
          self.class.new(@client, @wire.with_strict_tools)
        end

        # Serialize tool-result content as arrays on the Chat route; the
        # Responses route has one content encoding, so the flag does not reach
        # it.
        def with_tool_result_array_content : self
          self.class.new(@client, @wire.with_tool_result_array_content)
        end

        def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
          Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt).model(model)
        end

        def completion(request : Crig::Completion::Request::CompletionRequest)
          wire_model.call(request)
        end

        def stream(request : Crig::Completion::Request::CompletionRequest)
          wire_model.stream(request)
        end

        def into_agent_builder : Crig::AgentBuilder(self)
          Crig::AgentBuilder(self).new(self)
        end

        # The stored wire on this client's transport. The envelope is stamped
        # per request — its `x-request-id` is fresh each turn — but the wire
        # itself is the one this model holds.
        private def wire_model : Crig::Driver::Model(
          CopilotWire,
          Crig::Driver::HttpTransport(Crig::HttpClient::Native),
        )
          Crig::Driver::Model.new(
            @wire,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
            ),
          )
        end
      end
    end
  end
end
