require "../chat/event"
require "../../responses_api/event"

module Crig
  module Providers
    module OpenAI
      module Wire
        # One classified frame of whichever completion route is answering
        # (upstream `wire::route::OpenAiEvent`). The enums wrap one route's
        # event, so a decoder over the union still sees each route's own
        # vocabulary.
        struct OpenAiEvent
          enum Kind
            Chat
            Responses
          end

          getter kind : Kind
          getter chat_event : Chat::ChatEvent?
          getter responses_event : ResponsesEvent?

          private def initialize(
            @kind : Kind,
            @chat_event : Chat::ChatEvent? = nil,
            @responses_event : ResponsesEvent? = nil,
          )
          end

          # A chat-completions frame.
          def self.chat(event : Chat::ChatEvent) : self
            new(Kind::Chat, chat_event: event)
          end

          # A Responses frame.
          def self.responses(event : ResponsesEvent) : self
            new(Kind::Responses, responses_event: event)
          end
        end
      end
    end
  end
end
