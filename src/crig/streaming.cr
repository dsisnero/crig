require "json"
require "random/secure"
require "./streaming/delivered"

module Crig
  module Streaming
    # A tool call's argument JSON read as far as it goes, for display
    # (upstream `streaming::parse_partial_arguments`). The fragments one call
    # streamed, joined, are the JSON its end states; only those arguments are
    # validated and executed.
    def self.parse_partial_arguments(text : String) : JSON::Any
      Crig::JSONUtils.parse_partial_arguments(text)
    end
  end

  struct MockResponse
    include Crig::Completion::GetTokenUsage

    getter token_count : Int64

    def initialize(@token_count : Int64)
    end

    def token_usage : Crig::Completion::Usage?
      Crig::Completion::Usage.new(total_tokens: @token_count)
    end
  end

  struct PauseControl
    # ameba:disable Naming/QueryBoolMethods
    property paused : Bool

    # ameba:enable Naming/QueryBoolMethods

    def initialize(@paused : Bool = false)
    end

    def self.new : self
      allocate.tap(&.initialize)
    end

    def pause : Nil
      @paused = true
    end

    def resume : Nil
      @paused = false
    end

    # ameba:disable Naming/PredicateName
    def is_paused : Bool
      @paused
    end
    # ameba:enable Naming/PredicateName
  end

  struct ToolCallDeltaContent
    enum Kind
      Name
      Delta
    end

    getter kind : Kind
    getter value : String

    def initialize(@kind : Kind, @value : String)
    end

    def self.name(value : String) : self
      new(Kind::Name, value)
    end

    def self.delta(value : String) : self
      new(Kind::Delta, value)
    end
  end

  struct RawStreamingToolCall
    property id : String
    property internal_call_id : String
    property call_id : String?
    property name : String
    property arguments : JSON::Any
    getter signature : String?

    def initialize(
      @id : String,
      @name : String,
      @arguments : JSON::Any,
      @internal_call_id : String = Random::Secure.hex(8),
      @call_id : String? = nil,
      @signature : String? = nil,
    )
    end

    def self.empty : self
      new("", "", JSON.parse("null"))
    end

    def with_internal_call_id(internal_call_id : String) : self
      self.class.new(@id, @name, @arguments, internal_call_id, @call_id, @signature)
    end

    def with_call_id(call_id : String) : self
      self.class.new(@id, @name, @arguments, @internal_call_id, call_id, @signature)
    end

    def with_signature(signature : String?) : self
      self.class.new(@id, @name, @arguments, @internal_call_id, @call_id, signature)
    end

    def to_tool_call : Crig::Completion::ToolCall
      Crig::Completion::ToolCall.from_wire(
        @call_id.presence || @id,
        Crig::Completion::ToolFunction.new(@name, @arguments),
      )
    end
  end

  struct RawStreamingChoice(R)
    enum Kind
      Message
      ToolCall
      ToolCallDelta
      Reasoning
      ReasoningDelta
      FinalResponse
      TextStart
      TextEnd
      ToolInputEnd
      ReasoningStart
      ReasoningEnd
      Unknown
    end

    getter kind : Kind
    getter message : String?
    getter tool_call : RawStreamingToolCall?
    getter id : String?
    getter internal_call_id : String?
    getter content : ToolCallDeltaContent?
    getter reasoning : Crig::Completion::Reasoning?
    getter reasoning_id : String?
    getter reasoning_delta : String?
    getter final_response : R?
    getter part_id : StreamPartId?
    getter provider_id : WireId?
    getter tool_input_end : ToolInputEnd?
    getter unknown : JSON::Any?

    def initialize(
      @kind : Kind,
      @message : String? = nil,
      @tool_call : RawStreamingToolCall? = nil,
      @id : String? = nil,
      @internal_call_id : String? = nil,
      @content : ToolCallDeltaContent? = nil,
      @reasoning : Crig::Completion::Reasoning? = nil,
      @reasoning_id : String? = nil,
      @reasoning_delta : String? = nil,
      @final_response : R? = nil,
      @part_id : StreamPartId? = nil,
      @provider_id : WireId? = nil,
      @tool_input_end : ToolInputEnd? = nil,
      @unknown : JSON::Any? = nil,
    )
    end

    def self.message(message : String) : self
      new(Kind::Message, message: message)
    end

    def self.tool_call(tool_call : RawStreamingToolCall) : self
      new(Kind::ToolCall, tool_call: tool_call)
    end

    def self.tool_call_delta(id : String, internal_call_id : String, content : ToolCallDeltaContent) : self
      new(Kind::ToolCallDelta, id: id, internal_call_id: internal_call_id, content: content)
    end

    def self.tool_call_delta(id : StreamPartId, content : ToolCallDeltaContent) : self
      new(Kind::ToolCallDelta, part_id: id, content: content)
    end

    def self.reasoning(reasoning : Crig::Completion::Reasoning, id : String? = nil) : self
      new(Kind::Reasoning, reasoning_id: id, reasoning: reasoning)
    end

    def self.reasoning_delta(id : String?, reasoning : String) : self
      new(Kind::ReasoningDelta, reasoning_id: id, reasoning_delta: reasoning)
    end

    def self.final_response(response : R) : self
      new(Kind::FinalResponse, final_response: response)
    end

    def self.text_start(id : StreamPartId? = nil) : self
      new(Kind::TextStart, part_id: id)
    end

    def self.text_end(id : StreamPartId) : self
      new(Kind::TextEnd, part_id: id)
    end

    def self.tool_input_end(end_event : ToolInputEnd) : self
      new(Kind::ToolInputEnd, tool_input_end: end_event)
    end

    def self.reasoning_start(id : StreamPartId, provider_id : WireId? = nil) : self
      new(Kind::ReasoningStart, part_id: id, provider_id: provider_id)
    end

    def self.reasoning_end(id : StreamPartId) : self
      new(Kind::ReasoningEnd, part_id: id)
    end

    def self.unknown(payload : JSON::Any) : self
      new(Kind::Unknown, unknown: payload)
    end
  end

  struct StreamingResult(R)
    getter items : Array(RawStreamingChoice(R))

    def initialize(@items : Array(RawStreamingChoice(R)))
    end
  end

  struct StreamedAssistantContent(R)
    enum Kind
      Text
      ToolCall
      ToolCallDelta
      Reasoning
      ReasoningDelta
      Final
      Unknown
    end

    getter kind : Kind
    getter text : Crig::Completion::Text?
    getter tool_call : Crig::Completion::ToolCall?
    # The provider's correlator for a call still arriving as fragments. A delta
    # has no call yet, so it states this instead of a placeholder `ToolCall`
    # (upstream's `ToolCallDelta` carries no `ToolFunction` at all).
    getter tool_call_id : String?
    getter internal_call_id : String?
    getter content : ToolCallDeltaContent?
    getter reasoning : Crig::Completion::Reasoning?
    getter reasoning_id : String?
    getter reasoning_delta : String?
    getter final : R?
    getter unknown : JSON::Any?

    def initialize(
      @kind : Kind,
      @text : Crig::Completion::Text? = nil,
      @tool_call : Crig::Completion::ToolCall? = nil,
      @tool_call_id : String? = nil,
      @internal_call_id : String? = nil,
      @content : ToolCallDeltaContent? = nil,
      @reasoning : Crig::Completion::Reasoning? = nil,
      @reasoning_id : String? = nil,
      @reasoning_delta : String? = nil,
      @final : R? = nil,
      @unknown : JSON::Any? = nil,
    )
    end

    def self.text(text : String) : self
      new(Kind::Text, text: Crig::Completion::Text.new(text))
    end

    def self.tool_call(tool_call : Crig::Completion::ToolCall, internal_call_id : String) : self
      new(Kind::ToolCall, tool_call: tool_call, internal_call_id: internal_call_id)
    end

    def self.tool_call_delta(id : String, internal_call_id : String, content : ToolCallDeltaContent) : self
      new(Kind::ToolCallDelta, tool_call_id: id, internal_call_id: internal_call_id, content: content)
    end

    def self.reasoning(reasoning : Crig::Completion::Reasoning, id : String? = nil) : self
      new(Kind::Reasoning, reasoning: reasoning, reasoning_id: id)
    end

    def self.reasoning_delta(id : String?, reasoning : String) : self
      new(Kind::ReasoningDelta, reasoning: Crig::Completion::Reasoning.new(reasoning), reasoning_id: id, reasoning_delta: reasoning)
    end

    def self.final_response(response : R) : self
      new(Kind::Final, final: response)
    end

    def self.unknown(payload : JSON::Any) : self
      new(Kind::Unknown, unknown: payload)
    end

    # The call's id: a whole call's own, or a delta's correlator.
    def id : String?
      @tool_call.try(&.id.wire) || @tool_call_id
    end

    def message : String?
      @text.try(&.text)
    end

    # The item's wire form: its kind and the payload that kind states. The
    # typed `final` payload holds a raw response the pinned item does not carry,
    # so it has no wire form (documented divergence: the agent stream's items
    # migrate to the core `Item(StreamEvent)` vocabulary in Phase 8).
    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "kind", kind_wire
        case @kind
        in .text?
          json.field "text" do
            json.object { (@text || raise "text item is missing its text").write_fields(json) }
          end
        in .tool_call?
          json.field "toolCall" do
            json.object { (@tool_call || raise "call item is missing its call").write_fields(json) }
          end
          json.field "internalCallId", @internal_call_id if @internal_call_id
        in .tool_call_delta?
          json.field "toolCallId", @tool_call_id if @tool_call_id
          json.field "internalCallId", @internal_call_id if @internal_call_id
          if content = @content
            json.field "content" do
              json.object do
                json.field "kind", content.kind.to_s.downcase
                json.field "value", content.value
              end
            end
          end
        in .reasoning?
          json.field "reasoning" do
            json.object { (@reasoning || raise "reasoning item is missing its reasoning").write_fields(json) }
          end
          json.field "reasoningId", @reasoning_id if @reasoning_id
        in .reasoning_delta?
          json.field "reasoningId", @reasoning_id if @reasoning_id
          json.field "reasoningDelta", @reasoning_delta if @reasoning_delta
        in .unknown?
          json.field "unknown", @unknown
        in .final?
          raise Streaming::SequenceError.shape("a final stream payload has no wire form")
        end
      end
    end

    # The kind's wire spelling.
    def kind_wire : String
      case @kind
      in .text?            then "text"
      in .tool_call?       then "toolCall"
      in .tool_call_delta? then "toolCallDelta"
      in .reasoning?       then "reasoning"
      in .reasoning_delta? then "reasoningDelta"
      in .unknown?         then "unknown"
      in .final?           then "final"
      end
    end

    # Read one item, its kind and the payload that kind states, without checking
    # any order against the items around it.
    # ameba:disable Metrics/CyclomaticComplexity
    def self.new(pull : JSON::PullParser) : self
      kind = nil.as(Kind?)
      text = nil.as(Crig::Completion::Text?)
      call = nil.as(Crig::Completion::ToolCall?)
      tool_call_id = nil.as(String?)
      internal_call_id = nil.as(String?)
      delta_kind = nil.as(ToolCallDeltaContent::Kind?)
      delta_value = nil.as(String?)
      reasoning = nil.as(Crig::Completion::Reasoning?)
      reasoning_id = nil.as(String?)
      reasoning_delta = nil.as(String?)
      unknown = nil.as(JSON::Any?)
      pull.read_object do |key|
        case key
        when "kind"
          kind = case pull.read_string
                 when "text"           then Kind::Text
                 when "toolCall"       then Kind::ToolCall
                 when "toolCallDelta"  then Kind::ToolCallDelta
                 when "reasoning"      then Kind::Reasoning
                 when "reasoningDelta" then Kind::ReasoningDelta
                 when "unknown"        then Kind::Unknown
                 else                       raise Streaming::SequenceError.shape("unknown stream item kind")
                 end
        when "text"
          text = Crig::Completion::Text.new(pull)
        when "toolCall"
          call = Crig::Completion::ToolCall.new(pull)
        when "toolCallId"
          tool_call_id = pull.read_string
        when "internalCallId"
          internal_call_id = pull.read_string
        when "content"
          pull.read_object do |field|
            case field
            when "kind"  then delta_kind = ToolCallDeltaContent::Kind.parse(pull.read_string.capitalize)
            when "value" then delta_value = pull.read_string
            else              pull.skip
            end
          end
        when "reasoning"
          reasoning = Crig::Completion::Reasoning.new(pull)
        when "reasoningId"
          reasoning_id = pull.read_string
        when "reasoningDelta"
          reasoning_delta = pull.read_string
        when "unknown"
          unknown = JSON::Any.new(pull)
        else
          pull.skip
        end
      end
      kind ||= raise Streaming::SequenceError.shape("stream item is missing its kind")
      delta = delta_kind.try { |value| ToolCallDeltaContent.new(value, delta_value || "") }
      new(kind, text: text, tool_call: call, tool_call_id: tool_call_id,
        internal_call_id: internal_call_id, content: delta, reasoning: reasoning,
        reasoning_id: reasoning_id, reasoning_delta: reasoning_delta, unknown: unknown)
    end

    # ameba:enable Metrics/CyclomaticComplexity

    def self.from_json(string : String) : self
      new(JSON::PullParser.new(string))
    end
  end

  struct StreamedUserContent
    enum Kind
      ToolResult
    end

    getter kind : Kind
    getter tool_result : Crig::Completion::ToolResult?
    getter internal_call_id : String

    def initialize(@kind : Kind, @internal_call_id : String, @tool_result : Crig::Completion::ToolResult? = nil)
    end

    def self.tool_result(tool_result : Crig::Completion::ToolResult, internal_call_id : String) : self
      new(Kind::ToolResult, internal_call_id, tool_result)
    end
  end

  # Canonical streams from provider clients still awaiting native adoption
  # (Phase 6B). Driver-backed public models return Streaming::Streamed directly;
  # they never rebuild native ends through this accumulator.
  # Providers emit raw choices; this class assembles them into assistant content,
  # tracks the final response, and exposes pause/resume/cancel controls.
  class StreamingCompletionResponse(R)
    getter chunks : Array(String)
    getter choice : Crig::OneOrMany(Crig::Completion::AssistantContent)
    getter response : R?
    property stream_final : StreamFinal?
    getter pause_control : PauseControl
    # ameba:disable Naming/QueryBoolMethods
    getter cancelled : Bool
    # ameba:enable Naming/QueryBoolMethods

    @raw_choices : Array(RawStreamingChoice(R))
    @source_channel : Channel(Crig::Concurrency::Result(RawStreamingChoice(R)))?
    @position : Int32
    @assistant_items : Array(Crig::Completion::AssistantContent)
    @canonical_parts : PartsAccumulator
    @legacy_text_ids : SyntheticIds
    @legacy_reasoning_ids : Hash(String, StreamPartId)
    @legacy_tool_ids : Hash(String, StreamPartId)
    @text_item_index : Int32?
    @reasoning_item_index : Int32?
    @final_response_yielded : Bool

    def initialize(
      @chunks : Array(String),
      @response : R? = nil,
      choice : Crig::OneOrMany(Crig::Completion::AssistantContent)? = nil,
      @pause_control : PauseControl = PauseControl.new,
      @cancelled : Bool = false,
      @stream_final : StreamFinal? = nil,
    )
      @raw_choices = if choice
                       self.class.raw_choices_from_choice(choice)
                     else
                       @chunks.map { |chunk| RawStreamingChoice(R).message(chunk) }
                     end
      @source_channel = nil
      @raw_choices << RawStreamingChoice(R).final_response(@response.as(R)) if @response
      @position = 0
      @assistant_items = choice ? choice.to_a : [] of Crig::Completion::AssistantContent
      @canonical_parts = PartsAccumulator.new
      @legacy_text_ids = SyntheticIds.text
      @legacy_reasoning_ids = {} of String => StreamPartId
      @legacy_tool_ids = {} of String => StreamPartId
      @text_item_index = nil
      @reasoning_item_index = nil
      @final_response_yielded = false
      @choice = choice || Crig::OneOrMany(Crig::Completion::AssistantContent).one(Crig::Completion::AssistantContent.text(""))
    end

    # Build a streaming response from plain text chunks.
    def self.stream(chunks : Array(String), response : R? = nil) : self
      new(chunks, response)
    end

    # Build a streaming response from pre-parsed provider streaming choices.
    def self.stream(raw_choices : Array(RawStreamingChoice(R))) : self
      new([] of String).tap do |response|
        response.load_raw_choices(raw_choices)
      end
    end

    # Build a streaming response from a channel-backed source.
    def self.stream(source_channel : Channel(Crig::Concurrency::Result(RawStreamingChoice(R)))) : self
      new([] of String).tap do |response|
        response.load_stream_channel(source_channel)
      end
    end

    def self.stream_raw_choices(raw_choices : Array(RawStreamingChoice(R)), stream_final : StreamFinal? = nil) : self
      stream(raw_choices).tap(&.stream_final=(stream_final))
    end

    def self.from_raw_choices(raw_choices : Array(RawStreamingChoice(R))) : self
      stream(raw_choices).tap(&.consume)
    end

    def final_response_yielded? : Bool
      @final_response_yielded
    end

    def final_response_yielded : Bool
      @final_response_yielded
    end

    def pause : Nil
      @pause_control.pause
    end

    def resume : Nil
      @pause_control.resume
    end

    # ameba:disable Naming/PredicateName
    def is_paused : Bool
      @pause_control.is_paused
    end

    # ameba:enable Naming/PredicateName

    def cancel : Nil
      @cancelled = true
      if source_channel = @source_channel
        begin
          source_channel.close
        rescue Channel::ClosedError
        end
      end
    end

    def load_raw_choices(raw_choices : Array(RawStreamingChoice(R))) : self
      @raw_choices = raw_choices
      @source_channel = nil
      @chunks = [] of String
      @assistant_items = [] of Crig::Completion::AssistantContent
      @canonical_parts = PartsAccumulator.new
      @legacy_text_ids = SyntheticIds.text
      @legacy_reasoning_ids.clear
      @legacy_tool_ids.clear
      @text_item_index = nil
      @reasoning_item_index = nil
      @choice = Crig::OneOrMany(Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.text("")
      )
      @position = 0
      @response = nil
      @stream_final = nil
      @final_response_yielded = false
      @cancelled = false
      self
    end

    def load_stream_channel(source_channel : Channel(Crig::Concurrency::Result(RawStreamingChoice(R)))) : self
      @source_channel = source_channel
      @raw_choices = [] of RawStreamingChoice(R)
      @chunks = [] of String
      @assistant_items = [] of Crig::Completion::AssistantContent
      @canonical_parts = PartsAccumulator.new
      @legacy_text_ids = SyntheticIds.text
      @legacy_reasoning_ids.clear
      @legacy_tool_ids.clear
      @text_item_index = nil
      @reasoning_item_index = nil
      @choice = Crig::OneOrMany(Crig::Completion::AssistantContent).one(
        Crig::Completion::AssistantContent.text("")
      )
      @position = 0
      @response = nil
      @stream_final = nil
      @final_response_yielded = false
      @cancelled = false
      self
    end

    def consume : Array(StreamedAssistantContent(R))
      items = [] of StreamedAssistantContent(R)
      while item = next_item
        items << item
      end
      items
    end

    def next_item : StreamedAssistantContent(R)?
      return if @cancelled || is_paused

      if @source_channel
        return next_stream_item
      end

      choice = @raw_choices[@position]?
      return unless choice

      @position += 1
      process_choice(choice)
    end

    private def next_stream_item : StreamedAssistantContent(R)?
      source_channel = @source_channel
      return unless source_channel

      loop do
        return if @cancelled || is_paused

        result = source_channel.receive?
        unless result
          finalize_choice
          return
        end

        if item = process_choice(result.unwrap)
          return item
        end
      end
    end

    def each_item(& : StreamedAssistantContent(R) ->) : Nil
      while item = next_item
        yield item
      end
    end

    def finish : Crig::Completion::CompletionResponse(R?)
      consume
      if terminal = @stream_final || @response.as?(StreamFinal)
        return Crig::Completion::CompletionResponse(R?).new(
          @choice, terminal.usage, @response,
          terminal.response_id, terminal.model,
          terminal.finish_reason, terminal.provider_request_id, terminal.provider,
          raw_body: terminal.raw.to_json, normalized_raw: terminal.raw,
        )
      end
      Crig::Completion::CompletionResponse(R?).new(
        @choice, canonical_usage, @response)
    end

    private def canonical_usage : Crig::Completion::Usage
      if terminal = @response
        if terminal.responds_to?(:token_usage)
          return terminal.token_usage || Crig::Completion::Usage.new
        elsif terminal.responds_to?(:usage)
          return terminal.usage || Crig::Completion::Usage.new
        end
      end
      Crig::Completion::Usage.new
    end

    private def process_choice(choice : RawStreamingChoice(R)) : StreamedAssistantContent(R)? # ameba:disable Metrics/CyclomaticComplexity
      case choice.kind
      in .message?
        text = choice.message || ""
        @reasoning_item_index = nil
        @canonical_parts.text_delta(text)
        append_text_chunk(text)
        finalize_choice
        StreamedAssistantContent(R).text(text)
      in .text_start?
        @reasoning_item_index = nil
        @text_item_index = nil
        @canonical_parts.text_start(choice.part_id || @legacy_text_ids.mint)
        next_item
      in .text_end?
        @canonical_parts.text_end(choice.part_id || @legacy_text_ids.mint)
        finalize_choice
        next_item
      in .tool_call_delta?
        finalize_choice
        if part_id = choice.part_id
          internal_call_id = if content = choice.content
                               if content.kind.name?
                                 @canonical_parts.tool_name_delta(part_id, content.value)
                               else
                                 @canonical_parts.tool_arguments_delta(part_id, content.value)
                               end
                             else
                               Crig.generate_id
                             end
          return StreamedAssistantContent(R).tool_call_delta(
            part_id.wire_value? || "",
            internal_call_id,
            choice.content || ToolCallDeltaContent.delta(""),
          )
        end
        StreamedAssistantContent(R).tool_call_delta(
          choice.id || "",
          choice.internal_call_id || "",
          choice.content || ToolCallDeltaContent.delta("")
        )
      in .tool_input_end?
        if end_event = choice.tool_input_end
          if completed = @canonical_parts.tool_input_end(end_event)
            finalize_choice
            StreamedAssistantContent(R).tool_call(completed.tool_call, completed.internal_call_id)
          else
            next_item
          end
        else
          next_item
        end
      in .reasoning?
        @text_item_index = nil
        @reasoning_item_index = nil
        reasoning = choice.reasoning || Crig::Completion::Reasoning.new("")
        @canonical_parts.reasoning_whole(legacy_reasoning_id(choice.reasoning_id), reasoning)
        @assistant_items << Crig::Completion::AssistantContent.new(
          Crig::Completion::AssistantContent::Kind::Reasoning,
          reasoning: reasoning
        )
        finalize_choice
        StreamedAssistantContent(R).reasoning(reasoning, choice.reasoning_id)
      in .reasoning_start?
        if id = choice.part_id
          @canonical_parts.reasoning_start(id, choice.provider_id)
        end
        finalize_choice
        next_item
      in .reasoning_delta?
        @text_item_index = nil
        @canonical_parts.reasoning_delta(legacy_reasoning_id(choice.reasoning_id), choice.reasoning_id.try { |id| WireId.new(id) }, choice.reasoning_delta || "")
        append_reasoning_chunk(choice.reasoning_id, choice.reasoning_delta || "")
        finalize_choice
        StreamedAssistantContent(R).reasoning_delta(choice.reasoning_id, choice.reasoning_delta || "")
      in .reasoning_end?
        if id = choice.part_id
          if reasoning = @canonical_parts.reasoning_end(id)
            finalize_choice
            StreamedAssistantContent(R).reasoning(reasoning)
          else
            next_item
          end
        else
          next_item
        end
      in .unknown?
        StreamedAssistantContent(R).unknown(choice.unknown || JSON.parse("null"))
      in .tool_call?
        @text_item_index = nil
        @reasoning_item_index = nil
        raw_tool_call = choice.tool_call || RawStreamingToolCall.empty
        tool_call = raw_tool_call.to_tool_call
        internal_call_id = @canonical_parts.tool_call_whole(legacy_tool_id(raw_tool_call.id), tool_call)
        @assistant_items << Crig::Completion::AssistantContent.new(
          Crig::Completion::AssistantContent::Kind::ToolCall,
          tool_call: tool_call
        )
        finalize_choice
        StreamedAssistantContent(R).tool_call(tool_call, raw_tool_call.internal_call_id.empty? ? internal_call_id : raw_tool_call.internal_call_id)
      in .final_response?
        return if @final_response_yielded
        @response = choice.final_response
        @final_response_yielded = true
        finalize_choice
        StreamedAssistantContent(R).final_response(choice.final_response.as(R))
      end
    end

    private def append_text_chunk(text : String) : Nil
      @chunks << text

      if index = @text_item_index
        existing = @assistant_items[index]?
        if existing && existing.kind.text?
          existing_text = existing.text
          if existing_text
            combined_text = "#{existing_text.text}#{text}"
            @assistant_items[index] = Crig::Completion::AssistantContent.new(
              Crig::Completion::AssistantContent::Kind::Text,
              text: Crig::Completion::Text.new(combined_text),
            )
            return
          end
        end
      end

      @assistant_items << Crig::Completion::AssistantContent.text(text)
      @text_item_index = @assistant_items.size - 1
    end

    private def append_reasoning_chunk(id : String?, text : String) : Nil
      if index = @reasoning_item_index
        existing = @assistant_items[index]?
        if existing && existing.kind.reasoning?
          reasoning = existing.reasoning
          if reasoning
            updated = Crig::Completion::Reasoning.new(reasoning.text + text, reasoning.redacted?)
            @assistant_items[index] = Crig::Completion::AssistantContent.new(
              Crig::Completion::AssistantContent::Kind::Reasoning,
              reasoning: updated
            )
            return
          end
        end
      end

      @assistant_items << Crig::Completion::AssistantContent.new(
        Crig::Completion::AssistantContent::Kind::Reasoning,
        reasoning: Crig::Completion::Reasoning.new(text)
      )
      @reasoning_item_index = @assistant_items.size - 1
    end

    private def finalize_choice : Nil
      items = @canonical_parts.snapshot
      items = @assistant_items if items.empty? && !@assistant_items.empty?
      items = [Crig::Completion::AssistantContent.text("")] if items.empty?
      @choice = Crig::OneOrMany(Crig::Completion::AssistantContent).many(items)
    end

    private def legacy_reasoning_id(id : String?) : StreamPartId
      return @legacy_reasoning_ids[id] if id && @legacy_reasoning_ids.has_key?(id)
      key = id ? StreamPartId.wire(id) : SyntheticIds.new(MintKind::Reasoning).mint
      @legacy_reasoning_ids[id] = key if id
      key
    end

    private def legacy_tool_id(id : String) : StreamPartId
      return @legacy_tool_ids[id] if @legacy_tool_ids.has_key?(id)
      key = id.empty? ? SyntheticIds.new(MintKind::Tool).mint : StreamPartId.wire(id)
      @legacy_tool_ids[id] = key unless id.empty?
      key
    end

    def self.raw_choices_from_choice(
      choice : Crig::OneOrMany(Crig::Completion::AssistantContent),
    ) : Array(RawStreamingChoice(R))
      choice.to_a.flat_map do |item|
        case item.kind
        in .text?
          [RawStreamingChoice(R).message(item.text.try(&.text) || "")]
        in .tool_call?
          tool_call = item.tool_call
          if tool_call
            raw_tool_call = RawStreamingToolCall.new(
              tool_call.id.wire,
              tool_call.function.name,
              tool_call.function.arguments,
              tool_call.id.wire,
              tool_call.id.provider.try(&.as_str)
            )
            [RawStreamingChoice(R).tool_call(raw_tool_call)]
          else
            [] of RawStreamingChoice(R)
          end
        in .reasoning?
          reasoning = item.reasoning
          if reasoning
            [RawStreamingChoice(R).reasoning(reasoning)]
          else
            [] of RawStreamingChoice(R)
          end
        in .image?
          [] of RawStreamingChoice(R)
        in .opaque?
          [] of RawStreamingChoice(R)
        end
      end
    end
  end

  # Consume a stream to completion while writing visible text chunks to an IO.
  def self.stream_to_stdout(stream : Crig::StreamingCompletionResponse(R), io : IO = STDOUT) : R forall R
    final_response = nil.as(R?)

    stream.each_item do |item|
      case item.kind
      in .text?
        if text = item.text
          io.print(text.text)
          io.flush
        end
      in .reasoning?
        if reasoning = item.reasoning
          io.print(reasoning.text)
          io.flush
        end
      in .tool_call?
      in .tool_call_delta?
      in .reasoning_delta?
      in .final?
        final_response = item.final
      in .unknown?
      end
    end

    final_response || stream.response || raise "stream produced no final response"
  end
end
