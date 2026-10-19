require "json"
require "./shared"
require "./flow"
require "../operation/call_fragment"
require "../operation/if_malformed"
require "../streaming/event"

module Crig
  module Wire
    # Where a decoder writes one reply (upstream `wire::Out`, #2538).
    #
    # The Rust `'id` brand that ties a writer, and every part handle it hands
    # out, to one reply has no Crystal equivalent: the GC owns the handles, so
    # a writer is a plain value here (documented divergence).
    class Out(Op, E, EndT, F)
      def initialize(@shared : Shared(Op, E, EndT, F))
      end

      # End the reply with what the provider sent at its end. Nothing is
      # written after it.
      def end(end_value : EndT) : Flow
        @shared.end_value = end_value
        # Every part still open closes first, in the order it opened.
        @shared.fold.close(@shared.items)
        Flow::Ended
      end

      # Record the reply's provider document, the response's `raw`.
      def raw(document : JSON::Any) : Nil
        @shared.raw = document
      end

      # A payload the provider sent that this decoder does not model. It
      # reaches the consumer as an unknown item.
      def unknown(payload : Streaming::UnknownPayload) : Nil
        @shared.items << Streaming::Item(E).unknown(payload)
      end

      # One event of the reply.
      def event(event : E) : Nil
        @shared.items << Streaming::Item(E).event(event)
      end

      # Record the provider's assistant message id, for a fold that keeps one
      # (a completion's reply). Another operation's decoder never calls it.
      def message_id(id : String) : Nil
        @shared.fold.record_message_id(id)
      end

      # Name the issuer of the reply's reasoning, for a fold that keeps one (a
      # completion's reply). Another operation's decoder never calls it.
      def issued_by(issuer : Crig::Completion::Issuer) : Nil
        @shared.fold.issued_by(issuer)
      end

      # The completion writer (upstream `Out<'id, Completion>`).
      #
      # Upstream hands out move-only part handles so a fragment cannot precede
      # its part's start; Crystal returns the part's slot instead, and the
      # fold ignores a write to a slot it did not open (documented divergence).
      def open_text : Int32
        @shared.fold.open_text
      end

      def write_text(slot : Int32, text : String) : Nil
        @shared.fold.write_text(@shared.items, slot, text)
      end

      def text_params(slot : Int32, additional_params : JSON::Any) : Nil
        @shared.fold.text_params(@shared.items, slot, additional_params)
      end

      def end_text(slot : Int32) : Nil
        @shared.fold.end_text(@shared.items, slot)
      end

      def open_reasoning : Int32
        @shared.fold.open_reasoning
      end

      def write_reasoning(slot : Int32, text : String) : Nil
        @shared.fold.write_reasoning(@shared.items, slot, text)
      end

      def end_reasoning(slot : Int32, seal : Crig::Operation::Seal) : Nil
        @shared.fold.end_reasoning(@shared.items, slot, seal)
      end

      def reasoning_block(reasoning : Crig::Completion::Reasoning) : Nil
        @shared.fold.reasoning_block(@shared.items, reasoning)
      end

      def open_call(id : String, name : String, item_id : String? = nil, provider_issued : Bool = false) : Int32
        @shared.fold.open_call(id, name, item_id, provider_issued)
      end

      # Writer: buffer one fragment of the tool call the provider streams
      # under `index`.
      def call_fragment(index : Int32, fragment : Crig::Operation::CallFragment) : Nil
        @shared.fold.call_fragment(index, fragment)
      end

      # The wire indices of the buffered calls, in order.
      def pending_calls : Array(Int32)
        @shared.fold.pending_calls
      end

      # The provider id of the buffered call at `index`, when it has one.
      def pending_id(index : Int32) : String?
        @shared.fold.pending_id(index)
      end

      # The tool name the buffered call at `index` has so far.
      def pending_name(index : Int32) : String
        @shared.fold.pending_name(index)
      end

      # Whether the buffered call at `index` has argument bytes or announced
      # arguments.
      def pending_has_arguments(index : Int32) : Bool
        @shared.fold.pending_has_arguments(index)
      end

      # Arguments the provider announced for the buffered call at `index`.
      def announce_pending(index : Int32, arguments : JSON::Any) : Nil
        @shared.fold.announce_pending(index, arguments)
      end

      # Attach a signature and metadata to the buffered call the provider
      # names `provider_id`; what it already has wins.
      def decorate_pending(provider_id : String, signature : String?, additional_params : JSON::Any?) : Nil
        @shared.fold.decorate_pending(provider_id, signature, additional_params)
      end

      # Attach a signature and metadata to the buffered call at `index`; the
      # incoming values win.
      def decorate_pending_at(index : Int32, signature : String?, additional_params : JSON::Any?) : Nil
        @shared.fold.decorate_pending_at(index, signature, additional_params)
      end

      # Close the buffered call at `index`: it becomes visible.
      def close_pending(index : Int32, if_malformed : Crig::Operation::IfMalformed = Crig::Operation::IfMalformed::Fail) : Nil
        @shared.fold.close_pending(@shared.items, index, if_malformed)
      end

      # Drop the buffered call at `index`: it never becomes visible.
      def drop_pending(index : Int32) : Nil
        @shared.fold.drop_pending(index)
      end

      def push_arguments(slot : Int32, fragment : String) : Nil
        @shared.fold.push_arguments(slot, fragment)
      end

      def decorate_call(slot : Int32, signature : String?, additional_params : JSON::Any?) : Nil
        @shared.fold.decorate_call(slot, signature, additional_params)
      end

      def close_call(slot : Int32) : Nil
        @shared.fold.close_call(@shared.items, slot)
      end

      def abandon_call(slot : Int32) : Nil
        @shared.fold.abandon_call(slot)
      end

      def tool_call(call : Crig::Completion::ToolCall) : Nil
        @shared.fold.write_call(@shared.items, call)
      end

      def image(image : Crig::Completion::Image) : Nil
        @shared.fold.write_image(@shared.items, image)
      end

      def content(content : Crig::Completion::AssistantContent) : Nil
        @shared.fold.write_content(@shared.items, content)
      end
    end
  end
end
