require "json"
require "./messages_decoder"
require "../../../json_utils"
require "../../../operation/completion"
require "../../../wire/document"

module Crig
  module Providers
    module Anthropic
      module Wire
        # The `Message` a streamed Messages reply adds up to (upstream
        # `providers/anthropic/streaming/document.rs`): a streamed reply's `raw`
        # is the body a unary reply states, so one reading of `raw` serves both.
        #
        # `message_start.message` is the skeleton. Each `content_block_start`
        # places its block at its index in `content`. Text, thinking and
        # signature deltas append; `input_json_delta` fragments are parsed into
        # the block's `input` at `content_block_stop` (an empty object when none
        # streamed), and input that does not parse leaves the input the block
        # opened with; a `citations_delta` appends to its block's `citations`;
        # any other delta merges into its block as the decoder merges it.
        # `message_delta` folds its fields and its cumulative `usage` over the
        # skeleton. A whole `message` frame is the document. A reply that failed
        # or was cut short yields the message so far, and one that stated none
        # yields `null`.
        class MessagesDocument
          include Crig::Wire::Document::Reassemble(Crig::HttpClient::WireFrame)

          # The message so far; nil until a frame states part of it.
          @message : Hash(String, JSON::Any)?
          # The input JSON streamed to each block not yet stopped.
          @inputs = {} of Int32 => String

          # Fold one frame into the document, routing it as the decoder does. A
          # frame the wire does not model adds nothing; the driver reports what
          # the decoder makes of one.
          def absorb(frame : Crig::HttpClient::WireFrame) : Nil
            event = MessagesDecoder.new.classify(frame)
            return unless event.kind.known?

            absorb_event(event.known.as(MessagesEvent))
          end

          # The document the absorbed frames add up to: `null` for a reply that
          # stated no part of one. A block still waiting for its input settles
          # here, as it does when the block stops.
          def finish : JSON::Any
            @inputs.keys.each { |index| settle(index) }
            message = @message
            message ? JSON::Any.new(message) : JSON::Any.new(nil)
          end

          # ameba:disable Metrics/CyclomaticComplexity
          private def absorb_event(event : MessagesEvent) : Nil
            if event.kind == "message"
              document = event.fields
              # A whole reply is the document as sent.
              @message = document.as_h?.try(&.dup)
              @inputs.clear
              return
            end

            fields = event.fields
            case fields["type"]?.try(&.as_s?) || ""
            when "message_start"
              if start = fields["message"]?.try(&.as_h?)
                start.each { |key, value| fold(message, key, value) }
              end
            when "content_block_start"
              if (index = index_of(fields)) && (block = fields["content_block"]?.try(&.as_h?))
                @inputs.delete(index)
                place(index, block)
              end
            when "content_block_delta"
              if (index = index_of(fields)) && (delta = fields["delta"]?.try(&.as_h?))
                absorb_delta(index, delta)
              end
            when "content_block_stop"
              settle(index_of(fields) || return)
            when "message_delta"
              absorb_message_delta(fields)
            end
            # `message_stop`, `ping` and `error` add nothing: a failed reply
            # keeps the message so far.
          end

          # The message the frames are building, opened on the first field they
          # state.
          private def message : Hash(String, JSON::Any)
            @message ||= {} of String => JSON::Any
          end

          # The block at `index` in `content`, when one was placed there.
          private def block(index : Int32) : Hash(String, JSON::Any)?
            content = @message.try(&.["content"]?)
            items = content.try(&.as_a?)
            items.try(&.[index]?).try(&.as_h?)
          end

          # Place `block` at `index` in `content`, padding any gap with `null`.
          private def place(index : Int32, block : Hash(String, JSON::Any)) : Nil
            fields = message
            content = fields["content"]?.try(&.as_a?)
            content ||= [] of JSON::Any
            while content.size <= index
              content << JSON::Any.new(nil)
            end
            content[index] = JSON::Any.new(block)
            fields["content"] = JSON::Any.new(content)
          end

          # Fold one block delta: text, thinking and signature append, a
          # citation joins its block's list, and any other field merges into the
          # block as the decoder merges it.
          # ameba:disable Metrics/CyclomaticComplexity
          private def absorb_delta(index : Int32, delta : Hash(String, JSON::Any)) : Nil
            kind = delta["type"]?.try(&.as_s?) || ""
            # A gateway that skips `content_block_start` still streams the
            # block's text, so the first delta opens it, as the decoder does.
            if block(index).nil?
              opened =
                case kind
                when "text_delta"     then {"type" => JSON::Any.new("text"), "text" => JSON::Any.new("")}
                when "thinking_delta" then {"type" => JSON::Any.new("thinking"), "thinking" => JSON::Any.new("")}
                end
              place(index, opened) if opened
            end

            if kind == "input_json_delta"
              if fragment = delta["partial_json"]?.try(&.as_s?)
                @inputs[index] = (@inputs[index]? || "") + fragment
              end
              return
            end

            block = block(index) || return
            if kind == "citations_delta"
              citation = delta["citation"]? || JSON::Any.new(nil)
              citations = block["citations"]?.try(&.as_a?) || [] of JSON::Any
              block["citations"] = JSON::Any.new(citations + [citation])
              return
            end

            merged = Crig::Operation::Completion.merge(JSON::Any.new(block), delta)
            if fields = merged.as_h?
              place(index, fields)
            end
          end

          # Set the `input` of the block at `index` from the JSON streamed to
          # it. Input that does not parse leaves the input the block opened
          # with.
          private def settle(index : Int32) : Nil
            json = @inputs.delete(index) || return
            block = block(index) || return
            input = begin
              Crig::JSONUtils.parse_tool_arguments(json)
            rescue JSON::ParseException
              return
            end
            block["input"] = input
          end

          # `message_delta` folds its fields and then its cumulative `usage` over
          # the skeleton's.
          private def absorb_message_delta(fields : JSON::Any) : Nil
            if delta = fields["delta"]?.try(&.as_h?)
              delta.each { |key, value| fold(message, key, value) }
            end

            terminal = fields["usage"]?.try(&.as_h?) || return
            usage = message["usage"]?.try(&.as_h?) || ({} of String => JSON::Any)
            message["usage"] = JSON::Any.new(usage)
            # Zero input is how some gateways leave the count out of
            # `message_delta`, as the decoder reads it.
            started = usage["input_tokens"]?.try(&.as_i64?).try(&.>=(1_i64)) || false
            terminal.each do |key, value|
              next if key == "input_tokens" && started && value.as_i64? && value.as_i64? == 0

              fold(usage, key, value)
            end
          end

          # The shared folding rule: a non-null value replaces, and `null` only
          # fills an absent key.
          private def fold(target : Hash(String, JSON::Any), key : String, value : JSON::Any) : Nil
            target[key] = value if !value.raw.nil? || !target.has_key?(key)
          end

          private def index_of(fields : JSON::Any) : Int32?
            Crig::JSONUtils.lenient_u64(fields["index"]?).try(&.to_i32)
          end
        end
      end
    end
  end
end
