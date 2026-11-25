require "./frames"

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
        ResponseQueued
        ResponseInProgress
        ResponseCompleted
        ResponseFailed
        ResponseIncomplete

        def self.from_wire(value : String) : self
          case value
          when "response.created"
            ResponseCreated
          when "response.queued"
            ResponseQueued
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
          in .response_queued?
            "response.queued"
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
            raise Crig::ProviderError.json(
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

          raise Crig::ProviderError.json(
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
            raise Crig::ProviderError.response("Unsupported OpenAI summary part chunk type: #{value["type"].as_s}")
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

      # A summary text `.done` event: the summary the stream already delivered
      # in fragments, restated whole (upstream ignores the frame; this wire's
      # typed vocabulary still has to name its shape).
      struct SummaryTextDoneChunk
        include JSON::Serializable

        @[JSON::Field(key: "summary_index")]
        getter summary_index : Int64
        @[JSON::Field(key: "sequence_number")]
        getter sequence_number : Int64
        getter text : String

        def initialize(@summary_index : Int64, @sequence_number : Int64, @text : String)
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
        getter chunk : SummaryTextDoneChunk

        def initialize(@chunk : SummaryTextDoneChunk)
        end
      end

      # The item's visible reasoning text, streamed as fragments of its
      # reasoning part.
      struct ReasoningTextDelta
        getter chunk : DeltaTextChunkWithItemId

        def initialize(@chunk : DeltaTextChunkWithItemId)
        end
      end

      # The restatement of reasoning text the deltas already delivered.
      struct ReasoningTextDone
        getter chunk : OutputTextChunk

        def initialize(@chunk : OutputTextChunk)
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
                            ReasoningSummaryTextDone |
                            ReasoningTextDelta |
                            ReasoningTextDone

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
            ReasoningSummaryTextDone.new(SummaryTextDoneChunk.from_json(value.to_json))
          when "response.reasoning_text.delta"
            ReasoningTextDelta.new(DeltaTextChunkWithItemId.from_json(value.to_json))
          when "response.reasoning_text.done"
            ReasoningTextDone.new(OutputTextChunk.from_json(value.to_json))
          else
            raise Crig::ProviderError.response("Unsupported OpenAI Responses item chunk type: #{value["type"].as_s}")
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
        # A reasoning item's blocks, in the order upstream builds them: its
        # summaries, its visible text, the signature on the last text block, then
        # the encrypted payload.
        def reasoning_choices_from_done_item(
          reasoning : OutputReasoning,
        ) : Array(Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse))
          blocks = OpenAI.reasoning_content_blocks(
            reasoning.summary.map(&.text),
            reasoning.content.map(&.text),
            reasoning.encrypted_content,
            reasoning.signature,
          )
          return [] of Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse) if blocks.empty?

          [Crig::RawStreamingChoice(Crig::Providers::OpenAI::ResponsesStreamingCompletionResponse).reasoning(
            reasoning.id,
            blocks,
          )]
        end
      end
    end
  end
end
