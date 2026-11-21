require "json"
require "log"
require "../../../wire/decoder"
require "../../../wire/out"
require "../../../wire/flow"
require "../../../operation/completion"
require "../../../operation/finish"
require "../../../operation/turn"
require "../../../completion/message"
require "../../internal/thoughts"
require "../streaming"
require "./step"
require "./content_delta"
require "./interaction_sse_event"
require "./interactions_event"
require "./interactions_frame"

module Crig
  module Providers
    module Gemini
      module Interactions
        # The writer an Interactions decoder fills (upstream
        # `Out<'id, Completion>` for this wire). Both wires are completions, so
        # it is the same writer GenerateContent decodes into.
        alias Writer = Crig::Wire::Out(
          Crig::Operation::Completion,
          Crig::Streaming::StreamEvent,
          Crig::Operation::Finish,
          Crig::Operation::Turn,
        )

        # One content item as the decoder writes it (upstream's private
        # `Chunk`): a thought summary and its signature, answer text, a whole
        # call, or a content item the choice has no part for (kept verbatim on
        # a text part's metadata).
        struct InteractionChunk
          enum Kind
            Thought
            Text
            Call
            Raw
          end

          getter kind : Kind
          getter text : String
          getter signature : String?
          getter name : String?
          getter arguments : JSON::Any?
          getter id : String?
          getter params : JSON::Any?

          def initialize(
            @kind : Kind,
            @text : String = "",
            @signature : String? = nil,
            @name : String? = nil,
            @arguments : JSON::Any? = nil,
            @id : String? = nil,
            @params : JSON::Any? = nil,
          )
          end

          def self.thought(text : String, signature : String?) : self
            new(Kind::Thought, text: text, signature: signature)
          end

          def self.text(text : String) : self
            new(Kind::Text, text: text)
          end

          def self.call(name : String, arguments : JSON::Any?, id : String?) : self
            new(Kind::Call, name: name, arguments: arguments, id: id)
          end

          def self.raw(params : JSON::Any) : self
            new(Kind::Raw, params: params)
          end
        end

        # The Gemini Interactions wire's decoder: one state machine folds the
        # whole interaction resource and its stream of steps (upstream
        # `streaming::InteractionsDecoder`, #2538).
        #
        # EOF without `interaction.completed` is truncation, not successful
        # completion: the decoder has nothing to add at the end of the reply, so
        # the inherited `eof` raises (`ProviderError::Truncated`).
        class InteractionsDecoder < Crig::Wire::Decoder(
          Crig::Operation::Completion,
          InteractionsEvent,
          Crig::HttpClient::WireFrame,
          Writer,
        )
          # The thought boundaries inferred from content transitions and
          # signatures.
          @thoughts : Crig::Providers::Internal::Thoughts
          # The answer text part text chunks extend.
          @text : Int32?

          def initialize
            @thoughts = Crig::Providers::Internal::Thoughts.new
            @text = nil
          end

          def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(InteractionsEvent)
            InteractionsFrame.classify(frame.as_str)
          end

          def decode(event : InteractionsEvent, writer : Writer) : Crig::Wire::Flow
            event_sse = if sse = event.sse
                          sse
                        else
                          # The whole interaction states its content at once, in the order
                          # a stream would write it.
                          interaction = event.whole.as(Interaction)
                          interaction.output_contents.each do |content|
                            if chunk = content_chunk(content)
                              write(chunk, writer)
                            end
                          end
                          InteractionSseEvent.interaction_completed(interaction)
                        end

            case event_sse.kind
            in .step_delta?
              decode_step_delta(event_sse, writer)
            in .step_start?
              decode_step_start(event_sse, writer)
            in .step_stop?
              # A completed call with malformed arguments fails the reply.
              writer.close_pending(event_sse.index.as(Int32), Crig::Operation::IfMalformed::Fail)
            in .interaction_completed?
              return finish_interaction(event_sse.interaction.as(Interaction), writer)
            in .error?
              # Preserve the modeled error fields without inventing an HTTP
              # status for an in-band failure.
              raise Crig::ProviderError.from_provider_body(event_sse.to_json)
            in .interaction_created?, .interaction_status_update?
              # The lifecycle is not content: neither changes the fold.
            end

            Crig::Wire::Flow::More
          end

          # One `step.delta`. Argument fragments extend an open call; a thought
          # summary and a thought signature are the pieces of a reasoning block;
          # everything else restates a whole content item.
          private def decode_step_delta(event : InteractionSseEvent, writer : Writer) : Nil
            index = event.index.as(Int32)
            delta = event.delta.as(ContentDelta)
            case delta.kind
            in .arguments_delta?
              fragment = delta.arguments_delta.as(ArgumentsDelta).arguments
              if fragment && !writer.pending_name(index).empty?
                writer.call_fragment(
                  index,
                  Crig::Operation::CallFragment.new(arguments: fragment),
                )
              else
                Log.warn do
                  "gemini arguments_delta at step #{index} has no open function call; dropping the fragment"
                end
              end
            in .thought_summary?
              summary = delta.thought_summary.as(ThoughtSummaryDelta).content
              if summary.kind.text?
                write(
                  InteractionChunk.thought(summary.text.as(TextContent).text, nil),
                  writer,
                )
              end
            in .thought_signature?
              # Signatures must survive even when no reasoning text streamed.
              @thoughts.signature(writer, delta.thought_signature.as(ThoughtSignatureDelta).signature)
            in .text?, .image?, .audio?, .document?, .video?, .function_call?,
               .function_result?, .code_execution_call?, .code_execution_result?,
               .url_context_call?, .url_context_result?, .google_search_call?,
               .google_search_result?, .mcp_server_tool_call?, .mcp_server_tool_result?,
               .file_search_result?
              restated = delta_content(delta)
              if restated && (chunk = content_chunk(restated))
                write(chunk, writer)
              end
            end
          end

          # One `step.start`. A function call step stays *open*: its arguments
          # may arrive in later deltas, and the arguments it announces are a
          # fallback rather than a fragment, so they are never concatenated with
          # those deltas.
          private def decode_step_start(event : InteractionSseEvent, writer : Writer) : Nil
            index = event.index.as(Int32)
            step = event.step.as(Step)
            if step.kind.function_call?
              call = step.item.as(Content).function_call.as(FunctionCallContent)
              if name = call.name
                @thoughts.boundary
                close_text(writer)
                writer.call_fragment(
                  index,
                  Crig::Operation::CallFragment.new(id: call.id, name: name),
                )
                if arguments = call.arguments
                  unless arguments.as_h?.try(&.empty?)
                    writer.announce_pending(index, arguments)
                  end
                end
                return
              end
            end

            step_start_chunks(step).each { |chunk| write(chunk, writer) }
          end

          # The provider's end: every still-pending call closes, the open text
          # and reasoning parts close, and the native record the reply built
          # becomes its provider document.
          private def finish_interaction(interaction : Interaction, writer : Writer) : Crig::Wire::Flow
            # Provider completion finalizes calls even without step.stop.
            writer.pending_calls.each do |index|
              Log.debug { "closing gemini function-call step #{index} left open at interaction.completed" }
              writer.close_pending(index, Crig::Operation::IfMalformed::Fail)
            end
            close_text(writer)
            @thoughts.close(writer, nil)

            model_version = interaction.model
            native = Streaming::StreamingCompletionResponse.new(
              usage: interaction.usage,
              interaction: interaction,
              model_version: model_version,
            )
            writer.raw(JSON.parse(native.to_json))
            # The lifecycle status supplies the finish reason; an absent status
            # stays unknown.
            reason = interaction.status.try { |status| Crig::Providers::Gemini::Interactions.map_interaction_status(status) }
            writer.end(
              Crig::Operation::Finish.new(
                usage: native.token_usage || Crig::Completion::Usage.new,
                reason: reason,
                response_id: interaction.id,
                model: model_version,
              ),
            )
          end

          private def close_text(writer : Writer) : Nil
            if slot = @text
              @text = nil
              writer.end_text(slot)
            end
          end

          # Write one content item: thoughts, the boundary text or a call makes,
          # text, then the call.
          private def write(chunk : InteractionChunk, writer : Writer) : Nil
            case chunk.kind
            in .thought?
              close_text(writer) unless chunk.text.empty?
              @thoughts.fragment(writer, chunk.text)
              if signature = chunk.signature
                @thoughts.signature(writer, signature)
              end
            in .text?
              return if chunk.text.empty?

              @thoughts.boundary
              slot = (@text ||= writer.open_text)
              writer.write_text(slot, chunk.text)
            in .call?
              @thoughts.boundary
              close_text(writer)
              Gemini::SharedParts.function_call(
                writer,
                chunk.name || "",
                chunk.arguments || JSON::Any.new({} of String => JSON::Any),
                chunk.id,
                nil,
              )
            in .raw?
              @thoughts.boundary
              close_text(writer)
              slot = writer.open_text
              writer.text_params(slot, chunk.params.as(JSON::Any))
              writer.end_text(slot)
            end
          end

          # The content item a `step.delta` restates: a text or whole-call delta
          # is the item itself. Every other delta kind carries nothing the
          # stream vocabulary models.
          private def delta_content(delta : ContentDelta) : Content?
            case delta.kind
            in .text?
              text = delta.text.as(TextDelta)
              text.text.try do |value|
                Content.text(TextContent.new(value, text.annotations))
              end
            in .function_call?
              Content.function_call(delta.function_call.as(FunctionCallContent))
            in .arguments_delta?, .thought_summary?, .thought_signature?, .image?,
               .audio?, .document?, .video?, .function_result?, .code_execution_call?,
               .code_execution_result?, .url_context_call?, .url_context_result?,
               .google_search_call?, .google_search_result?, .mcp_server_tool_call?,
               .mcp_server_tool_result?, .file_search_result?
              nil
            end
          end

          private def step_start_chunks(step : Step) : Array(InteractionChunk)
            case step.kind
            in .model_output?
              # A model output can interleave multiple text and call items.
              step.content.compact_map { |content| content_chunk(content) }
            in .function_call?
              if chunk = content_chunk(step.item.as(Content))
                [chunk]
              else
                [] of InteractionChunk
              end
            in .user_input?, .thought?, .function_result?, .code_execution_call?,
               .code_execution_result?, .url_context_call?, .url_context_result?,
               .google_search_call?, .google_search_result?, .mcp_server_tool_call?,
               .mcp_server_tool_result?, .file_search_result?
              [] of InteractionChunk
            end
          end

          # A supported output content item as the chunk it writes; other
          # content is skipped.
          private def content_chunk(content : Content) : InteractionChunk?
            case content.kind
            in .text?
              text = content.text.as(TextContent).text
              text.empty? ? nil : InteractionChunk.text(text)
            in .function_call?
              call = content.function_call.as(FunctionCallContent)
              name = call.name
              return unless name

              InteractionChunk.call(name, call.arguments, call.id)
            in .thought?
              # A thought the reply states whole: the summary's text is the
              # part's content and the signature closes it, the same pair the
              # streamed deltas deliver piecewise.
              thought = content.thought.as(ThoughtContent)
              text = (thought.summary || [] of ThoughtSummaryContent).compact_map do |item|
                item.kind.text? ? item.text.as(TextContent).text : nil
              end.join
              return if text.empty? && thought.signature.nil?

              InteractionChunk.thought(text, thought.signature)
            in .image?
              # Images ride on a text part's metadata: the choice has no part
              # for them.
              InteractionChunk.raw(
                JSON.parse(
                  JSON.build do |json|
                    json.object do
                      json.field GEMINI_RAW_CONTENT_KEY do
                        content.to_json(json)
                      end
                    end
                  end,
                ),
              )
            in .audio?, .document?, .video?, .function_result?, .code_execution_call?,
               .code_execution_result?, .url_context_call?, .url_context_result?,
               .google_search_call?, .google_search_result?, .mcp_server_tool_call?,
               .mcp_server_tool_result?, .file_search_result?
              nil
            end
          end
        end
      end
    end
  end
end
