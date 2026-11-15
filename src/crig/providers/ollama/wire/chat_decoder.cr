require "json"
require "../../../wire/decoder"
require "../../../wire/flow"
require "../../../wire/out"
require "../../../wire/wire"
require "../../../operation/completion"
require "../../../completion"
require "../../internal/thoughts"
require "../../internal/wire"
require "../config"
require "../../ollama"

module Crig
  module Providers
    module Ollama
      module Wire
        # The writer an Ollama reply fills (upstream `Out<'id, Completion>`).
        alias Writer = Crig::Wire::Out(
          Crig::Operation::Completion,
          Crig::Streaming::StreamEvent,
          Crig::Operation::Finish,
          Crig::Operation::Turn,
        )

        # Decodes `/api/chat` records, one whole reply or a stream of NDJSON
        # lines (upstream `providers/ollama.rs::OllamaDecoder`, #2538). Only a
        # `done: true` record ends the reply; EOF alone is truncation.
        #
        # The daemon has no discriminator: a line either decodes as the record
        # shape or is corrupt.
        class ChatDecoder < Crig::Wire::Decoder(
          Crig::Operation::Completion,
          Crig::Providers::Ollama::CompletionResponse,
          Crig::HttpClient::WireFrame,
          Writer,
        )
          def initialize
            @thoughts = Crig::Providers::Internal::Thoughts.new
            @text = nil.as(Int32?)
            @call_index = 0
          end

          def classify(
            frame : Crig::HttpClient::WireFrame,
          ) : Crig::Wire::WireEvent(Crig::Providers::Ollama::CompletionResponse)
            Crig::Providers::Internal::Wire.classify_untyped_line(frame.as_str.to_slice) do |json|
              # The record shape is a hand-written parser, so a body of the wrong
              # shape fails as a cast or a missing key rather than a serde error.
              Crig::Providers::Ollama::CompletionResponse.from_json(json)
            rescue error : TypeCastError | KeyError
              # It is still one decode failure.
              raise JSON::ParseException.new("malformed Ollama record: #{error.message}", 0, 0)
            end
          end

          def decode(
            event : Crig::Providers::Ollama::CompletionResponse,
            writer : Writer,
          ) : Crig::Wire::Flow
            response = event
            done = response.done
            model = response.model
            message = response.message

            if message.kind.assistant?
              reasoning, text = split_reasoning(message, done, model)
              if reasoning
                close_text(writer)
                @thoughts.fragment(writer, reasoning)
              end
              calls = message.tool_calls
              @thoughts.boundary if !text.empty? || !calls.empty?
              unless text.empty?
                slot = @text || writer.open_text
                @text = slot
                writer.write_text(slot, text)
              end
              # An id-less call gets an id rig issues, never the tool name: only
              # the daemon's ids are provider-issued.
              calls.each do |call|
                close_text(writer)
                next if call.function.name.empty?

                writer.call_fragment(
                  @call_index,
                  Crig::Operation::CallFragment.new(id: call.id, name: call.function.name),
                )
                writer.announce_pending(@call_index, call.function.arguments)
                writer.close_pending(@call_index)
                @call_index += 1
              end
            end

            # A nonterminal record does not establish successful completion.
            return Crig::Wire::Flow::More unless done

            close_text(writer)
            @thoughts.close(writer, nil)
            writer.raw(native_record(response))
            writer.end(
              Crig::Operation::Finish.new(
                usage: usage_of(response),
                reason: response.done_reason.try { |reason| finish_of(reason) },
                model: model,
              ),
            )
          end

          # A `done: true` record without explicit thinking splits reasoning the
          # daemon embedded in its content. A partial delta may lack the closing
          # marker, so only a terminal record is split.
          private def split_reasoning(
            message : Crig::Providers::Ollama::Message,
            done : Bool,
            model : String,
          ) : Tuple(String?, String)
            thinking = message.thinking
            content = message.content
            if (thinking.nil? || thinking.empty?) && done
              permits_omitted_start = model.downcase.includes?("qwen3")
              split_legacy_thinking(content, permits_omitted_start)
            else
              {thinking, content}
            end
          end

          # `<think>reasoning</think>visible`, or — for a model whose prefilled
          # opening marker the daemon dropped — `reasoning\n</think>\n\nvisible`.
          # Requiring the full boundary keeps ordinary visible text that merely
          # demonstrates a closing XML-like tag on its own line.
          private def split_legacy_thinking(content : String, permits_omitted_start : Bool) : Tuple(String?, String)
            trimmed = content.lstrip
            if rest = trimmed.lchop?("<think>")
              split = rest.split("</think>", 2)
              return {nil, content} if split.size < 2

              return reasoning_pair(split[0].strip, split[1].lstrip)
            end
            if permits_omitted_start
              split = trimmed.split("\n</think>\n\n", 2)
              return {nil, content} if split.size < 2

              return reasoning_pair(split[0].strip, split[1].lstrip)
            end
            {nil, content}
          end

          private def reasoning_pair(reasoning : String, visible : String) : Tuple(String?, String)
            return {nil, visible} if reasoning.empty?

            {reasoning, visible}
          end

          private def close_text(writer : Writer) : Nil
            slot = @text
            return unless slot

            @text = nil
            writer.end_text(slot)
          end

          # The daemon reports prompt and generation counts but no total; the
          # total is derived only when both are present.
          private def usage_of(response : Crig::Providers::Ollama::CompletionResponse) : Crig::Completion::Usage
            input = response.prompt_eval_count
            output = response.eval_count
            total = (input && output) ? input + output : nil
            Crig::Completion::Usage.new(
              input_tokens: input,
              output_tokens: output,
              total_tokens: total,
            )
          end

          private def finish_of(reason : String) : Crig::Completion::FinishReason
            case reason
            when "stop"
              Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Stop)
            when "length"
              Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Length)
            else
              Crig::Completion::FinishReason.new(Crig::Completion::FinishReason::Kind::Other, reason)
            end
          end

          # The terminal record as the reply's raw document: the daemon's own
          # counters and reason, without the content they ended.
          private def native_record(response : Crig::Providers::Ollama::CompletionResponse) : JSON::Any
            JSON.parse(JSON.build do |json|
              json.object do
                json.field "model", response.model
                json.field "done_reason", response.done_reason
                json.field "total_duration", response.total_duration
                json.field "load_duration", response.load_duration
                json.field "prompt_eval_count", response.prompt_eval_count
                json.field "prompt_eval_duration", response.prompt_eval_duration
                json.field "eval_count", response.eval_count
                json.field "eval_duration", response.eval_duration
              end
            end)
          end
        end
      end
    end
  end
end
