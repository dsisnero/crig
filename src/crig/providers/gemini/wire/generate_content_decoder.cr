require "json"
require "log"
require "../../../wire/decoder"
require "../../../wire/out"
require "../../../wire/flow"
require "../../../operation/completion"
require "../../../operation/finish"
require "../../../operation/turn"
require "../../../operation/seal"
require "../../../completion/message"
require "../../../providers/internal/thoughts"
require "../../../providers/internal/wire"
require "../completion"
require "../streaming"
require "../text_signature"
require "./generate_content_frame"

module Crig
  module Providers
    module Gemini
      module Wire
        # The writer a GenerateContent decoder fills (upstream
        # `Out<'id, Completion>` for this wire).
        alias Writer = Crig::Wire::Out(
          Crig::Operation::Completion,
          Crig::Streaming::StreamEvent,
          Crig::Operation::Finish,
          Crig::Operation::Turn,
        )

        # Decodes GenerateContent replies — a whole `generateContent` body and a
        # `streamGenerateContent` chunk stream alike (upstream
        # `providers/gemini/streaming.rs::GenerateContentDecoder`, #2538). One
        # decoder folds both shapes, so the unary reply and the streamed reply
        # of one turn normalize identically.
        #
        # The provider's end is *held* until EOF: a hosted-tool round can report
        # an intermediate `finishReason` and keep going, so nothing ends the
        # reply early except an in-band failure (the service's `error`
        # envelope, a blocked prompt, a tool-protocol finish reason). A stream
        # that stops without ever naming a reason is truncated, and a reply that
        # names one but delivered no assistant content is empty unless that
        # reason cut the turn short.
        class GenerateContentDecoder < Crig::Wire::Decoder(
          Crig::Operation::Completion,
          GenerateContentResponse,
          Crig::HttpClient::WireFrame,
          Writer,
        )
          # The thought boundaries inferred from content transitions and
          # signatures.
          @thoughts : Crig::Providers::Internal::Thoughts
          # The answer text part text chunks extend.
          @text : Int32?
          @final_usage : UsageMetadata?
          @final_finish_reason : FinishReason?
          @final_finish_message : String?
          @final_model_version : String?
          @final_response_id : String?
          # A provider finish reason arrived, possibly before a hosted-tool
          # round ended.
          @saw_finish_reason : Bool
          # At least one part mapped to assistant content.
          @delivered : Bool

          def initialize
            @thoughts = Crig::Providers::Internal::Thoughts.new
            @text = nil
            @final_usage = nil
            @final_finish_reason = nil
            @final_finish_message = nil
            @final_model_version = nil
            @final_response_id = nil
            @saw_finish_reason = false
            @delivered = false
          end

          # A chunk is a frame carrying any of the four markers; a frame carrying
          # `responseId` and nothing else is metadata about the reply (a stream
          # restates the id alone, and it must not read as unmodeled content).
          # Both go through the shared marker classifier, so a recognized frame
          # that fails to decode is corrupt rather than ignorable.
          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(GenerateContentResponse)
            text = frame.as_str
            markers = if GenerateContentFrame.analysis_only?(text)
                        ["responseId"]
                      else
                        GenerateContentFrame::CHUNK_MARKERS
                      end
            Crig::Providers::Internal::Wire.classify_marker_keyed_frame(text, markers) do |json|
              GenerateContentResponse.from_json(json)
            end
          end

          def decode(event : GenerateContentResponse, writer : Writer) : Crig::Wire::Flow
            record_metadata(event)

            if error = event.error
              raise in_band_error(error)
            end

            if blocked = event.prompt_feedback.try { |feedback| GenerateContentResponse.blocked_prompt_error(feedback) }
              raise blocked
            end

            choice = event.candidates.first?
            unless choice
              # Gemini's final chunk may carry a finish reason with no content.
              return Crig::Wire::Flow::More
            end

            # Last one wins: an intermediate reason is superseded by the one the
            # turn actually ended on.
            if reason = choice.finish_reason
              @saw_finish_reason = true
              @final_finish_reason = reason
            end
            if message = choice.finish_message
              @final_finish_message = message
            end

            if error = GenerateContentResponse.tool_protocol_error?(choice.finish_reason, choice.finish_message)
              raise error
            end

            if content = choice.content
              # Parts within one document are distinct parts; text chunks across
              # stream events continue one part.
              previous_text = false
              content.parts.each do |part|
                text = answer_text?(part)
                close_text(writer) if text && previous_text
                previous_text = text
                interpret_part(part, writer)
              end
            end

            Crig::Wire::Flow::More
          end

          # Gemini ends a reply at EOF, not at its first finish reason.
          def eof(writer : Writer) : Crig::Wire::Flow
            # Without a provider finish reason the reply did not end.
            raise Crig::ProviderError.truncated unless @saw_finish_reason

            # An empty reply needs a truncating finish reason to explain it.
            cut_short = Gemini.normalize_finish_reason(@final_finish_reason)
              .try(&.truncated_output?) || false
            unless @delivered || cut_short
              raise Crig::ProviderError.response(Crig::Completion::EMPTY_RESPONSE_ERROR)
            end

            close_text(writer)
            @thoughts.close(writer, nil)

            native = take_record
            writer.raw(native.to_json_any)
            writer.end(
              Crig::Operation::Finish.new(
                usage: native.usage_metadata.token_usage,
                reason: Gemini.normalize_finish_reason(native.finish_reason),
                response_id: native.response_id,
                model: native.model_version,
              ),
            )
          end

          # The response id, model version and usage each chunk states: the
          # latest wins, and a stated id is never replaced by an absent one.
          private def record_metadata(data : GenerateContentResponse) : Nil
            unless data.response_id.empty?
              @final_response_id = data.response_id
            end
            if model_version = data.model_version
              @final_model_version = model_version
            end
            if usage = data.usage_metadata
              @final_usage = usage
            end
          end

          # The native record the reply ends with, taken out of the decoder so a
          # second end cannot duplicate it.
          private def take_record : StreamingCompletionResponse
            record = StreamingCompletionResponse.new(
              usage_metadata: @final_usage || UsageMetadata.new(0),
              finish_reason: @final_finish_reason,
              finish_message: @final_finish_message,
              model_version: @final_model_version,
              response_id: @final_response_id,
            )
            @final_usage = nil
            @final_finish_reason = nil
            @final_finish_message = nil
            @final_model_version = nil
            @final_response_id = nil
            record
          end

          # The service's in-band abort. GenerateContent codes are HTTP
          # statuses, so a code that names an error status classifies as that
          # reply would have; a code this build cannot read as one is preserved
          # as a provider body without inventing a status.
          private def in_band_error(error : JSON::Any) : Crig::ProviderError
            body = JSON.build do |json|
              json.object { json.field "error" { error.to_json(json) } }
            end
            status = error.as_h?.try { |fields| fields["code"]?.try(&.as_i?) }
              .try(&.to_i)
              .try { |code| code >= 400 && code <= 599 ? code : nil }
            if status
              Crig::ProviderError.from_http_response(status, body)
            else
              Crig::ProviderError.from_provider_body(body)
            end
          end

          # Whether this part is answer text (not a thought), the one kind whose
          # parts are kept distinct within a document.
          private def answer_text?(part : Part) : Bool
            part.part.kind.text? && part.thought != true
          end

          private def close_text(writer : Writer) : Nil
            if slot = @text
              @text = nil
              writer.end_text(slot)
            end
          end

          # One part's contribution to the reply (upstream
          # `GenerateContentDecoder::interpret_part`).
          private def interpret_part(part : Part, writer : Writer) : Nil
            # Hosted code-execution parts alone do not constitute an answer.
            @delivered = true unless part.part.kind.executable_code? || part.part.kind.code_execution_result?

            case part.part.kind
            in .text?
              if part.thought == true
                write_thought(part, writer)
              else
                write_answer_text(part, writer)
              end
            in .function_call?
              # Tool content interleaving an open thought part stops it.
              @thoughts.boundary
              close_text(writer)
              write_function_call(part, writer)
            in .inline_data?
              # Inline media rides on a text part's metadata: the completion
              # vocabulary has no image part for it.
              @thoughts.boundary
              close_text(writer)
              write_raw_content(part, writer)
            in .executable_code?, .code_execution_result?
              # Hosted-tool payloads may be sensitive: log only the kind.
              Log.warn { "skipping unmodeled gemini_part #{Gemini.part_kind_name(part.part)}" }
            in .function_response?, .file_data?
              # Unexpected parts must fail rather than silently discard content.
              raise Crig::ProviderError.response(
                "Gemini response part kind #{Gemini.part_kind_name(part.part)} carries no assistant content rig can account for"
              )
            end
          end

          # A `thought: true` part: reasoning, never signed by the answer's own
          # key. A signature closes the reasoning it signs, or forms a
          # signature-only block.
          private def write_thought(part : Part, writer : Writer) : Nil
            text = part.part.text || ""
            # A signature closes accumulated reasoning or forms a signature-only
            # part.
            close_text(writer) unless text.empty?
            @thoughts.fragment(writer, text)
            if signature = part.thought_signature
              @thoughts.signature(writer, signature)
            end
          end

          # An answer text part. A signature on it belongs to that text, and must
          # return on it, so it rides on the part's own extras; a signature on
          # its own empty part keeps a part of its own, and a signed part ends
          # there.
          private def write_answer_text(part : Part, writer : Writer) : Nil
            text = part.part.text || ""
            signature = part.thought_signature
            signed = !signature.nil?
            if signed && text.empty?
              close_text(writer)
            end

            params = signature.try do |value|
              Gemini.text_signature_extras(GEMINI_TEXT_EXTRAS_KEY, value)
            end
            if !text.empty? || params
              @thoughts.boundary
              slot = (@text ||= writer.open_text)
              writer.write_text(slot, text)
              writer.text_params(slot, params) if params
            end
            close_text(writer) if signed
          end

          # A whole function call: an id-less call gets an id the port issues,
          # never a fabricated provider id, and a nameless one is dropped.
          private def write_function_call(part : Part, writer : Writer) : Nil
            call = part.part.function_call || return
            name = call.name
            return if name.empty?

            writer.tool_call(
              Crig::Completion::ToolCall.new(
                call.id || "",
                Crig::Completion::ToolFunction.new(name, call.args),
                signature: part.thought_signature,
                provider: call.id.try { |id| Crig::Completion::ProviderCallId.new(id) },
              ),
            )
          end

          # A part the completion vocabulary cannot state, kept whole under the
          # raw-content key on a text part's metadata so a consumer can still
          # read what the provider sent.
          private def write_raw_content(part : Part, writer : Writer) : Nil
            raw = Part.new(part.part, thought_signature: part.thought_signature)
            params = JSON.parse(
              JSON.build do |json|
                json.object do
                  json.field GEMINI_RAW_CONTENT_KEY do
                    raw.to_json(json)
                  end
                end
              end,
            )
            slot = writer.open_text
            writer.text_params(slot, params)
            writer.end_text(slot)
          end
        end
      end
    end
  end
end
