require "json"
require "../streaming"
require "./chat"
require "../../../json_utils"
require "../../../wire/document"

module Crig
  module Providers
    module Cohere
      module Wire
        # The native chat response a stream of events adds up to (upstream
        # `providers/cohere/streaming/document.rs`, `document::ChatResponse`): a
        # streamed reply's `raw` is the body a unary call returns.
        #
        # `message-start` gives `id` and the message's skeleton, less an empty
        # `tool_plan`, which a unary reply without a plan leaves out.
        # `content-start` places a content part at its index and `content-delta`
        # appends to its text fields. `tool-plan-delta` appends to
        # `message.tool_plan`. `tool-call-start` places a call at its index and
        # `tool-call-delta` appends to its `function.arguments`. `citation-start`
        # places a citation at its index in `message.citations`. A frame's
        # `logprobs` join the reply's. `message-end` gives `finish_reason`,
        # `usage` and, on a failed reply, `error`. A whole reply is its own
        # document.
        class ChatDocument
          include Crig::Wire::Document::Reassemble(Crig::HttpClient::WireFrame)

          # The frames' classifier, shared with the decoder so the two route a
          # frame alike (upstream `ChatResponse`'s `classifier`).
          @classifier = ChatDecoder.new

          # The top-level fields: `id`, then what `message-end` states.
          @top = {} of String => JSON::Any
          # The message fields `message-start` states.
          @message = {} of String => JSON::Any
          # Content parts, calls and citations, by the index their event states.
          @content = {} of Int64 => Hash(String, JSON::Any)
          @tool_calls = {} of Int64 => Hash(String, JSON::Any)
          @citations = {} of Int64 => JSON::Any
          @tool_plan : String?
          @logprobs = [] of JSON::Any
          # A whole reply, which is the document as sent.
          @whole : JSON::Any?

          # Fold one frame. A frame the wire does not model is no part of the
          # document; the driver reports what the decoder makes of one.
          def absorb(frame : Crig::HttpClient::WireFrame) : Nil
            event = @classifier.classify(frame)
            return unless event.kind.known?

            fields = event.known.as(ChatEvent).document
            return unless fields

            absorb_fields(fields)
          end

          # The document the absorbed frames add up to: `null` when no frame
          # stated anything.
          def finish : JSON::Any
            if whole = @whole
              return whole
            end

            message = @message
            if !@content.empty?
              message["content"] = parts(@content)
            end
            if !@tool_calls.empty?
              message["tool_calls"] = parts(@tool_calls)
            end
            if !@citations.empty?
              message["citations"] = JSON::Any.new(@citations.keys.sort!.map { |index| @citations[index] })
            end
            if (plan = @tool_plan) && !plan.empty?
              message["tool_plan"] = JSON::Any.new(plan)
            end

            document = @top
            document["message"] = JSON::Any.new(message) unless message.empty?
            document["logprobs"] = JSON::Any.new(@logprobs) unless @logprobs.empty?
            return JSON::Any.new(nil) if document.empty?

            JSON::Any.new(document)
          end

          # A frame of each kind the wire models, folded into its slot.
          # ameba:disable Metrics/CyclomaticComplexity
          private def absorb_fields(fields : JSON::Any) : Nil
            index = Crig::JSONUtils.lenient_u64(fields["index"]?) || 0_i64
            case fields["type"]?.try(&.as_s?) || ""
            when ""
              @whole = fields
            when "message-start"
              absorb_message_start(fields)
            when "content-start"
              if part = stated_object(fields, "content")
                @content[index] = part
              end
            when "content-delta"
              if delta = stated_object(fields, "content")
                slot = @content[index] ||= {} of String => JSON::Any
                append(slot, delta)
              end
            when "tool-plan-delta"
              if plan = fields.dig?("delta", "message", "tool_plan").try(&.as_s?)
                @tool_plan = (@tool_plan || "") + plan
              end
            when "tool-call-start"
              if call = stated_object(fields, "tool_calls")
                @tool_calls[index] = call
              end
            when "tool-call-delta"
              if delta = stated_object(fields, "tool_calls")
                slot = @tool_calls[index] ||= {} of String => JSON::Any
                append(slot, delta)
              end
            when "citation-start"
              if citation = fields.dig?("delta", "message", "citations")
                @citations[index] = citation
              end
            when "message-end"
              if delta = fields["delta"]?.try(&.as_h?)
                append(@top, delta)
              end
            end

            collect_logprobs(fields)
          end

          private def absorb_message_start(fields : JSON::Any) : Nil
            if id = fields["id"]?
              @top["id"] = id
            end
            message = fields.dig?("delta", "message").try(&.as_h?)
            return unless message

            skeleton = message.dup
            # The skeleton states an empty plan; a unary reply with no plan
            # states none.
            if skeleton.has_key?("tool_plan")
              plan = skeleton.delete("tool_plan")
              if (text = plan.try(&.as_s?)) && !text.empty?
                @tool_plan = (@tool_plan || "") + text
              end
            end
            append(@message, skeleton)
          end

          # The object a frame states under `delta.message.<key>`.
          private def stated_object(fields : JSON::Any, key : String) : Hash(String, JSON::Any)?
            fields.dig?("delta", "message", key).try(&.as_h?)
          end

          # Fold `fields` into `into`: a string appends to a string, an object
          # folds into an object, any other non-null value replaces, and `null`
          # only fills an absent key.
          private def append(into : Hash(String, JSON::Any), fields : Hash(String, JSON::Any)) : Nil
            fields.each do |key, value|
              if current = into[key]?
                if (text = current.as_s?) && (more = value.as_s?)
                  into[key] = JSON::Any.new(text + more)
                  next
                end
                if (inner = current.as_h?) && (nested = value.as_h?)
                  append(inner, nested)
                  next
                end
                # A `null` only fills an absent key.
                next if value.raw.nil?
              end
              into[key] = value
            end
          end

          # A frame's `logprobs`: a list extends the reply's, a single value is
          # one more, and `null` states none.
          private def collect_logprobs(fields : JSON::Any) : Nil
            logprobs = fields["logprobs"]?
            return if logprobs.nil? || logprobs.raw.nil?

            if list = logprobs.as_a?
              @logprobs.concat(list)
            else
              @logprobs << logprobs
            end
          end

          # The parts `slots` holds, in index order.
          private def parts(slots : Hash(Int64, Hash(String, JSON::Any))) : JSON::Any
            JSON::Any.new(slots.keys.sort!.map { |index| JSON::Any.new(slots[index]) })
          end
        end
      end
    end
  end
end
