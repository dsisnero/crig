module Crig
  module Providers
    module OpenAI
      # The frame types rig decodes: the reply's lifecycle events and the item
      # events the decoder assembles the turn from. An invented type is skipped
      # for forward compatibility (upstream `ResponsesEvent`).
      KNOWN_FRAME_TYPES = Set{
        "response.created",
        "response.in_progress",
        "response.completed",
        "response.failed",
        "response.incomplete",
        "response.output_item.added",
        "response.output_item.done",
        "response.content_part.added",
        "response.content_part.done",
        "response.output_text.delta",
        "response.output_text.done",
        "response.refusal.delta",
        "response.refusal.done",
        "response.function_call_arguments.delta",
        "response.function_call_arguments.done",
        "response.reasoning_summary_part.added",
        "response.reasoning_summary_part.done",
        "response.reasoning_summary_text.delta",
        "response.reasoning_summary_text.done",
      }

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

      # One content part a chunk announces (upstream `ContentPartChunkPart`): the
      # two tags rig models, and any other tag preserved verbatim, so an
      # unmodeled part is a no-op rather than a failed reply.
      struct ContentPartChunkPart
        enum Kind
          OutputText
          SummaryText
          Unknown
        end

        getter kind : Kind
        getter text : String?
        getter unknown : JSON::Any?

        def initialize(@kind : Kind, @text : String? = nil, @unknown : JSON::Any? = nil)
        end

        def self.from_json_value(value : JSON::Any) : self
          # A non-string `type` is a data-level defect of the tagged shape, never
          # a skippable unknown part.
          type = value["type"]?.try(&.as_s?)
          unless type
            raise Crig::Completion::CompletionError.json_error(
              Exception.new("OpenAI content part chunk without a string `type`"))
          end

          case type
          when "output_text"
            new(Kind::OutputText, text_of(value, type))
          when "summary_text"
            new(Kind::SummaryText, text_of(value, type))
          else
            new(Kind::Unknown, unknown: value)
          end
        end

        # A known tag states its text: anything else is the part's defect, not
        # an unmodeled shape.
        private def self.text_of(value : JSON::Any, type : String) : String
          text = value["text"]?.try(&.as_s?)
          return text if text

          raise Crig::Completion::CompletionError.json_error(
            Exception.new("OpenAI #{type} content part chunk without a string `text`"))
        end

        def to_json_value : JSON::Any
          case @kind
          in .output_text?
            JSON.parse({"type" => "output_text", "text" => @text}.to_json)
          in .summary_text?
            JSON.parse({"type" => "summary_text", "text" => @text}.to_json)
          in .unknown?
            @unknown || JSON.parse("{}")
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
        # The terminal `response.completed` payload the reply folded, when one
        # arrived: a gateway that always streams states its reply document
        # there, so a unary call over the stream captures it as the turn's raw.
        @[JSON::Field(ignore: true)]
        getter terminal : CompletionResponsePayload?

        def initialize(@usage : ResponsesUsage, @terminal : CompletionResponsePayload? = nil)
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
        # A function call's argument frames name no content index: the field
        # belongs to content parts and is optional (upstream `Option<u64>`).
        @[JSON::Field(key: "content_index")]
        getter content_index : Int64?
        @[JSON::Field(key: "sequence_number")]
        getter sequence_number : Int64
        getter delta : String

        def initialize(@item_id : String, @sequence_number : Int64, @delta : String, @content_index : Int64? = nil)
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

        @[JSON::Field(key: "item_id")]
        getter item_id : String
        # Optional for the same reason as the fragment chunk above.
        @[JSON::Field(key: "content_index")]
        getter content_index : Int64?
        @[JSON::Field(key: "sequence_number")]
        getter sequence_number : Int64
        getter arguments : JSON::Any

        def initialize(@item_id : String, @sequence_number : Int64, @arguments : JSON::Any, @content_index : Int64? = nil)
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

      # The envelope fields a codex replay frame may omit (upstream
      # `repair_envelope_less_frame`).
      ENVELOPE_FIELDS = ["sequence_number", "output_index", "content_index", "summary_index"]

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
        def parse_streaming_choices(
          text : String,
          repair_envelopes : Bool = false,
        ) : Array(Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse))
          raw_choices = [] of Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse)
          final_usage = ResponsesUsage.new
          tool_calls = [] of Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse)
          tool_call_internal_ids = {} of String => String
          # The reply's message items in first-statement order, with the phase,
          # content extras (annotations) and output slot each one stated, the
          # text parts their deltas opened, and the part open now.
          message_items = [] of String
          message_item_phases = {} of String => String
          message_item_slots = {} of String => Int64
          message_item_fields = {} of String => JSON::Any
          # The text parts opened so far (by part id), the part open now, and
          # the item each part belongs to when the two name different ids.
          started_parts = Set(String).new
          current_text_part : String? = nil
          part_of_item = {} of String => String
          snapshot_publications = [] of OutputMessage

          # A terminal `response.completed` payload, once one arrived.
          terminal : CompletionResponsePayload? = nil
          # Text that arrived without a nameable item: nothing on the wire says
          # which item a terminal restatement belongs to, so the terminal must
          # not state that text a second time.
          unattributed_text_delta = false

          text.each_line do |line|
            next unless line.starts_with?("data:")
            data = line.lchop("data:").strip
            next if data.empty?

            # A payload that is not a JSON frame (a `[DONE]` sentinel, a
            # keepalive) states nothing.
            payload = begin
              JSON.parse(data)
            rescue JSON::ParseException
              next
            end
            next unless payload["type"]?

            # A reply the provider failed mid-stream is its own response, not
            # an unknown frame: the payload it stated is preserved (upstream
            # `ResponsesEvent`).
            if failure_frame?(data)
              raise Crig::Completion::CompletionError.from_provider_body(data)
            end
            # An invented frame type is skipped for forward compatibility, so
            # its shape cannot turn it into a corrupt one.
            next unless KNOWN_FRAME_TYPES.includes?(payload["type"].as_s)
            # The codex gateway's replay frames may omit their envelope
            # bookkeeping, which no other endpoint does: repair them only where
            # the contract says so (upstream `with_envelope_repair`).
            data = repair_envelope(data) if repair_envelopes
            # A frame rig knows but cannot decode is corrupt, and ends the reply
            # rather than truncating it silently.
            parsed_chunk = begin
              parse_streaming_chunk(data)
            rescue error : Exception
              raise Crig::Completion::CompletionError.json_error(error)
            end

            case parsed_chunk
            when StreamingResponseChunk
              response_chunk = parsed_chunk.chunk
              if response_chunk.kind.response_completed?
                terminal = response_chunk.response
                if usage = response_chunk.response.usage
                  final_usage = usage
                end
                response_chunk.response.output.each_with_index do |output, index|
                  message = output.message
                  next unless message
                  note_message_item(message, index.to_i64, message_items, message_item_phases, message_item_slots)
                  note_message_fields(message, message_item_fields)
                  # A message no delta built (a gateway that states its answer
                  # only in a snapshot) publishes its text here, once, rather
                  # than being dropped (upstream #2636).
                  if !message.id.empty? && !message.content.empty? &&
                     !unattributed_text_delta &&
                     !started_parts.includes?(part_of_item[message.id]? || message.id) &&
                     !snapshot_publications.any? { |queued| queued.id == message.id }
                    snapshot_publications << message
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
                  note_message_item(added, parsed_chunk.chunk.output_index, message_items, message_item_phases, message_item_slots)
                  note_message_fields(added, message_item_fields)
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
                  note_message_item(message, parsed_chunk.chunk.output_index, message_items, message_item_phases, message_item_slots)
                  note_message_fields(message, message_item_fields)
                  # The item's text part ends with it, so each message item
                  # keeps its own part (upstream `attach_message_items`).
                  part_id = part_of_item[message.id]? || message.id
                  if part_id == current_text_part
                    raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).text_end(part_of(part_id))
                    current_text_part = nil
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
                delta = item_data.chunk
                delta_id = parsed_chunk.chunk.item_id
                slot = parsed_chunk.chunk.output_index
                owner = item_at_slot(slot, message_item_slots)
                part_id = delta_id.presence || owner
                if part_id && part_id != current_text_part
                  # A part is its item's: the deltas build one text part per
                  # message item, even when they name another id than the item.
                  raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).text_start(part_of(part_id))
                  started_parts << part_id
                  current_text_part = part_id
                end
                unattributed_text_delta = true if part_id.nil?
                if owner && part_id && owner != part_id
                  # The item's events name another id; the slot ties them.
                  part_of_item[owner] = part_id
                end
                raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).message(delta.delta)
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

          # Snapshot-only messages publish their text as their own parts, so a
          # reply that states its answer only at the end still lands it.
          snapshot_publications.each do |message|
            part = part_of(message.id)
            raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).text_start(part)
            message.content.each do |content|
              raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).message(content.text)
            end
            raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).text_end(part)
            started_parts << message.id
            raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).message_id(message.id)
          end

          # Every message item's extras land once, at the end, on the text part
          # its deltas built (upstream `attach_message_items`): a part is its
          # item's by id or output slot, and a reply with several items records
          # each part's own id so replay can send it back as itself.
          several = message_items.size > 1
          message_items.each do |item_id|
            part_id = part_of_item[item_id]? || item_id
            next unless started_parts.includes?(part_id)
            extras = message_item_extras(
              item_id,
              message_item_fields[item_id]?,
              message_item_phases[item_id]?,
              several,
            )
            next unless extras
            raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).text_additional_params(extras, part_of(part_id))
          end
          raw_choices.concat(tool_calls)
          raw_choices << Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).final_response(
            ResponsesStreamingCompletionResponse.new(final_usage, terminal)
          )
          raw_choices
        end

        # ameba:enable Metrics/CyclomaticComplexity

        # Whether a frame states the provider's failure rather than more of the
        # turn: a bare `error` event, or a `response.failed` chunk carrying the
        # provider's own reason.
        private def failure_frame?(data : String) : Bool
          case JSON.parse(data)["type"]?.try(&.as_s?)
          when "error", "response.failed" then true
          else                                 false
          end
        rescue JSON::ParseException
          false
        end

        # Fill the envelope fields a frame may omit with the only value that
        # states nothing: zero (upstream `repair_envelope_less_frame`).
        private def repair_envelope(data : String) : String
          value = JSON.parse(data)
          object = value.as_h? || return data
          ENVELOPE_FIELDS.each do |field|
            object[field] = JSON::Any.new(0_i64) unless object.has_key?(field)
          end
          object.to_json
        end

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

        # The text part a message item's deltas build: the item's own id, so a
        # part can be named after the reply has been read.
        private def part_of(item_id : String) : StreamPartId
          StreamPartId.wire(item_id)
        end

        # Record a message item's identity, `phase` (from whichever statement
        # last stated it; an empty or absent phase erases nothing) and the
        # output slot its own events named, in first-statement order.
        private def note_message_item(
          message : OutputMessage,
          output_index : Int64,
          items : Array(String),
          phases : Hash(String, String),
          slots : Hash(String, Int64),
        ) : Nil
          return if message.id.empty?
          items << message.id unless items.includes?(message.id)
          slots[message.id] = output_index unless slots.has_key?(message.id)
          if phase = message.phase.presence
            phases[message.id] = phase
          end
        end

        # Record the extras a message item's content carries (its citation
        # annotations), merged across its content parts so an item's several
        # parts concatenate in content-part order. The first statement that
        # carries any wins, and empty values are dropped as the unary path
        # drops them, so empty annotations never change the text.
        private def note_message_fields(message : OutputMessage, fields_by_item : Hash(String, JSON::Any)) : Nil
          return if message.id.empty?
          return if fields_by_item.has_key?(message.id)

          merged = JSON.parse("{}")
          message.content.each do |content|
            extras = content.extras
            next unless extras
            fields = extras.as_h?
            next unless fields
            pruned = fields.reject { |_, value| empty_extra_value?(value) }
            next if pruned.empty?
            Crig::JSONUtils.merge_text_additional_params(merged, JSON.parse(pruned.to_json))
          end
          fields_by_item[message.id] = merged unless merged.as_h?.try(&.empty?)
        end

        private def empty_extra_value?(value : JSON::Any) : Bool
          return true if value.raw.nil?
          return true if value.as_a?.try(&.empty?)
          value.as_h?.try(&.empty?) == true
        end

        # The message item whose output slot a text delta streams in, if any
        # (a gateway may name a message's deltas with ids its item events do
        # not use, and the slot still ties them).
        private def item_at_slot(output_index : Int64, slots : Hash(String, Int64)) : String?
          slots.each do |item_id, slot|
            return item_id if slot == output_index
          end
          nil
        end

        # The extras to attach to a message item's text part at the end of the
        # reply: its `phase`, the annotations it carried, and — when the reply
        # carries several message items — its own id, so a replay can send each
        # item back as itself (upstream `attach_message_items`).
        private def message_item_extras(
          item_id : String,
          fields : JSON::Any?,
          phase : String?,
          several : Bool,
        ) : JSON::Any?
          inner = {} of String => JSON::Any
          if phase
            inner["phase"] = JSON::Any.new(phase)
          end
          if several
            inner["message_id"] = JSON::Any.new(item_id)
          end
          fields.try(&.as_h?).try &.each { |key, value| inner[key] = value }
          return if inner.empty?

          JSON.parse({OPENAI_RESPONSES_EXTRAS_KEY => inner}.to_json)
        end
      end
    end
  end
end
