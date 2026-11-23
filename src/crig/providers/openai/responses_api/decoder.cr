require "json"
require "./event"
require "./frames"
require "./streaming"
require "../../../http_client"
require "../../../wire/decoder"
require "../../../wire/flow"
require "../../../wire/out"
require "../../../operation/completion"
require "../../../operation/call_fragment"
require "../../../operation/if_malformed"
require "../../../operation/seal"
require "../../internal/wire"

module Crig
  module Providers
    module OpenAI
      # The writer a Responses decoder fills (upstream
      # `Out<'id, Completion>` for the Responses wire).
      alias ResponsesWriter = Crig::Wire::Out(
        Crig::Operation::Completion,
        Crig::Streaming::StreamEvent,
        Crig::Operation::Finish,
        Crig::Operation::Turn,
      )

      # The OpenAI Responses wire's decoder (upstream `ResponsesDecoder`,
      # #2538, #2636): one state machine for the SSE stream, the unary body and
      # a replayed body, turning frames into a reply's parts — text, reasoning,
      # then buffered tool calls — and ending it with the provider's terminal
      # record.
      #
      # A text or refusal delta extends its message item's own part, so two
      # `message` items aggregate as two parts instead of concatenating; a
      # terminal restating text a delta already delivered publishes nothing a
      # second time; and reasoning keeps one part per output slot, closed by the
      # item's own restatement.
      class ResponsesDecoder < Crig::Wire::Decoder(
        Crig::Operation::Completion,
        ResponsesEvent,
        Crig::HttpClient::WireFrame,
        ResponsesWriter,
      )
        # What states a message item: its `added` event opens one, its `done`
        # event completes it, and a terminal restates it.
        enum Statement
          Added
          Done
          Terminal
        end

        # What a `message` output item says about itself rather than its
        # content.
        class MessageItem
          property id : String
          property phase : String?
          property? done : Bool

          def initialize(@id : String = "", @phase : String? = nil, @done : Bool = false)
          end
        end

        # Stable descriptor name the reply is attributed to: ChatGPT and
        # Copilot stream this exact wire shape, so it is an input rather than a
        # baked-in `"openai"`.
        getter provider : String
        # Whether to repair absent envelope indices before retrying
        # classification. Selected by contract, independently of unary or
        # streaming mode.
        getter? repair_envelopes : Bool

        @upstream_reasoning_issuer : Bool
        # The terminal event's response object: the provider's own document of
        # the turn, and the response's `raw`.
        @document : JSON::Any?
        # What the terminal event says about the turn, filled in as the stream
        # reports it.
        @status : ResponseStatus?
        @incomplete_details : IncompleteDetailsReason?
        @usage : ResponsesUsage?
        @message_id : String?
        @response_id : String?
        @response_model : String?
        # The text part of each message item. A text or refusal delta carrying
        # another `item_id` extends that item's part.
        @texts : Hash(String, Int32)
        # The message item whose text part fragments without an `item_id`
        # extend (ChatGPT's envelope-less replays).
        @current_text_item : String?
        # The part fragments without any item id extend.
        @anonymous_text : Int32?
        @anonymous_text_slot : Int64?
        # The message items whose visible text a delta already delivered, and
        # whether any fragment arrived that could not be attributed to one.
        @delta_text_items : Set(String)
        @delta_text_slots : Set(Int64)
        @unattributed_text_delta : Bool
        # The message items, by id and output slot, whose content-part extras
        # are already on their text part.
        @extras_items : Set(String)
        @extras_slots : Set(Int64)
        # The reasoning part of each output slot.
        @reasoning : Hash(Int64, Int32)
        # The output slot of each keyed text part, and of the anonymous one.
        @text_slots : Hash(String, Int64)
        # The message items the reply stated, and the one each output slot
        # holds.
        @message_items : Array(MessageItem)
        @message_slots : Hash(Int64, Int32)

        def initialize(
          @provider : String = "openai",
          @repair_envelopes : Bool = false,
          @upstream_reasoning_issuer : Bool = false,
        )
          @document = nil
          @status = nil
          @incomplete_details = nil
          @usage = nil
          @message_id = nil
          @response_id = nil
          @response_model = nil
          @texts = {} of String => Int32
          @current_text_item = nil
          @anonymous_text = nil
          @anonymous_text_slot = nil
          @delta_text_items = Set(String).new
          @part_params = {} of Int32 => JSON::Any
          @delta_text_slots = Set(Int64).new
          @unattributed_text_delta = false
          @extras_items = Set(String).new
          @extras_slots = Set(Int64).new
          @reasoning = {} of Int64 => Int32
          @text_slots = {} of String => Int64
          @message_items = [] of MessageItem
          @message_slots = {} of Int64 => Int32
        end

        # Record reasoning as issued by the upstream model's family, for a
        # gateway that relays each upstream's own reasoning state.
        def with_upstream_reasoning_issuer : self
          @upstream_reasoning_issuer = true
          self
        end

        # Salvage replayed frames that omit their envelope bookkeeping.
        def with_envelope_repair : self
          @repair_envelopes = true
          self
        end

        # Recognize the sentinel and the bare error event, then try the frame,
        # whole-body, and error-envelope classifiers in order. A frame whose
        # type rig does not model is unmodeled, not corrupt.
        def classify(frame : Crig::HttpClient::WireFrame) : Crig::Wire::WireEvent(ResponsesEvent)
          data = frame.as_str
          return classify_payload(data) unless @repair_envelopes

          # Replayed bodies omit envelope bookkeeping fields; salvage them
          # through the same classifier (upstream `Decoder::classify`).
          Crig::Providers::Internal::Wire.classify_with_repair(
            data,
            ->(payload : String) { classify_payload(payload) },
            ->(payload : String) { ResponsesFrames.repair_envelope(payload) },
            ->(error : JSON::ParseException) {
              JSON::ParseException.new(
                "invalid JSON frame in buffered Responses SSE body: #{error.message}", 0, 0)
            },
            -> {
              JSON::ParseException.new(
                "malformed `#{ResponsesFrames.type_of(data)}` event in buffered Responses SSE body", 0, 0)
            },
          )
        end

        # Write one classified event into the reply.
        def decode(event : ResponsesEvent, writer : ResponsesWriter) : Crig::Wire::Flow
          case event.kind
          in .frame?
            decode_frame(event, writer)
          in .whole?
            replay_whole_response(event.response.as(CompletionResponsePayload), writer)
          in .failure?
            raise Crig::ProviderError.from_provider_body(event.raw || "")
          in .sentinel?
            # Nothing to write: the provider's end is its terminal event.
            Crig::Wire::Flow::More
          end
        end

        private def classify_payload(data : String) : Crig::Wire::WireEvent(ResponsesEvent)
          return Crig::Wire::WireEvent(ResponsesEvent).known(ResponsesEvent.sentinel) if data.strip == "[DONE]"
          # A bare `error` event carries no envelope and is this wire's own
          # terminal failure.
          if ResponsesFrames.error_event?(data)
            return Crig::Wire::WireEvent(ResponsesEvent).known(ResponsesEvent.failure(data))
          end

          Crig::Providers::Internal::Wire.classify_or(
            data,
            ->(payload : String) { classify_frame(payload) },
            ->(payload : String) {
              Crig::Providers::Internal::Wire.classify_or(
                payload,
                ->(body : String) { classify_whole_body(body) },
                ->(body : String) { classify_error_envelope(body) },
              )
            },
          )
        end

        # A frame rig models by its `type` tag.
        private def classify_frame(data : String) : Crig::Wire::WireEvent(ResponsesEvent)
          Crig::Providers::Internal::Wire.classify_tagged_frame(
            data,
            "type",
            ->(kind : String) { ResponsesFrames::KNOWN_TYPES.includes?(kind) },
          ) do |payload|
            ResponsesEvent.frame(payload, ResponsesFrames.parse_chunk(payload))
          end
        end

        # The unary reply: the response object itself, which carries no `type`
        # discriminator because it is not an event.
        private def classify_whole_body(data : String) : Crig::Wire::WireEvent(ResponsesEvent)
          Crig::Providers::Internal::Wire.classify_marker_keyed_frame(
            data,
            ["object", "output", "status", "error"],
          ) do |payload|
            ResponsesEvent.whole(CompletionResponsePayload.from_json(payload))
          end
        end

        # A success whose body is the provider's error envelope instead of a
        # response. The envelope's own `error` field is the proof of its shape;
        # the error itself is built from the raw body the provider stated.
        private def classify_error_envelope(data : String) : Crig::Wire::WireEvent(ResponsesEvent)
          Crig::Providers::Internal::Wire.classify_marker_keyed_frame(
            data,
            ["error"],
          ) do |payload|
            ResponsesEvent.failure(payload)
          end
        end

        private def decode_frame(event : ResponsesEvent, writer : ResponsesWriter) : Crig::Wire::Flow
          case chunk = event.chunk
          when StreamingDeltaChunk
            decode_item_chunk(chunk.chunk, writer)
            Crig::Wire::Flow::More
          when StreamingResponseChunk
            response_chunk = chunk.chunk
            case response_chunk.kind
            in .response_completed?, .response_incomplete?
              # `response.incomplete` is a genuine terminal (hitting
              # `max_output_tokens`, say): the partial output and usage are
              # kept, and the status maps to the finish reason.
              record_terminal(response_chunk.response, writer)
              finish_reply(writer)
            in .response_failed?
              raise Crig::ProviderError.from_provider_body(event.raw || "")
            in .response_created?, .response_in_progress?
              Crig::Wire::Flow::More
            end
          else
            Crig::Wire::Flow::More
          end
        end

        private def decode_item_chunk(chunk : ItemChunk, writer : ResponsesWriter) : Nil
          item_id = chunk.item_id
          output_index = chunk.output_index

          case data = chunk.data
          when OutputItemAdded
            item = data.message.item
            case item.kind
            when .function_call?
              function_call = require_function_call(item)
              # A function call interleaving a message item: a later fragment
              # without an item id cannot belong to that item.
              @current_text_item = nil
              # Without a call_id the item id cannot become a fabricated
              # tool-result correlator: rig issues the id.
              writer.call_fragment(output_index.to_i, call_identity(function_call))
            when .message?
              note_message_item(output_index, require_message(item), Statement::Added)
            end
          when OutputItemDone
            # Any completed item ends the one it carried; a fragment arriving
            # afterwards names its own item.
            @current_text_item = nil
            push_output_item_done(data.message.item, output_index, writer)
          when OutputTextDelta, RefusalDelta
            # Text and refusal deltas are the same visible-text stream: a
            # refusal is the assistant's message for that turn.
            delta = data.chunk
            note_text_delta(output_index, item_id)
            writer.write_text(text_part(output_index, item_id, writer), delta.delta)
          when ReasoningSummaryTextDelta
            # Summary and raw-reasoning deltas are fragments of the item's
            # reasoning part.
            @current_text_item = nil
            writer.write_reasoning(reasoning_part(output_index, writer), data.chunk.delta)
          when ReasoningTextDelta
            @current_text_item = nil
            writer.write_reasoning(reasoning_part(output_index, writer), data.chunk.delta)
          when FunctionCallArgsDelta
            @current_text_item = nil
            writer.call_fragment(
              output_index.to_i,
              Crig::Operation::CallFragment.new(arguments: data.chunk.delta),
            )
          when ContentPartAdded, ContentPartDone, OutputTextDone, RefusalDone,
               FunctionCallArgsDone, ReasoningSummaryPartAdded, ReasoningSummaryPartDone,
               ReasoningSummaryTextDone, ReasoningTextDone
            # These restate what a delta already delivered.
          end
        end

        # The reasoning part of an output slot, opened by its first fragment.
        private def reasoning_part(output_index : Int64, writer : ResponsesWriter) : Int32
          @reasoning[output_index] ||= writer.open_reasoning
        end

        # The text part a fragment of the message item `item_id` at
        # `output_index` extends.
        private def text_part(output_index : Int64, item_id : String?, writer : ResponsesWriter) : Int32
          key = item_id
          key = @current_text_item if key.nil? || key.empty?
          if key
            @current_text_item = key
            @text_slots[key] = output_index unless @text_slots.has_key?(key)
            @texts[key] ||= writer.open_text
          else
            @anonymous_text_slot ||= output_index
            @anonymous_text ||= writer.open_text
          end
        end

        # Record what `statement` says about the message item at
        # `output_index`. An item is found by its id first: a terminal may
        # shift positions, and a stream whose indices were repaired to zero puts
        # every item in one slot. An empty id or an absent `phase` erases
        # nothing.
        # ameba:disable Metrics/CyclomaticComplexity
        private def note_message_item(
          output_index : Int64,
          message : OutputMessage,
          statement : Statement,
        ) : Nil
          known = @message_items.index { |item| !message.id.empty? && item.id == message.id }
          slot = @message_slots[output_index]?
          case statement
          in .added?
            slot = nil
          in .done?
            slot = nil if slot && @message_items[slot].done?
          in .terminal?
          end

          at = known || slot
          if at.nil?
            @message_items << MessageItem.new
            at = @message_items.size - 1
          end
          at = at.as(Int32)
          # The terminal's positions are not the stream's.
          if !statement.terminal? || !@message_slots.has_key?(output_index)
            @message_slots[output_index] = at
          end

          item = @message_items[at]
          wins = statement.done? || !item.done?
          if !message.id.empty? && (wins || item.id.empty?)
            item.id = message.id
          end
          if phase = message.phase
            if wins || item.phase.nil?
              item.phase = phase
            end
          end
          item.done = true if statement.done?
        end

        # ameba:enable Metrics/CyclomaticComplexity

        # Put each message item's `phase` on the text part its content built,
        # once, at the end of the reply. A part is its item's by id, or else by
        # output slot: a gateway may name a message's deltas with ids its item
        # events do not use. When the reply carries several message items, each
        # part also records its item's id, so replay can send each item back as
        # itself.
        private def attach_message_items(writer : ResponsesWriter) : Nil
          several = @message_items.size > 1
          @texts.each do |key, part|
            item = message_item_for(key, @text_slots[key]?)
            next unless item

            extras = message_item_extras(item, several)
            write_text_params(part, extras, writer) if extras
          end
          return unless part = @anonymous_text

          item = message_item_for(nil, @anonymous_text_slot)
          return unless item

          extras = message_item_extras(item, several)
          write_text_params(part, extras, writer) if extras
        end

        # The message item a text part belongs to: its own id first, then the
        # output slot its deltas named.
        private def message_item_for(key : String?, slot : Int64?) : MessageItem?
          if key
            index = @message_items.index { |item| !item.id.empty? && item.id == key }
            return @message_items[index] if index
          end
          if at = slot.try { |slot_index| @message_slots[slot_index]? }
            @message_items[at]
          end
        end

        # The extras a message item's text part records at the end of the
        # reply: its `phase`, and its own id when the reply carries several
        # message items.
        private def message_item_extras(item : MessageItem, several : Bool) : JSON::Any?
          inner = {} of String => JSON::Any
          if phase = item.phase
            inner["phase"] = JSON::Any.new(phase)
          end
          if several && !item.id.empty?
            inner["message_id"] = JSON::Any.new(item.id)
          end
          return if inner.empty?

          JSON.parse({OPENAI_RESPONSES_EXTRAS_KEY => inner}.to_json)
        end

        # Record that a delta delivered the visible text of a message item.
        # The output slot is always recorded; the item id is recorded on top of
        # it, because a delta the wire did not attribute extends whichever text
        # part is current.
        private def note_text_delta(output_index : Int64, item_id : String?) : Nil
          @delta_text_slots << output_index
          key = item_id
          key = @current_text_item if key.nil? || key.empty?
          if key
            @delta_text_items << key
          else
            @unattributed_text_delta = true
          end
        end

        # Whether a delta already delivered the visible text of the message
        # item at `output_index`. An unattributable fragment counts for every
        # item: nothing on the wire says which item the terminal restates, so
        # the merge withholds rather than state one turn's text twice.
        private def delta_delivered_text?(output_index : Int64, item_id : String) : Bool
          @unattributed_text_delta ||
            @delta_text_slots.includes?(output_index) ||
            @delta_text_items.includes?(item_id)
        end

        # Whether a delta delivered this message item's text at the *stream's*
        # slot for it. The terminal's array position is not the stream's — a
        # gateway may shift the arrays, and it may name a message's deltas with
        # ids its item events do not use — so the item's noted slots are checked
        # too. Without this, a restated message is published a second time.
        private def delivered_at_stream_slot?(message : OutputMessage) : Bool
          return false if message.id.empty? && @message_items.empty?

          @message_slots.each do |slot, position|
            item = @message_items[position]?
            next unless item
            next unless item.id == message.id || (item.id.empty? && message.id.empty?)

            return true if delta_delivered_text?(slot, message.id)
          end
          false
        end

        # Publish one message item's visible text as the fragments that built
        # it, recording what it delivered.
        private def publish_message_text(
          output_index : Int64,
          message : OutputMessage,
          writer : ResponsesWriter,
        ) : Nil
          note_text_delta(output_index, message.id) unless message.content.empty?
          note_extras(output_index, message.id)
          part = nil.as(Int32?)
          extras = nil.as(JSON::Any?)
          message.content.each do |content|
            text = content.to_completion_content.text
            next unless text

            slot = text_part(output_index, message.id, writer)
            part = slot
            writer.write_text(slot, text.text)
            if params = text.additional_params
              # Every content part's extras land on the item's one text part:
              # an annotation list grows in content-part order rather than the
              # last part replacing the ones before it.
              extras = extras ? merge_extras_value(extras, params) : params
            end
          end
          if (slot = part) && (params = extras)
            write_text_params(slot, params, writer)
          end
        end

        # Two content parts' extras on one text part: every key the second
        # states wins except an array, which grows, so annotations accumulate in
        # content-part order.
        private def merge_content_extras(left : JSON::Any?, right : JSON::Any) : JSON::Any
          return right unless left

          merge_extras_value(left, right)
        end

        # Give a text part `params`, merged with what the part already states so
        # a later statement (a phase after annotations) adds to it rather than
        # replacing it.
        private def write_text_params(slot : Int32, params : JSON::Any, writer : ResponsesWriter) : Nil
          merged = @part_params[slot]?.try { |previous| merge_extras_value(previous, params) } || params
          @part_params[slot] = merged
          writer.text_params(slot, merged)
        end

        # Two extras documents on one part: a hash merges key by key, an array
        # concatenates (annotations accumulate in content-part order), and every
        # other value is the second's.
        private def merge_extras_value(left : JSON::Any, right : JSON::Any) : JSON::Any
          if (merged = left.as_h?) && (incoming = right.as_h?)
            result = merged.dup
            incoming.each do |key, value|
              previous = result[key]?
              result[key] = previous ? merge_extras_value(previous, value) : value
            end
            JSON::Any.new(result)
          elsif (previous = left.as_a?) && (added = right.as_a?)
            JSON::Any.new(previous.as(Array(JSON::Any)) + added.as(Array(JSON::Any)))
          else
            right
          end
        end

        # Record that the message item at `output_index` has its extras on its
        # text part.
        private def note_extras(output_index : Int64, item_id : String) : Nil
          @extras_slots << output_index
          @extras_items << item_id unless item_id.empty?
        end

        # Attach a message item's content-part extras, such as its citation
        # annotations, to the text part its deltas built, in content-part
        # order. Nothing attaches when a snapshot already did or no delta built
        # a part for the item.
        private def attach_message_extras(
          output_index : Int64,
          message : OutputMessage,
          writer : ResponsesWriter,
        ) : Nil
          return if @extras_slots.includes?(output_index) || @extras_items.includes?(message.id)

          part = @texts[message.id]?
          return unless part

          extras = message.content.reduce(nil.as(JSON::Any?)) do |merged, content|
            params = content.to_completion_content.text.try(&.additional_params)
            next merged unless params

            # Each content part's extras are the parts' to keep: an annotation
            # list is concatenated, not replaced, so a message whose snapshot
            # states two cited parts keeps both (a shallow merge kept the last).
            merge_content_extras(merged, params)
          end
          write_text_params(part, extras, writer) if extras
          note_extras(output_index, message.id)
        end

        # Publish nonempty terminal message content when no delta delivered it,
        # and otherwise only the extras no `output_item.done` attached.
        private def merge_terminal_body_text(
          response : CompletionResponsePayload,
          writer : ResponsesWriter,
        ) : Nil
          # The item's position in `output[]` IS the `output_index` its stream
          # events carried, which is how a restatement is matched to the deltas
          # that already delivered it.
          response.output.each_with_index do |item, index|
            message = item.message
            next unless message

            output_index = index.to_i64
            note_message_item(output_index, message, Statement::Terminal)
            next if message.content.empty?

            if delta_delivered_text?(output_index, message.id) ||
               delivered_at_stream_slot?(message)
              attach_message_extras(output_index, message, writer)
            else
              publish_message_text(output_index, message, writer)
            end
          end
        end

        # Write one output item's `done` event into the reply.
        private def push_output_item_done(
          item : Output,
          output_index : Int64,
          writer : ResponsesWriter,
        ) : Nil
          case item.kind
          when .function_call?
            push_function_call_done(require_function_call(item), output_index, writer)
          when .reasoning?
            push_reasoning_done(require_reasoning(item), output_index, writer)
          when .message?
            message = require_message(item)
            note_message_item(output_index, message, Statement::Done)
            attach_message_extras(output_index, message, writer)
            writer.message_id(message.id) unless message.id.empty?
          when .unknown?, .compaction?
            # An unmodeled item (a hosted-tool result) or an opaque compaction
            # item reaches the consumer verbatim, as the non-streaming decode
            # preserves it on the response output.
            writer.unknown(Crig::Streaming::UnknownPayload.new(item.to_json_value))
          end
        end

        private def push_function_call_done(
          function_call : OutputFunctionCall,
          output_index : Int64,
          writer : ResponsesWriter,
        ) : Nil
          index = output_index.to_i
          streamed = writer.pending_has_arguments(index)
          # The done item restates the call: its name and ids win.
          writer.call_fragment(index, call_identity(function_call))
          if arguments = parse_arguments(function_call.arguments)
            # Parsed restatements win.
            writer.announce_pending(index, arguments)
          elsif !streamed
            # A raw restatement is buffered only when no fragment preceded it,
            # so its bytes are not stated twice.
            writer.call_fragment(
              index,
              Crig::Operation::CallFragment.new(arguments: arguments_text(function_call.arguments)),
            )
          end
          # The done item completes the call.
          writer.close_pending(index, Crig::Operation::IfMalformed::Drop)
        end

        private def push_reasoning_done(
          reasoning : OutputReasoning,
          output_index : Int64,
          writer : ResponsesWriter,
        ) : Nil
          provider_id = reasoning.id.empty? ? nil : reasoning.id
          part = @reasoning.delete(output_index)
          restated = reasoning_from_done_item(provider_id, reasoning)
          if part
            # The restatement supersedes the part's fragments.
            writer.end_reasoning(
              part,
              Crig::Operation::Seal.new(id: provider_id, restated: restated),
            )
          elsif restated
            writer.reasoning_block(restated)
          elsif id = provider_id
            # A contentless identified item is still replay state.
            writer.reasoning_block(
              Crig::Completion::Reasoning.new([] of Crig::Completion::ReasoningContent, id),
            )
          end
        end

        # The call a function-call item names. Without a `call_id` the item's
        # own id cannot become a fabricated tool-result correlator, so the wire
        # states none and rig issues one.
        private def call_identity(function_call : OutputFunctionCall) : Crig::Operation::CallFragment
          call_id = function_call.call_id
          Crig::Operation::CallFragment.new(
            id: call_id.empty? ? nil : call_id,
            item_id: call_id.empty? ? nil : function_call.id,
            name: function_call.name,
          )
        end

        # A reasoning item's whole restatement: its summaries, visible text, the
        # signature on the last text block, then the encrypted payload. `nil`
        # when it carries nothing to replay.
        private def reasoning_from_done_item(
          provider_id : String?,
          reasoning : OutputReasoning,
        ) : Crig::Completion::Reasoning?
          blocks = OpenAI.reasoning_content_blocks(
            reasoning.summary.map(&.text),
            reasoning.content.map(&.text),
            reasoning.encrypted_content,
            reasoning.signature,
          )
          return if blocks.empty?

          Crig::Completion::Reasoning.new(blocks, provider_id)
        end

        # The argument object an item's restatement states, `nil` when its
        # bytes do not parse as JSON.
        private def parse_arguments(arguments : JSON::Any) : JSON::Any?
          if text = arguments.as_s?
            JSON.parse(text)
          else
            arguments
          end
        rescue JSON::ParseException
          nil
        end

        # The item's argument bytes, as the wire states them.
        private def arguments_text(arguments : JSON::Any) : String
          arguments.as_s? || arguments.to_json
        end

        # Record a terminal event's facts: the text no delta delivered, the
        # extras no item snapshot attached, how the turn ended, which model
        # answered, and which assistant message carried the output.
        private def record_terminal(
          response : CompletionResponsePayload,
          writer : ResponsesWriter,
        ) : Nil
          @document = response.to_json_value
          # The terminal restates the whole turn, so the message text no delta
          # delivered is published here.
          merge_terminal_body_text(response, writer)
          if message_id = response.output.compact_map(&.message_id).first?
            @message_id = message_id
          end
          @response_id = response.id unless response.id.empty?
          @response_model = response.model unless response.model.empty?
          @status = response.status
          if incomplete_details = response.incomplete_details
            @incomplete_details = incomplete_details
          end
          if usage = response.usage
            @usage = usage
          end
        end

        # The provider ended the turn: close the calls whose done event never
        # came (their incomplete arguments drop), then end the reply.
        private def finish_reply(writer : ResponsesWriter) : Crig::Wire::Flow
          writer.pending_calls.each do |index|
            writer.close_pending(index, Crig::Operation::IfMalformed::Drop)
          end
          attach_message_items(writer)
          if document = @document
            writer.raw(document)
          end
          reason = @status.try { |status| OpenAI.finish_reason_for(status, @incomplete_details) }
          # A gateway's reasoning belongs to the upstream model that produced
          # it.
          if @upstream_reasoning_issuer && (model = @response_model)
            writer.issued_by(
              Crig::Completion::Issuer.new(
                Crig::Providers::OpenAI::Wire.upstream_reasoning_issuer(@provider, model),
              ),
            )
          end
          writer.end(
            Crig::Operation::Finish.new(
              usage: @usage.try(&.to_crig_usage) || Crig::Completion::Usage.new,
              reason: reason,
              message_id: @message_id,
              response_id: @response_id,
              model: @response_model,
            ),
          )
        end

        # Replay a whole body as the items the stream sends, then end with the
        # terminal the body itself is. A compatible backend's top-level
        # reasoning string has no stream event, so the body is the only place it
        # is stated; structured reasoning items supersede it.
        private def replay_whole_response(
          response : CompletionResponsePayload,
          writer : ResponsesWriter,
        ) : Crig::Wire::Flow
          structured_reasoning = response.output.any?(&.kind.reasoning?)
          unless structured_reasoning
            if reasoning = response.provider_reasoning
              unless reasoning.empty?
                writer.reasoning_block(Crig::Completion::Reasoning.new(reasoning))
              end
            end
          end

          response.output.each_with_index do |item, index|
            output_index = index.to_i64
            if message = item.message
              publish_message_text(output_index, message, writer)
            end
            # Immediate publication keeps the output's order.
            push_output_item_done(item, output_index, writer)
          end
          record_terminal(response, writer)
          finish_reply(writer)
        end

        private def require_function_call(item : Output) : OutputFunctionCall
          item.function_call || raise Crig::ProviderError.response("Missing OpenAI function call output")
        end

        private def require_reasoning(item : Output) : OutputReasoning
          item.reasoning || raise Crig::ProviderError.response("Missing OpenAI reasoning output")
        end

        private def require_message(item : Output) : OutputMessage
          item.message || raise Crig::ProviderError.response("Missing OpenAI message output")
        end
      end
    end
  end
end
