module Crig
  module Providers
    module Perplexity
      SONAR_PRO = "sonar_pro"
      SONAR     = "sonar"

      struct CompletionModel
        include Crig::Completion::CompletionModel

        getter client : Client
        getter model : String

        def initialize(@client : Client, @model : String)
        end

        def self.make(client : Client, model : String) : self
          new(client, model)
        end

        def completion_request(prompt : Crig::Completion::Message | String) : Crig::Completion::Request::CompletionRequestBuilder
          Crig::Completion::Request::CompletionRequestBuilder.from_prompt(prompt).model(@model)
        end

        # A unary turn goes through the v0.43 wire with Perplexity's dialect
        # quirks (upstream #2538): plain-text history with same-role turns
        # merged, no tools or structured output, no usage chunk. One decoder
        # folds both reply shapes, and a refusal keeps the transport's status,
        # headers and request id.
        def completion(request : Crig::Completion::Request::CompletionRequest)
          span = Crig::Span.chat_span("perplexity", @model, request.preamble, nil)
          response = wire_model.call(request)

          span.record_response_metadata(Crig::Completion::WireResponseMetadata.new(response))
          span.record_token_usage(response.usage)
          response
        end

        # Stream native indexed items and finish with the original folded response.
        def stream(request : Crig::Completion::Request::CompletionRequest)
          wire_model.stream(request)
        end

        private def wire_model : Crig::Driver::Model(
          Crig::Providers::OpenAI::Wire::Chat::ChatWire,
          Crig::Driver::HttpTransport(Crig::HttpClient::Native),
        )
          wire = @client.config.chat(@model)
          Crig::Driver::Model.new(
            wire,
            Crig::Driver::HttpTransport.new(
              Crig::HttpClient::Native.new(Crig::HttpClient.origin(@client.base_url))
            ),
          )
        end

        def into_agent_builder : Crig::AgentBuilder(self)
          Crig::AgentBuilder(self).new(self)
        end
      end

      struct Client
        include Crig::CompletionClient(Crig::Providers::Perplexity::CompletionModel)
      end
    end
  end
end
