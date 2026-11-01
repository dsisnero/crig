module Crig
  module Providers
    module OpenAI
      module ResponseChunkKindConverter
        def self.from_json(pull : JSON::PullParser) : ResponseChunkKind
          ResponseChunkKind.from_wire(pull.read_string)
        end

        def self.to_json(value : ResponseChunkKind, json : JSON::Builder)
          json.string(value.to_wire)
        end
      end

      enum ResponseChunkKind
        ResponseCreated
        ResponseInProgress
        ResponseCompleted
        ResponseFailed
        ResponseIncomplete

        def self.from_wire(value : String) : self
          case value
          when "response.created"
            ResponseCreated
          when "response.in_progress"
            ResponseInProgress
          when "response.completed"
            ResponseCompleted
          when "response.failed"
            ResponseFailed
          when "response.incomplete"
            ResponseIncomplete
          else
            raise ArgumentError.new("Unknown OpenAI Responses chunk kind: #{value}")
          end
        end

        def to_wire : String
          case self
          in .response_created?
            "response.created"
          in .response_in_progress?
            "response.in_progress"
          in .response_completed?
            "response.completed"
          in .response_failed?
            "response.failed"
          in .response_incomplete?
            "response.incomplete"
          end
        end
      end

      struct ContentPartChunkPart
        enum Kind
          OutputText
          SummaryText
        end

        getter kind : Kind
        getter text : String

        def initialize(@kind : Kind, @text : String)
        end

        def self.from_json_value(value : JSON::Any) : self
          case value["type"].as_s
          when "output_text"
            new(Kind::OutputText, value["text"].as_s)
          when "summary_text"
            new(Kind::SummaryText, value["text"].as_s)
          else
            raise Crig::Completion::CompletionError.new("Unsupported OpenAI content part chunk type: #{value["type"].as_s}")
          end
        end
      end

      struct SummaryPartChunkPart
        enum Kind
          SummaryText
        end

        getter kind : Kind
        getter text : String

        def initialize(@kind : Kind, @text : String)
        end

        def self.from_json_value(value : JSON::Any) : self
          case value["type"].as_s
          when "summary_text"
            new(Kind::SummaryText, value["text"].as_s)
          else
            raise Crig::Completion::CompletionError.new("Unsupported OpenAI summary part chunk type: #{value["type"].as_s}")
          end
        end
      end

      struct ResponsesStreamingCompletionResponse
        include JSON::Serializable

        getter usage : ResponsesUsage

        def initialize(@usage : ResponsesUsage)
        end
      end

      struct ResponseChunk
        include JSON::Serializable

        @[JSON::Field(key: "type", converter: Crig::Providers::OpenAI::ResponseChunkKindConverter)]
        getter kind : ResponseChunkKind
        getter response : CompletionResponsePayload
        @[JSON::Field(key: "sequence_number")]
        getter sequence_number : Int64

        def initialize(@kind : ResponseChunkKind, @response : CompletionResponsePayload, @sequence_number : Int64)
        end
      end

      struct StreamingItemDoneOutput
        include JSON::Serializable

        @[JSON::Field(key: "sequence_number")]
        getter sequence_number : Int64
        @[JSON::Field(converter: Crig::Providers::OpenAI::OutputConverter)]
        getter item : Output

        def initialize(@sequence_number : Int64, @item : Output)
        end
      end

      struct ContentPartChunk
        @[JSON::Field(key: "content_index")]
        getter content_index : Int64
        @[JSON::Field(key: "sequence_number")]
        getter sequence_number : Int64
        getter part : ContentPartChunkPart

        def initialize(@content_index : Int64, @sequence_number : Int64, @part : ContentPartChunkPart)
        end

        def self.from_json_value(value : JSON::Any) : self
          new(
            value["content_index"].as_i64,
            value["sequence_number"].as_i64,
            ContentPartChunkPart.from_json_value(value["part"]),
          )
        end

        def self.from_json(text : String) : self
          from_json_value(JSON.parse(text))
        end
      end

      struct DeltaTextChunk
        include JSON::Serializable

        @[JSON::Field(key: "content_index")]
        getter content_index : Int64
        @[JSON::Field(key: "sequence_number")]
        getter sequence_number : Int64
        getter delta : String

        def initialize(@content_index : Int64, @sequence_number : Int64, @delta : String)
        end
      end

      struct DeltaTextChunkWithItemId
        include JSON::Serializable

        @[JSON::Field(key: "item_id")]
        getter item_id : String
        @[JSON::Field(key: "content_index")]
        getter content_index : Int64
        @[JSON::Field(key: "sequence_number")]
        getter sequence_number : Int64
        getter delta : String

        def initialize(@item_id : String, @content_index : Int64, @sequence_number : Int64, @delta : String)
        end
      end

      struct OutputTextChunk
        include JSON::Serializable

        @[JSON::Field(key: "content_index")]
        getter content_index : Int64
        @[JSON::Field(key: "sequence_number")]
        getter sequence_number : Int64
        getter text : String

        def initialize(@content_index : Int64, @sequence_number : Int64, @text : String)
        end
      end

      struct RefusalTextChunk
        include JSON::Serializable

        @[JSON::Field(key: "content_index")]
        getter content_index : Int64
        @[JSON::Field(key: "sequence_number")]
        getter sequence_number : Int64
        getter refusal : String

        def initialize(@content_index : Int64, @sequence_number : Int64, @refusal : String)
        end
      end

      struct ArgsTextChunk
        include JSON::Serializable

        @[JSON::Field(key: "content_index")]
        getter content_index : Int64
        @[JSON::Field(key: "sequence_number")]
        getter sequence_number : Int64
        getter arguments : JSON::Any

        def initialize(@content_index : Int64, @sequence_number : Int64, @arguments : JSON::Any)
        end
      end

      struct SummaryPartChunk
        @[JSON::Field(key: "summary_index")]
        getter summary_index : Int64
        @[JSON::Field(key: "sequence_number")]
        getter sequence_number : Int64
        getter part : SummaryPartChunkPart

        def initialize(@summary_index : Int64, @sequence_number : Int64, @part : SummaryPartChunkPart)
        end

        def self.from_json_value(value : JSON::Any) : self
          new(
            value["summary_index"].as_i64,
            value["sequence_number"].as_i64,
            SummaryPartChunkPart.from_json_value(value["part"]),
          )
        end

        def self.from_json(text : String) : self
          from_json_value(JSON.parse(text))
        end
      end

      struct SummaryTextChunk
        include JSON::Serializable

        @[JSON::Field(key: "summary_index")]
        getter summary_index : Int64
        @[JSON::Field(key: "sequence_number")]
        getter sequence_number : Int64
        getter delta : String

        def initialize(@summary_index : Int64, @sequence_number : Int64, @delta : String)
        end
      end

      struct OutputItemAdded
        getter message : StreamingItemDoneOutput

        def initialize(@message : StreamingItemDoneOutput)
        end
      end

      struct OutputItemDone
        getter message : StreamingItemDoneOutput

        def initialize(@message : StreamingItemDoneOutput)
        end
      end

      struct ContentPartAdded
        getter chunk : ContentPartChunk

        def initialize(@chunk : ContentPartChunk)
        end
      end

      struct ContentPartDone
        getter chunk : ContentPartChunk

        def initialize(@chunk : ContentPartChunk)
        end
      end

      struct OutputTextDelta
        getter chunk : DeltaTextChunk

        def initialize(@chunk : DeltaTextChunk)
        end
      end

      struct OutputTextDone
        getter chunk : OutputTextChunk

        def initialize(@chunk : OutputTextChunk)
        end
      end

      struct RefusalDelta
        getter chunk : DeltaTextChunk

        def initialize(@chunk : DeltaTextChunk)
        end
      end

      struct RefusalDone
        getter chunk : RefusalTextChunk

        def initialize(@chunk : RefusalTextChunk)
        end
      end

      struct FunctionCallArgsDelta
        getter chunk : DeltaTextChunkWithItemId

        def initialize(@chunk : DeltaTextChunkWithItemId)
        end
      end

      struct FunctionCallArgsDone
        getter chunk : ArgsTextChunk

        def initialize(@chunk : ArgsTextChunk)
        end
      end

      struct ReasoningSummaryPartAdded
        getter chunk : SummaryPartChunk

        def initialize(@chunk : SummaryPartChunk)
        end
      end

      struct ReasoningSummaryPartDone
        getter chunk : SummaryPartChunk

        def initialize(@chunk : SummaryPartChunk)
        end
      end

      struct ReasoningSummaryTextDelta
        getter chunk : SummaryTextChunk

        def initialize(@chunk : SummaryTextChunk)
        end
      end

      struct ReasoningSummaryTextDone
        getter chunk : SummaryTextChunk

        def initialize(@chunk : SummaryTextChunk)
        end
      end

      alias ItemChunkKind = OutputItemAdded |
                            OutputItemDone |
                            ContentPartAdded |
                            ContentPartDone |
                            OutputTextDelta |
                            OutputTextDone |
                            RefusalDelta |
                            RefusalDone |
                            FunctionCallArgsDelta |
                            FunctionCallArgsDone |
                            ReasoningSummaryPartAdded |
                            ReasoningSummaryPartDone |
                            ReasoningSummaryTextDelta |
                            ReasoningSummaryTextDone

      struct ItemChunk
        getter item_id : String?
        getter output_index : Int64
        getter data : ItemChunkKind

        def initialize(@item_id : String?, @output_index : Int64, @data : ItemChunkKind)
        end

        def self.from_json_value(value : JSON::Any) : self
          item_id = value["item_id"]?.try(&.as_s?)
          output_index = value["output_index"].as_i64
          data = parse_data(value)
          new(item_id, output_index, data)
        end

        def self.from_json(text : String) : self
          from_json_value(JSON.parse(text))
        end

        # ameba:disable Metrics/CyclomaticComplexity
        private def self.parse_data(value : JSON::Any) : ItemChunkKind
          case value["type"].as_s
          when "response.output_item.added"
            OutputItemAdded.new(StreamingItemDoneOutput.from_json(value.to_json))
          when "response.output_item.done"
            OutputItemDone.new(StreamingItemDoneOutput.from_json(value.to_json))
          when "response.content_part.added"
            ContentPartAdded.new(ContentPartChunk.from_json_value(value))
          when "response.content_part.done"
            ContentPartDone.new(ContentPartChunk.from_json_value(value))
          when "response.output_text.delta"
            OutputTextDelta.new(DeltaTextChunk.from_json(value.to_json))
          when "response.output_text.done"
            OutputTextDone.new(OutputTextChunk.from_json(value.to_json))
          when "response.refusal.delta"
            RefusalDelta.new(DeltaTextChunk.from_json(value.to_json))
          when "response.refusal.done"
            RefusalDone.new(RefusalTextChunk.from_json(value.to_json))
          when "response.function_call_arguments.delta"
            FunctionCallArgsDelta.new(DeltaTextChunkWithItemId.from_json(value.to_json))
          when "response.function_call_arguments.done"
            FunctionCallArgsDone.new(ArgsTextChunk.from_json(value.to_json))
          when "response.reasoning_summary_part.added"
            ReasoningSummaryPartAdded.new(SummaryPartChunk.from_json_value(value))
          when "response.reasoning_summary_part.done"
            ReasoningSummaryPartDone.new(SummaryPartChunk.from_json_value(value))
          when "response.reasoning_summary_text.delta"
            ReasoningSummaryTextDelta.new(SummaryTextChunk.from_json(value.to_json))
          when "response.reasoning_summary_text.done"
            ReasoningSummaryTextDone.new(SummaryTextChunk.from_json(value.to_json))
          else
            raise Crig::Completion::CompletionError.new("Unsupported OpenAI Responses item chunk type: #{value["type"].as_s}")
          end
        end
        # ameba:enable Metrics/CyclomaticComplexity
      end

      struct StreamingResponseChunk
        getter chunk : ResponseChunk

        def initialize(@chunk : ResponseChunk)
        end
      end

      struct StreamingDeltaChunk
        getter chunk : ItemChunk

        def initialize(@chunk : ItemChunk)
        end
      end

      alias StreamingCompletionChunk = StreamingResponseChunk | StreamingDeltaChunk

      struct ResponsesCompletionModel
        def reasoning_choices_from_done_item(
          id : String,
          summary : Array(ReasoningSummary),
          encrypted_content : String?,
        ) : Array(Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse))
          choices = summary.map do |reasoning_summary|
            Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).reasoning(
              id,
              Crig::Completion::ReasoningContent.summary(reasoning_summary.text),
            )
          end

          if encrypted_content
            unless encrypted_content.empty?
              choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).reasoning(
                id,
                Crig::Completion::ReasoningContent.encrypted(encrypted_content),
              )
            end
          end

          choices
        end

        # ameba:disable Metrics/CyclomaticComplexity
        def parse_streaming_choices(text : String) : Array(Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse))
          raw_choices = [] of Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse)
          final_usage = ResponsesUsage.new
          tool_calls = [] of Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse)
          tool_call_internal_ids = {} of String => String
          streamed_text_items = Set(String).new
          # The output slots deltas built text in, so a message whose deltas
          # name another id than its item events still counts as streamed
          # (upstream ties a part to its item by id or by slot).
          streamed_text_slots = Set(Int64).new
          attached_extras_items = Set(String).new
          attached_extras_slots = Set(Int64).new
          pending_extras = [] of JSON::Any
          snapshot_publications = [] of Tuple(OutputMessage, String?)
          message_item_phases = {} of String => String
          message_item_slots = {} of String => Int64

          text.each_line do |line|
            next unless line.starts_with?("data:")
            data = line.lchop("data:").strip
            next if data.empty?

            parsed_chunk = parse_streaming_chunk(data)

            case parsed_chunk
            when StreamingResponseChunk
              response_chunk = parsed_chunk.chunk
              if response_chunk.kind.response_completed?
                if usage = response_chunk.response.usage
                  final_usage = usage
                end
                response_chunk.response.output.each_with_index do |output, index|
                  message = output.message
                  next unless message
                  record_message_phase(message, message_item_phases)
                  # The slot the item's own events named, when they named one:
                  # the terminal's array position is only a fallback.
                  slot = message_item_slots[message.id]? || index.to_i64
                  phase = message.phase.presence || message_item_phases[message.id]?
                  # A message no delta built (a gateway that states its answer
                  # only in a snapshot) publishes its text and extras here,
                  # once, rather than being dropped (upstream #2636).
                  if !message.id.empty? && !message.content.empty? &&
                     !streamed_text_items.includes?(message.id) &&
                     !streamed_text_slots.includes?(slot) &&
                     !attached_extras_items.includes?(message.id)
                    snapshot_publications << {message, phase}
                  else
                    extras = attachable_message_extras(
                      message,
                      slot,
                      phase,
                      streamed_text_items,
                      streamed_text_slots,
                      attached_extras_items,
                      attached_extras_slots,
                    )
                    pending_extras << extras if extras
                  end
                end
              end
            when StreamingDeltaChunk
              case item_data = parsed_chunk.chunk.data
              when OutputItemAdded
                item = item_data.message.item
                case item.kind
                when .message?
                  added = require_message(item)
                  record_message_phase(added, message_item_phases)
                  record_message_slot(added, parsed_chunk.chunk.output_index, message_item_slots)
                when .function_call?
                  function_call = require_function_call(item)
                  internal_call_id = tool_call_internal_ids[function_call.id]? || Random::Secure.hex(8).tap { |value| tool_call_internal_ids[function_call.id] = value }
                  raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).tool_call_delta(
                    function_call.id,
                    internal_call_id,
                    Crig::ToolCallDeltaContent.name(function_call.name),
                  )
                end
              when OutputItemDone
                item = item_data.message.item
                case item.kind
                when .function_call?
                  function_call = require_function_call(item)
                  internal_call_id = tool_call_internal_ids[function_call.id]? || Random::Secure.hex(8).tap { |value| tool_call_internal_ids[function_call.id] = value }
                  tool_calls << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).tool_call(
                    Crig::RawStreamingToolCall.new(
                      function_call.id,
                      function_call.name,
                      function_call.arguments,
                      internal_call_id,
                      function_call.call_id,
                    )
                  )
                when .reasoning?
                  reasoning = require_reasoning(item)
                  raw_choices.concat(
                    reasoning_choices_from_done_item(
                      reasoning.id,
                      reasoning.summary,
                      reasoning.encrypted_content,
                    )
                  )
                when .message?
                  message = require_message(item)
                  record_message_phase(message, message_item_phases)
                  record_message_slot(message, parsed_chunk.chunk.output_index, message_item_slots)
                  if extras = attachable_message_extras(
                       message,
                       parsed_chunk.chunk.output_index,
                       message.phase.presence || message_item_phases[message.id]?,
                       streamed_text_items,
                       streamed_text_slots,
                       attached_extras_items,
                       attached_extras_slots,
                     )
                    raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).text_additional_params(extras)
                  end
                  raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).message_id(message.id)
                when .compaction?, .unknown?
                  # An unmodeled item (a hosted-tool result) or an opaque
                  # compaction item reaches the consumer verbatim, as the
                  # non-streaming decode preserves it on the response output
                  # (upstream #2532).
                  raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).unknown(item.to_json_value)
                end
              when OutputTextDelta
                if text_item_id = parsed_chunk.chunk.item_id
                  streamed_text_items << text_item_id
                end
                streamed_text_slots << parsed_chunk.chunk.output_index
                raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).message(item_data.chunk.delta)
              when RefusalDelta
                raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).message(item_data.chunk.delta)
              when ReasoningSummaryTextDelta
                raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).reasoning_delta(nil, item_data.chunk.delta)
              when FunctionCallArgsDelta
                delta = item_data.chunk
                internal_call_id = tool_call_internal_ids[delta.item_id]? || Random::Secure.hex(8).tap { |value| tool_call_internal_ids[delta.item_id] = value }
                raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).tool_call_delta(
                  delta.item_id,
                  internal_call_id,
                  Crig::ToolCallDeltaContent.delta(delta.delta),
                )
              else
                next
              end
            end
          rescue JSON::ParseException
            next
          end

          pending_extras.each do |extras|
            raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).text_additional_params(extras)
          end
          # Snapshot-only messages publish after the delta extras, so a
          # `text_additional_params` chunk attaches to the delta's text part
          # rather than to a snapshot text part minted after it.
          snapshot_publications.each do |(message, phase)|
            message.content.each do |content|
              raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).message(content.text)
              if extras = message_content_extras(content)
                raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).text_additional_params(extras)
              end
            end
            if phase
              raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).text_additional_params(
                JSON.parse({OPENAI_RESPONSES_EXTRAS_KEY => {"phase" => phase}}.to_json)
              )
            end
            raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).message_id(message.id)
          end
          raw_choices.concat(tool_calls)
          raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).final_response(
            ResponsesStreamingCompletionResponse.new(final_usage)
          )
          raw_choices
        end

        # ameba:enable Metrics/CyclomaticComplexity

        private def parse_streaming_chunk(data : String) : StreamingCompletionChunk
          value = JSON.parse(data)
          if value["response"]?
            StreamingResponseChunk.new(ResponseChunk.from_json(data))
          else
            StreamingDeltaChunk.new(ItemChunk.from_json_value(value))
          end
        end

        private def require_function_call(item : Output) : OutputFunctionCall
          item.function_call || raise Crig::Completion::CompletionError.new("Missing OpenAI function call output")
        end

        private def require_reasoning(item : Output) : OutputReasoning
          item.reasoning || raise Crig::Completion::CompletionError.new("Missing OpenAI reasoning output")
        end

        private def require_message(item : Output) : OutputMessage
          item.message || raise Crig::Completion::CompletionError.new("Missing OpenAI message output")
        end

        # A message item's `phase`, from whichever statement last stated it
        # (upstream #2639). An empty or absent phase erases nothing.
        private def record_message_phase(message : OutputMessage, phases : Hash(String, String)) : Nil
          return if message.id.empty?
          if phase = message.phase.presence
            phases[message.id] = phase
          end
        end

        # The output slot a message item's events named, so a terminal
        # restatement ties to the text its deltas built even when the two name
        # different ids (upstream `message_slots`).
        private def record_message_slot(message : OutputMessage, output_index : Int64, slots : Hash(String, Int64)) : Nil
          return if message.id.empty?
          slots[message.id] = output_index
        end

        # A message item's streamed extras, such as its citation annotations
        # and its `phase`, to attach to the text part its deltas built. Empty
        # extra values are dropped, as the unary path does, so empty
        # annotations never change the text. Records the item so no later
        # snapshot attaches it again.
        private def attachable_message_extras(
          message : OutputMessage,
          output_index : Int64,
          phase : String?,
          streamed_text_items : Set(String),
          streamed_text_slots : Set(Int64),
          attached_extras_items : Set(String),
          attached_extras_slots : Set(Int64),
        ) : JSON::Any?
          return if message.id.empty?
          return unless streamed_text_items.includes?(message.id) || streamed_text_slots.includes?(output_index)
          return if attached_extras_slots.includes?(output_index)
          return if attached_extras_items.includes?(message.id)

          extras = message_stream_extras(message, phase)
          return unless extras

          attached_extras_slots << output_index
          attached_extras_items << message.id
          extras
        end

        private def message_stream_extras(message : OutputMessage, phase : String?) : JSON::Any?
          inner = {} of String => JSON::Any
          if phase
            inner["phase"] = JSON::Any.new(phase)
          end
          message.content.each do |content|
            extras = content.extras
            next unless extras
            fields = extras.as_h?
            next unless fields

            fields.each do |key, value|
              next if value.raw.nil?
              next if value.as_a?.try(&.empty?)
              next if value.as_h?.try(&.empty?)
              inner[key] = value
            end
          end
          return if inner.empty?

          JSON.parse({OPENAI_RESPONSES_EXTRAS_KEY => inner}.to_json)
        end

        # One content part's own extras, wrapped for the text part it builds.
        # Extras of several parts merge onto the one text part their item
        # publishes, so annotation arrays concatenate in content-part order.
        private def message_content_extras(content : AssistantContent) : JSON::Any?
          return unless content.kind.output_text?
          extras = content.extras
          return unless extras

          JSON.parse({OPENAI_RESPONSES_EXTRAS_KEY => extras}.to_json)
        end
      end
    end
  end
end
