require "json"
require "../../../wire/decoder"
require "../../../wire/out"
require "../../../wire/flow"
require "../../../operation/completion"
require "../../../operation/finish"
require "../../../operation/turn"
require "../../../operation/seal"
require "../../../streaming/event"
require "../completion"

module Crig
  module Providers
    module Anthropic
      module Wire
        # The writer a Messages decoder fills (upstream
        # `Out<'id, Completion>` for the Messages wire).
        alias Writer = Crig::Wire::Out(
          Crig::Operation::Completion,
          Crig::Streaming::StreamEvent,
          Crig::Operation::Finish,
          Crig::Operation::Turn,
        )

        # One classified Messages frame (upstream `streaming::Event`): a whole
        # `type: "message"` reply.
        #
        # The SSE half of the decoder (upstream
        # `providers/anthropic/streaming.rs::MessagesDecoder`) is registered in
        # `plans/v43.md`; until it lands the wire refuses a streamed request, so
        # a streamed frame is preserved as an unmodeled payload rather than
        # folded wrongly.
        struct MessagesEvent
          # The reply body, for a buffered `message`.
          getter document : JSON::Any?

          def initialize(@document : JSON::Any? = nil)
          end

          def self.message(document : JSON::Any) : self
            new(document)
          end
        end

        # The Messages reply decoder (upstream `MessagesDecoder`): folds one
        # buffered `message` body into the reply's parts and its end.
        class MessagesDecoder < Crig::Wire::Decoder(
          Crig::Operation::Completion,
          MessagesEvent,
          Crig::HttpClient::WireFrame,
          Writer,
        )
          # The provider name a folded reasoning value is sealed to: the
          # dialect's own name.
          getter provider : String

          def initialize(@provider : String = Anthropic::ISSUER)
          end

          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(MessagesEvent)
            text = frame.as_str
            document = begin
              JSON.parse(text)
            rescue error : JSON::ParseException
              return Crig::Wire::WireEvent(MessagesEvent).corrupt(error)
            end
            type = document["type"]?.try(&.as_s?)
            if type == "message"
              return Crig::Wire::WireEvent(MessagesEvent).known(MessagesEvent.message(document))
            end

            Crig::Wire::WireEvent(MessagesEvent).unknown(
              type || "",
              Crig::Streaming::UnknownPayload.new(document),
            )
          end

          def decode(event : MessagesEvent, writer : Writer) : Crig::Wire::Flow
            document = event.document ||
                       raise Crig::ProviderError.response("Anthropic reply carried no message")
            interpret_message(document, writer)
            Crig::Wire::Flow::Ended
          end

          # The `message` body: its parts, then the end (upstream
          # `MessagesDecoder::interpret_whole`).

          private def interpret_message(document : JSON::Any, writer : Writer) : Nil
            id = document["id"]?.try(&.as_s?)
            model = document["model"]?.try(&.as_s?)
            usage = document["usage"]?.try do |value|
              PartialUsage.from_json(value.to_json)
            end
            reason = Anthropic.finish_reason_from_stop_reason(
              document["stop_reason"]?.try(&.as_s?),
            )

            writer.message_id(id) if id
            writer.issued_by(Crig::Completion::Issuer.new(@provider))

            (document["content"]?.try(&.as_a?) || [] of JSON::Any).each do |block|
              write_content(block, writer)
            end

            writer.end(
              Crig::Operation::Finish.new(
                usage: usage.try(&.token_usage) || Crig::Completion::Usage.new,
                reason: reason,
                message_id: id,
                response_id: id,
                model: model,
              ),
            )
          end

          # One assistant content block: text (with its citations), thinking
          # (sealed by its signature), or a tool call the provider issued.
          private def write_content(block : JSON::Any, writer : Writer) : Nil
            content = Content.from_json_value(block)
            case content.kind
            in .text?
              slot = writer.open_text
              text = content.text || ""
              writer.write_text(slot, text) unless text.empty?
              if citations = content.citations
                writer.text_params(slot, citation_params(citations)) unless citations.empty?
              end
              writer.end_text(slot)
            in .thinking?
              slot = writer.open_reasoning
              thinking = content.thinking || ""
              writer.write_reasoning(slot, thinking) unless thinking.empty?
              writer.end_reasoning(slot, Crig::Operation::Seal.new(signature: content.signature))
            in .tool_use?
              write_call(writer, content.id, content.name, content.input, provider_issued: false)
            in .server_tool_use?
              write_call(writer, content.id, content.name, content.input, provider_issued: true)
            in .image?, .tool_result?, .document?, .redacted_thinking?, .web_search_tool_result?,
               .code_execution_tool_result?
              # A reply the wire does not model is preserved, not invented.
              writer.unknown(Crig::Streaming::UnknownPayload.new(block))
            end
          end

          private def write_call(
            writer : Writer,
            id : String?,
            name : String?,
            input : JSON::Any?,
            provider_issued : Bool,
          ) : Nil
            call_id = id || raise Crig::ProviderError.response("Missing Anthropic tool use id")
            call_name = name || raise Crig::ProviderError.response("Missing Anthropic tool use name")
            slot = writer.open_call(call_id, call_name, provider_issued: provider_issued)
            writer.announce_pending(slot, input || JSON::Any.new(nil))
            writer.close_pending(slot)
          end

          # A text part's citations, as the reply's additional params.
          private def citation_params(citations : Array(Citation)) : JSON::Any
            Crig::Providers::OpenAI.build_json_any do |json|
              json.object do
                json.field "citations" do
                  json.array { citations.each(&.raw.to_json(json)) }
                end
              end
            end
          end
        end
      end
    end
  end
end
