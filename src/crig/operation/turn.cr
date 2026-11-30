require "json"
require "tracing"
require "deque"
require "../wire/fold"
require "../wire/reply"
require "../streaming/event"
require "../json_utils"
require "./arguments"
require "./call_fragment"
require "./finish"
require "./priced"
require "./seal"
require "./if_malformed"
require "./malformed_tool_input"
require "./pending"

module Crig
  module Operation
    # The completion fold (upstream `operation::completion::Turn`, #2538): it
    # is both sides of one reply — the writer state a decoder fills in (open
    # parts, what they accumulated, the issuer of the reply's reasoning) and
    # the parts the consumer has taken, in the position they started.
    #
    # A decoder writes through the writer methods here, each of which emits
    # the part's events; the stream hands every event back to `absorb`, so the
    # fold builds the response the consumer saw.
    class Turn
      include Crig::Wire::Fold

      # The items a writer publishes into.
      alias Items = Deque(Crig::Streaming::Item(Crig::Streaming::StreamEvent))

      # A part the writer holds, open or closed.
      abstract class Draft
      end

      # A text part: its handle once it started, its text, and the metadata
      # it carries.
      class TextDraft < Draft
        property part : Crig::Streaming::Part?
        property text : String
        property params : JSON::Any?

        def initialize
          @part = nil
          @text = ""
          @params = nil
        end
      end

      # A reasoning part: its handle once it started, and its fragments.
      class ReasoningDraft < Draft
        property part : Crig::Streaming::Part?
        property text : String

        def initialize
          @part = nil
          @text = ""
        end
      end

      # A tool call being assembled.
      class CallDraft < Draft
        getter id : String
        getter name : String
        property arguments : Arguments
        property signature : String?
        property additional_params : JSON::Any?
        # The output-item id a dual-identifier wire issues beside the call id.
        property item_id : String?
        # The dual identifier's call half, which a whole call the provider sent
        # carries and a re-emission must keep.
        property call_id : String?
        property? local : Bool = false
        property invalid_arguments : String? = nil
        # Whether the provider issued the call's id, so replay may echo it.
        getter? provider_issued : Bool

        def initialize(
          @id : String,
          @name : String,
          @item_id : String? = nil,
          @provider_issued : Bool = false,
        )
          @arguments = Arguments.new
          @signature = nil
          @additional_params = nil
          @call_id = nil
        end
      end

      # A part that already closed, or was abandoned.
      class ClosedDraft < Draft
      end

      # The provider the reply is from, and the default issuer of its
      # reasoning.
      getter provider : String
      getter origin : Crig::Completion::Origin
      @wire : Bool
      @accept_unknown_finish : Bool

      @drafts : Array(Draft)
      @next_part : Int32
      @issuer : Crig::Completion::Issuer?
      @recorded_message_id : String?
      @choice : Array(Crig::Completion::AssistantContent?)
      @open_text : Hash(Int32, String)
      @open_reasoning = Set(Int32).new
      # The calls a wire streams under an index, before they open. Keyed by
      # the wire's index; `pending_calls` reports them in index order.
      @pending : Hash(Int32, Pending)
      # The provider call ids this reply already used.
      @provider_ids : Set(String)

      # The fold of a stream relayed from another fold, which built its
      # events: it only collects them (upstream `Turn::relayed`, #2538).
      def self.relayed(provider : String) : self
        new(provider)
      end

      # The model the request named, which is what the catalog prices. A request
      # that names none is priced at the model the provider reports.
      @model : String

      def initialize(@provider : String, @span : Tracing::Span? = nil, @model : String = "")
        @origin = Crig::Completion::Origin.new(@provider, @provider, @model)
        @wire = false
        @accept_unknown_finish = false
        @drafts = [] of Draft
        @next_part = 0
        @issuer = nil
        @recorded_message_id = nil
        @choice = [] of Crig::Completion::AssistantContent?
        @open_text = {} of Int32 => String
        @pending = {} of Int32 => Pending
        @provider_ids = Set(String).new
      end

      def initialize(origin : Crig::Completion::Origin, span : Tracing::Span? = nil, *, wire : Bool = false, accept_unknown_finish : Bool = false, call_id_slot : String? = nil)
        initialize(origin.provider, span, origin.model)
        @origin = origin
        @wire = wire
        @call_id_slot = call_id_slot
        @accept_unknown_finish = accept_unknown_finish
      end

      # The issuer this reply's reasoning is sealed to: the one the decoder
      # named (a gateway's upstream family), else the provider's own name.
      def reasoning_issuer : Crig::Completion::Issuer
        @issuer || Crig::Completion::Issuer.new(@provider)
      end

      # Name the issuer of this reply's reasoning.
      def issued_by(issuer : Crig::Completion::Issuer) : Nil
        @issuer = issuer
      end

      # Record the assistant message id. It outranks the one the end names.
      def record_message_id(id : String) : Nil
        @recorded_message_id = id unless id.empty?
      end

      # The assistant message id the decoder recorded, if any.
      def message_id : String?
        @recorded_message_id
      end

      # The parts taken so far, in their position; a part that has not ended
      # is not among them.
      def snapshot : Array(Crig::Completion::AssistantContent)
        indexed_ordered(@choice.each_with_index.compact_map { |content, position| content ? {position, content} : nil }.to_a, @indexed_first_incomplete)
      end

      # Writer: open a text part. Nothing is emitted until its first
      # fragment; the returned slot names it.
      def open_text : Int32
        draft(TextDraft.new)
      end

      # Writer: append to an open text part.
      def write_text(items : Items, slot : Int32, fragment : String) : Nil
        return if fragment.empty?

        draft = @drafts[slot]?
        return unless draft.is_a?(TextDraft)

        part = draft.part || begin
          started = start(items, Crig::Streaming::PartKind::Text)
          draft.part = started
          started
        end
        draft.text += fragment
        emit(items, Crig::Streaming::StreamEvent.text(part, fragment))
      end

      # Writer: merge provider metadata into an open text part. Metadata is
      # content: the part starts here if no text started it.
      def text_params(items : Items, slot : Int32, additional_params : JSON::Any) : Nil
        draft = @drafts[slot]?
        return unless draft.is_a?(TextDraft)

        draft.part ||= start(items, Crig::Streaming::PartKind::Text)
        draft.params = if params = draft.params
                         Crig::JSONUtils.merge(params, additional_params)
                       else
                         additional_params
                       end
      end

      # Writer: close a text part. One with neither text nor metadata is
      # dropped.
      def end_text(items : Items, slot : Int32) : Nil
        draft = @drafts[slot]?
        return unless draft.is_a?(TextDraft)

        @drafts[slot] = ClosedDraft.new
        return if draft.text.empty? && draft.params.nil?

        part = draft.part || start(items, Crig::Streaming::PartKind::Text)
        emit(
          items,
          Crig::Streaming::StreamEvent.ended(
            part,
            Crig::Completion::AssistantContent.new(
              Crig::Completion::AssistantContent::Kind::Text,
              text: Crig::Completion::Text.new(draft.text, draft.params),
            ),
          ),
        )
      end

      # Writer: open a reasoning part. Nothing is emitted until its first
      # fragment.
      def open_reasoning : Int32
        draft(ReasoningDraft.new)
      end

      # Writer: append to an open reasoning part.
      def write_reasoning(items : Items, slot : Int32, fragment : String) : Nil
        return if fragment.empty?

        draft = @drafts[slot]?
        return unless draft.is_a?(ReasoningDraft)

        part = draft.part || begin
          started = start(items, Crig::Streaming::PartKind::Reasoning)
          draft.part = started
          started
        end
        draft.text += fragment
        emit(items, Crig::Streaming::StreamEvent.reasoning(part, fragment))
      end

      # Writer: close a reasoning part, sealed to the reply's issuer. One
      # with nothing to replay is dropped.
      def end_reasoning(items : Items, slot : Int32, seal : Seal = Seal.new) : Nil
        draft = @drafts[slot]?
        return unless draft.is_a?(ReasoningDraft)

        @drafts[slot] = ClosedDraft.new
        reasoning = sealed_reasoning(draft, seal)
        return unless reasoning

        part = draft.part || start(items, Crig::Streaming::PartKind::Reasoning)
        emit(
          items,
          Crig::Streaming::StreamEvent.ended(
            part,
            Crig::Completion::AssistantContent.new(
              Crig::Completion::AssistantContent::Kind::Reasoning,
              reasoning: reasoning,
              reasoning_issuer: reasoning_issuer,
            ),
          ),
        )
      end

      # Writer: a whole reasoning part the provider sent in one piece.
      def reasoning_block(items : Items, reasoning : Crig::Completion::Reasoning) : Nil
        slot = open_reasoning
        end_reasoning(items, slot, Seal.new(restated: reasoning))
      end

      # Writer: open a tool call with its id and name. A provider id another
      # call of this reply already used is `ProviderError::DuplicateCallId`.
      def open_call(
        id : String,
        name : String,
        item_id : String? = nil,
        provider_issued : Bool = false,
      ) : Int32
        if provider_issued && !@provider_ids.add?(id)
          raise Crig::ProviderError.duplicate_call_id(id)
        end

        draft(CallDraft.new(id, name, item_id, provider_issued))
      end

      # Writer: append a fragment of an open call's argument JSON.
      def push_arguments(slot : Int32, fragment : String) : Nil
        draft = @drafts[slot]?
        return unless draft.is_a?(CallDraft)

        draft.arguments.push(fragment)
      end

      # Writer: attach a provider signature and metadata to an open call.
      def decorate_call(slot : Int32, signature : String?, additional_params : JSON::Any?) : Nil
        draft = @drafts[slot]?
        return unless draft.is_a?(CallDraft)

        draft.signature = signature unless signature.nil?
        draft.additional_params = additional_params unless additional_params.nil?
      end

      # Writer: close the call in `slot`. It becomes visible with its
      # arguments, or `if_malformed` decides.
      def close_call(items : Items, slot : Int32, if_malformed : IfMalformed = IfMalformed::Fail) : Nil
        draft = @drafts[slot]?
        return unless draft.is_a?(CallDraft)

        parsed = parse_arguments(draft, slot, if_malformed)
        return unless parsed

        @drafts[slot] = ClosedDraft.new
        json = draft.arguments.text.empty? ? parsed.to_json : draft.arguments.text
        part = start(items, Crig::Streaming::PartKind::ToolCall, draft.name)
        emit(items, Crig::Streaming::StreamEvent.arguments(part, json))
        # The provider identity the reply stated: the draft's own correlator
        # when a frame named one, else the id it issued.
        provider_id = draft.call_id.presence || (draft.provider_issued? ? draft.id : nil)
        function = Crig::Completion::ToolFunction.new(draft.name, parsed)
        if invalid = draft.invalid_arguments
          function.invalid_arguments = invalid
        end
        call = Crig::Completion::ToolCall.new(
          draft.id,
          function,
          signature: draft.signature,
          additional_params: draft.additional_params,
          provider: provider_id.try { |id| Crig::Completion::ProviderCallId.new(id, draft.item_id) },
          local: draft.local?,
        )
        emit(
          items,
          Crig::Streaming::StreamEvent.ended(
            part,
            Crig::Completion::AssistantContent.new(
              Crig::Completion::AssistantContent::Kind::ToolCall,
              tool_call: call,
            ),
          ),
        )
      end

      # Writer: drop an open call. It never becomes visible.
      def abandon_call(slot : Int32) : Nil
        @drafts[slot] = ClosedDraft.new if slot < @drafts.size
      end

      # Writer: a whole tool call the provider sent in one piece.
      def write_call(items : Items, call : Crig::Completion::ToolCall) : Nil
        provider = call.provider
        slot = open_call(
          call.id,
          call.function.name,
          provider.try(&.item_id),
          provider_issued: !provider.nil?,
        )
        if draft = @drafts[slot]?.as?(CallDraft)
          draft.local = call.local?
          draft.invalid_arguments = call.function.invalid_arguments
          draft.arguments.announced = call.function.arguments
          draft.signature = call.signature
          draft.additional_params = call.additional_params
          draft.call_id = call.provider.try(&.call_id)
        end
        close_call(items, slot)
      end

      # Writer: buffer one fragment of the tool call the provider streams
      # under `index`. The call opens when its id and name are both known; a
      # provider id another call already has is `ProviderError::DuplicateCallId`.
      def call_fragment(index : Int32, fragment : CallFragment) : Nil
        pending = @pending[index]? || (@pending[index] = Pending.new)
        if id = fragment.id
          pending.id = id unless id.empty?
        end
        if item_id = fragment.item_id
          pending.item_id = item_id unless item_id.empty?
        end
        if name = fragment.name
          pending.name = name unless name.empty?
        end
        if arguments = fragment.arguments
          unless arguments.empty?
            if slot = pending.open
              push_arguments(slot, arguments)
            else
              pending.arguments.push(arguments)
            end
          end
        end
        open_pending(index, false)
      end

      # Writer: arguments the provider announced for the buffered call at
      # `index`, used only if no fragment arrives.
      def announce_pending(index : Int32, arguments : JSON::Any) : Nil
        pending = @pending[index]?
        return unless pending

        if slot = pending.open
          if draft = @drafts[slot]?.as?(CallDraft)
            draft.arguments.announced = arguments
          end
        else
          pending.arguments.announced = arguments
        end
      end

      # Writer: attach a signature and metadata to the buffered call the
      # provider names `provider_id`. What it already has wins.
      def decorate_pending(provider_id : String, signature : String?, additional_params : JSON::Any?) : Nil
        return if provider_id.empty?

        pending = @pending.each_value.find { |entry| entry.id == provider_id }
        return unless pending

        decorate_pending_entry(pending, signature, additional_params, overwrite: false)
      end

      # Writer: attach a signature and metadata to the buffered call at
      # `index`. The incoming values win.
      def decorate_pending_at(index : Int32, signature : String?, additional_params : JSON::Any?) : Nil
        pending = @pending[index]?
        return unless pending

        decorate_pending_entry(pending, signature, additional_params, overwrite: true)
      end

      # The wire indices of the buffered calls, in order.
      def pending_calls : Array(Int32)
        @pending.keys.sort!
      end

      # The provider id of the buffered call at `index`, when it has one.
      def pending_id(index : Int32) : String?
        @pending[index]?.try(&.id)
      end

      # The tool name the buffered call at `index` has so far.
      def pending_name(index : Int32) : String
        @pending[index]?.try(&.name) || ""
      end

      # Whether the buffered call at `index` received argument bytes that are
      # not blank, or announced arguments.
      def pending_has_arguments(index : Int32) : Bool
        pending = @pending[index]?
        return false unless pending

        arguments =
          if slot = pending.open
            draft = @drafts[slot]?.as?(CallDraft)
            return false unless draft

            draft.arguments
          else
            pending.arguments
          end
        arguments.substantive? || !arguments.announced.nil?
      end

      # Writer: close the buffered call at `index`. It becomes visible under
      # the provider's id or, for a wire that sent none, one rig issues. A
      # call with no name is dropped; `if_malformed` decides for one whose
      # arguments do not parse.
      def close_pending(items : Items, index : Int32, if_malformed : IfMalformed = IfMalformed::Fail) : Nil
        slot = open_pending(index, true)
        unless slot
          @pending.delete(index)
          return
        end

        close_pending_slot(items, index, slot, if_malformed)
      end

      # Writer: drop the buffered call at `index`. It never becomes visible.
      def drop_pending(index : Int32) : Nil
        pending = @pending.delete(index)
        return unless pending

        if slot = pending.open
          abandon_call(slot)
        end
      end

      # Writer: an image part.
      def write_image(items : Items, image : Crig::Completion::Image) : Nil
        part = start(items, Crig::Streaming::PartKind::Image)
        emit(
          items,
          Crig::Streaming::StreamEvent.ended(
            part,
            Crig::Completion::AssistantContent.new(
              Crig::Completion::AssistantContent::Kind::Image,
              image: image,
            ),
          ),
        )
      end

      # Writer: close every part still open, in the order it opened. A call
      # closes when its arguments parse; one whose input never completed is
      # dropped.
      def close_open(items : Items) : Nil
        # Every call still waiting for its id is dropped with the reply.
        @pending.clear
        @drafts.size.times do |slot|
          case @drafts[slot]
          when TextDraft      then end_text(items, slot)
          when ReasoningDraft then end_reasoning(items, slot)
          when CallDraft      then close_call(items, slot, IfMalformed::Drop)
          end
        end
      end

      # Fold: close every part the writer left open when the reply ends.
      def close(items : Items) : Nil
        finish_items(items, false)
        close_open(items)
      end

      # Fold: one event the consumer is about to see.
      def absorb(event : Crig::Streaming::StreamEvent) : Nil
        index = event.part.index
        case event.event
        in .start?
          grow_choice(index)
        in .text?
          @open_text[index] = (@open_text[index]? || "") + (event.text || "")
        in .reasoning?
          @open_reasoning << index
          @open_text[index] = (@open_text[index]? || "") + (event.text || "")
        in .arguments?
        in .end?
          grow_choice(index)
          if content = event.content
            @choice[index] = content
            if @issuer.nil? && content.kind.reasoning?
              if issuer = content.reasoning_issuer
                @issuer = issuer
              end
            end
          end
          @open_text.delete(index)
          @open_reasoning.delete(index)
        end
      end

      # Fold: the response, from every part that ended, the text the consumer
      # already took of a text part still open, and the provider's end when it
      # arrived.
      def partial(end_value : Finish?, reply : Crig::Wire::Reply, failure : Exception? = nil) : Crig::Completion::CompletionResponse(JSON::Any)
        parts = @choice.each_with_index.compact_map do |part, index|
          content = part.try { |block| reseal(block) } || @open_text[index]?.try { |text| partial_text(index, text) }
          content ? {index, content} : nil
        end
        unfinished = end_value.nil? || !@indexed_open.empty? || @choice.any?(Nil) || @choice.size < @next_part
        choice = indexed_ordered(parts.to_a, unfinished ? 0 : @indexed_first_incomplete)
        partial = response(choice, end_value || Finish.new, reply)
        unless end_value
          if failure
            partial.error ||= failure.message || failure.to_s
          else
            partial.aborted = "the caller stopped reading before the provider ended the reply"
          end
        end
        partial
      end

      # Fold: the response, from the parts absorbed and the provider's end.
      def finish(end_value : Finish, reply : Crig::Wire::Reply) : Crig::Completion::CompletionResponse(JSON::Any)
        response = response(snapshot.map { |part| reseal(part) }, end_value, reply)
        @span.try do |span|
          span.record_response(
            response.response_id || response.message_id,
            response.model,
            response.usage,
          )
        end
        response
      end

      private def response(
        choice : Array(Crig::Completion::AssistantContent),
        end_value : Finish,
        reply : Crig::Wire::Reply,
      ) : Crig::Completion::CompletionResponse(JSON::Any)
        # The requested model prices the counters; a request that named none is
        # priced at the model the provider reports (upstream's `origin.model`
        # fallback).
        model = @model
        model = end_value.model || "" if model.empty?
        # Legacy bus writers name their provider only when they finish.
        # Their origin-taking writer door is registered in Phase 7.
        provider = @origin.provider.presence || reply.provider
        api = @origin.api.as_str.presence || reply.api || provider
        origin = Crig::Completion::Origin.new(api, provider, model)
        origin.context = @origin.context
        origin.response_model = end_value.model.presence
        origin.response_id = end_value.response_id.presence
        error = end_value.error
        error ||= "the provider ended the reply without a finish reason" if @wire && end_value.reason.nil?
        if @wire && @indexed_unfinished_call && !end_value.reason.try(&.kind.length?)
          error ||= "the provider ended the reply with a tool call it never finished"
        end
        Crig::Completion::CompletionResponse(JSON::Any).new(
          choice,
          Priced.usage(end_value.usage, provider, model),
          reply.raw,
          message_id: @recorded_message_id || end_value.message_id,
          response_id: end_value.response_id,
          model: end_value.model,
          finish_reason: end_value.reason,
          provider_request_id: reply.provider_request_id,
          provider: reply.provider,
          api: reply.api,
          origin: origin,
          error: error,
          accepts_unknown_finish_reasons: @accept_unknown_finish,
        )
      end

      # Indexed blocks carry provenance on the turn; only the legacy slot
      # writers still seal reasoning locally until their registered retirement.
      private def partial_text(index : Int32, text : String) : Crig::Completion::AssistantContent
        return Crig::Completion::AssistantContent.text(text) unless @open_reasoning.includes?(index)
        indexed = @indexed_open.values.any? { |draft| draft.part.index == index }
        Crig::Completion::AssistantContent.reasoning(text, indexed ? nil : reasoning_issuer)
      end

      # A reasoning part is sealed to the issuer of the reply it is folded
      # into, not to whichever surface built the event.
      private def reseal(part : Crig::Completion::AssistantContent) : Crig::Completion::AssistantContent
        return part unless part.kind.reasoning? && part.reasoning_issuer

        Crig::Completion::AssistantContent.new(
          Crig::Completion::AssistantContent::Kind::Reasoning,
          reasoning: part.reasoning,
          reasoning_issuer: reasoning_issuer,
        )
      end

      private def grow_choice(index : Int32) : Nil
        return if @choice.size > index

        (index + 1 - @choice.size).times { @choice << nil }
      end

      private def parse_arguments(draft : CallDraft, slot : Int32, if_malformed : IfMalformed) : JSON::Any?
        draft.arguments.parse
      rescue error : JSON::ParseException
        case if_malformed
        in .keep_open?
          nil
        in .empty_object?
          JSON.parse("{}")
        in .drop?
          @drafts[slot] = ClosedDraft.new
          nil
        in .fail?
          @drafts[slot] = ClosedDraft.new
          raise Crig::ProviderError.malformed_tool_input(
            MalformedToolInput.new(draft.name, draft.id, draft.arguments.text, error.message || "invalid JSON"),
          )
        end
      end

      # A restated reasoning supersedes the fragments; otherwise the fragments
      # and the seal build the value, and nothing replayable drops the part.
      private def sealed_reasoning(draft : ReasoningDraft, seal : Seal) : Crig::Completion::Reasoning?
        if restated = seal.restated
          if restated.id.nil? && (id = seal.id)
            restated = restated.with_id(id)
          end
          if signature = seal.signature
            restated = attach_signature(restated, signature)
          end
          return restated
        end

        unless draft.text.empty?
          return Crig::Completion::Reasoning.new(
            [Crig::Completion::ReasoningContent.text(draft.text, seal.signature)],
            seal.id,
          )
        end

        return unless signature = seal.signature

        Crig::Completion::Reasoning.new(
          [Crig::Completion::ReasoningContent.text("", signature)],
          seal.id,
        )
      end

      # Attach a signature to the last unsigned reasoning text, or add a
      # signature-only text: replay needs every signature.
      private def attach_signature(
        reasoning : Crig::Completion::Reasoning,
        signature : String,
      ) : Crig::Completion::Reasoning
        content = reasoning.content.dup
        index = content.rindex { |entry| entry.kind.text? && entry.signature.nil? }
        if index
          entry = content[index]
          content[index] = Crig::Completion::ReasoningContent.text(entry.text || "", signature)
        else
          content << Crig::Completion::ReasoningContent.text("", signature)
        end
        Crig::Completion::Reasoning.new(content, reasoning.id)
      end

      private def draft(draft : Draft) : Int32
        @drafts << draft
        @drafts.size - 1
      end

      # Close one opened buffered call. A probe that leaves the call open keeps
      # its pending entry; every other outcome drops it, including a failed
      # close.
      private def close_pending_slot(
        items : Items,
        index : Int32,
        slot : Int32,
        if_malformed : IfMalformed,
      ) : Nil
        close_call(items, slot, if_malformed)
      ensure
        kept_open = @drafts[slot]?.is_a?(CallDraft)
        @pending.delete(index) unless kept_open
      end

      # Open the buffered call at `index` once its id and name are both known.
      # `issue` allows a rig-issued id for a wire that sends none; without it
      # the call waits.
      private def open_pending(index : Int32, issue : Bool) : Int32?
        pending = @pending[index]?
        return unless pending
        if slot = pending.open
          return slot
        end

        name = pending.name
        return if name.empty?

        slot =
          if id = pending.id
            open_call(id, name, pending.item_id, provider_issued: true)
          elsif issue
            open_call(Crig.generate_id, name, provider_issued: false)
          else
            return
          end

        pending.open = slot
        arguments = pending.arguments
        pending.arguments = Arguments.new
        signature = pending.signature
        pending.signature = nil
        additional_params = pending.additional_params
        pending.additional_params = nil
        if draft = @drafts[slot]?.as?(CallDraft)
          draft.arguments = arguments
          draft.signature = signature
          draft.additional_params = additional_params
        end
        slot
      end

      # Attach a signature and metadata to a buffered call, either the open
      # draft or the state still waiting for its id. `overwrite` keeps the
      # incoming values; otherwise what the call already has wins.
      private def decorate_pending_entry(
        entry : Pending,
        signature : String?,
        additional_params : JSON::Any?,
        overwrite : Bool,
      ) : Nil
        if slot = entry.open
          draft = @drafts[slot]?.as?(CallDraft)
          return unless draft

          next_signature, next_params = decoration(
            draft.signature, draft.additional_params, signature, additional_params, overwrite
          )
          draft.signature = next_signature
          draft.additional_params = next_params
        else
          next_signature, next_params = decoration(
            entry.signature, entry.additional_params, signature, additional_params, overwrite
          )
          entry.signature = next_signature
          entry.additional_params = next_params
        end
      end

      # The signature and metadata a decoration leaves on a buffered call.
      private def decoration(
        current_signature : String?,
        current_params : JSON::Any?,
        signature : String?,
        additional_params : JSON::Any?,
        overwrite : Bool,
      ) : {String?, JSON::Any?}
        if overwrite
          {signature || current_signature, additional_params || current_params}
        else
          {current_signature || signature, current_params || additional_params}
        end
      end

      private def next_part : Crig::Streaming::Part
        part = Crig::Streaming::Part.new(@next_part)
        @next_part += 1
        part
      end

      private def start(items : Items, kind : Crig::Streaming::PartKind, name : String? = nil) : Crig::Streaming::Part
        part = next_part
        emit(items, Crig::Streaming::StreamEvent.start(part, kind, name))
        part
      end

      private def emit(items : Items, event : Crig::Streaming::StreamEvent) : Nil
        items << Crig::Streaming::Item(Crig::Streaming::StreamEvent).event(event)
      end
    end
  end
end

require "./turn/indexed"

require "./turn/indexed_citations"
