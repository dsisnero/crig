require "./event"
require "./stream_final"

module Crig
  module Streaming
    # Bridges a wire's typed reply into the `RawStreamingChoice` sequence the
    # agent-facing completion stream consumes (upstream #2538): the wire yields
    # one `StreamEvent` at a time, while the legacy surface speaks in text,
    # reasoning and tool-call choices plus a terminal record.
    #
    # Text and reasoning fragments map one-to-one; a tool call is announced
    # when its part closes, carrying the arguments the buffer assembled; the
    # folded response supplies the terminal record (the provider's own
    # document, not the last chunk), the usage, and the identity — including
    # the message id the decoder recorded while the reply was open.
    module WireChoices
      alias Choice = RawStreamingChoice(Crig::Client::FinalCompletionResponse)

      # ameba:disable Metrics/CyclomaticComplexity
      def self.from(streamed) : Tuple(Array(Choice), StreamFinal?)
        choices = [] of Choice
        while item = streamed.next_item
          next unless item.kind.event? && (event = item.event)

          case event.event
          in .text?
            if text = event.text
              choices << Choice.message(text)
            end
          in .reasoning?
            if text = event.text
              choices << Choice.reasoning_delta(nil, text)
            end
          in .arguments?
            # The v0.43 writer holds a call's fragments and states them once,
            # when the part closes; the legacy surface sees that statement as
            # its argument delta.
            json = event.json || ""
            unless json.empty?
              id = event.part.index.to_s
              choices << Choice.tool_call_delta(id, id, ToolCallDeltaContent.delta(json))
            end
          in .end?
            if content = event.content
              # A closed reasoning part is the legacy surface's whole block, so a
              # consumer that reads summaries or signatures still sees them.
              if content.kind.reasoning? && (reasoning = content.reasoning)
                choices << Choice.reasoning(reasoning.id, reasoning.content)
              end
              # A text part's extras (a message's phase, its citations) ride the
              # part it closes; the legacy surface states them as their own
              # choice, which `from_raw_choices` attaches to the open text part.
              if content.kind.text? && (params = content.text.try(&.additional_params))
                choices << Choice.text_additional_params(params)
              end
            end
            announce_closed_part(choices, event.content)
          in .start?
          end
        end

        response = streamed.finish
        if id = response.message_id
          choices << Choice.message_id(id)
        end
        choices << Choice.final_response(
          Crig::Client::FinalCompletionResponse.new(response.usage)
        )
        {choices, final_of(response)}
      end

      # ameba:enable Metrics/CyclomaticComplexity

      # A closed tool call becomes one whole call. Text and reasoning already
      # reached the consumer as fragments, so their close announces nothing;
      # an image is not part of the streamed completion vocabulary.
      private def self.announce_closed_part(choices : Array(Choice), content : Crig::Completion::AssistantContent?) : Nil
        return unless content
        return unless content.kind.tool_call?

        call = content.tool_call || return
        choices << Choice.tool_call(
          RawStreamingToolCall.new(
            call.id,
            call.function.name,
            call.function.arguments,
            call.id,
            call.provider.try(&.call_id),
            call.signature,
            call.additional_params,
          )
        )
      end

      private def self.final_of(response : Crig::Completion::CompletionResponse(JSON::Any)) : StreamFinal
        StreamFinal.new(
          provider: response.provider,
          raw: response.raw_response,
          usage: response.usage,
          message_id: response.message_id,
          response_id: response.response_id,
          provider_request_id: response.provider_request_id,
          model: response.model,
          finish_reason: response.finish_reason,
        )
      end
    end
  end
end
