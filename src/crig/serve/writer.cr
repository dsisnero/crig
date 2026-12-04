require "json"
require "../completion/message"
require "../operation/finish"
require "../operation/turn"
require "../provider_error"
require "../streaming/relayed"
require "../wire/reply"
require "./answer"
require "./reply"
require "./writer_stream"

module Crig
  module Serve
    # A streaming answer under construction (upstream `serve::StreamWriter`,
    # #2538): the bus's completion writer. A handler that produces its reply part
    # by part instead of relaying a provider's writes text, reasoning, whole tool
    # calls and an in-band error through it, and `#finish` ends the reply with the
    # response those parts fold into. A writer that never finishes leaves a
    # truncated stream.
    #
    # **How the writing side runs.** Upstream co-polls one future beside a
    # zero-capacity channel and no task is spawned. Crystal has no such poll, so
    # `Reply.written` runs the writing block in a fiber over an *unbuffered*
    # channel: the same rendezvous, one item at a time, with the consumer's pull
    # deciding when the writer proceeds. The cells state the rules that follow from
    # it (`plans/v43.md` **Packaging decisions**).
    class StreamWriter
      # The items this writer emitted and the consumer has not taken yet.
      @items : Crig::Operation::Turn::Items
      @turn : Crig::Operation::Turn
      # The open text and reasoning parts bare fragments extend.
      @text : Int32?
      @reasoning : Int32?
      @raw : JSON::Any
      @request_id : String?

      def initialize(@events : WriterStream::Events)
        @items = Crig::Operation::Turn::Items.new
        @turn = Crig::Operation::Turn.new("")
        @text = nil
        @reasoning = nil
        @raw = JSON::Any.new(nil)
        @request_id = nil
      end

      # A text fragment: extends the open text part, or opens one after closing an
      # open reasoning part.
      def text(fragment : String) : Nil
        close_reasoning
        slot = @text || begin
          opened = @turn.open_text
          @text = opened
          opened
        end
        @turn.write_text(@items, slot, fragment)
        flush
      end

      # A reasoning fragment: extends the open reasoning part, or opens one after
      # closing an open text part.
      def reasoning(fragment : String) : Nil
        close_text
        slot = @reasoning || begin
          opened = @turn.open_reasoning
          @reasoning = opened
          opened
        end
        @turn.write_reasoning(@items, slot, fragment)
        flush
      end

      # A whole tool call, under an id the runtime issues.
      def tool_call(name : String, arguments : JSON::Any) : Nil
        close_text
        close_reasoning
        if name.empty?
          return error(Crig::ProviderError.response("a tool call needs a name").report)
        end

        @turn.write_call(
          @items,
          Crig::Completion::ToolCall.from_wire(
            "",
            Crig::Completion::ToolFunction.new(name, arguments),
          ),
        )
        flush
      end

      # The reply's provider document, the response's `raw`.
      def raw(document : JSON::Any) : Nil
        @raw = document
      end

      # The provider's transport request id, the response's `provider_request_id`:
      # what a writer relaying a provider's reply reports in place of a transport.
      # An empty id is no id.
      def request_id(id : String) : Nil
        @request_id = id.presence
      end

      # An in-band error: the consumer's last item.
      def error(report : Crig::ErrorReport) : Nil
        flush
        send(report)
      end

      # End the reply as `provider` ended it: closes the parts still open, then
      # sends the response the reply folds into.
      def finish(provider : String, end_value : Crig::Operation::Finish) : Nil
        close_text
        close_reasoning
        @turn.close_open(@items)
        flush

        reply = Crig::Wire::Reply.new(provider, @raw, @request_id)
        @raw = JSON::Any.new(nil)
        @request_id = nil
        turn = @turn
        @turn = Crig::Operation::Turn.new("")
        @items = Crig::Operation::Turn::Items.new
        begin
          send(Crig::Streaming::Relayed.done(turn.finish(end_value, reply)))
        rescue error : Crig::ProviderError
          send(error.report)
        end
      end

      # Whether the consumer has closed the receiving side.
      def closed? : Bool
        @events.closed?
      end

      private def close_text : Nil
        if slot = @text
          @text = nil
          @turn.end_text(@items, slot)
        end
      end

      private def close_reasoning : Nil
        if slot = @reasoning
          @reasoning = nil
          @turn.end_reasoning(@items, slot)
        end
      end

      # Send what the writer emitted, folding each event as it leaves.
      private def flush : Nil
        while item = @items.shift?
          if event = item.event
            @turn.absorb(event)
          end
          send(Crig::Streaming::Relayed.item(item))
        end
      end

      # One item to the consumer. A closed receiver is `SinkClosed`, which is what
      # upstream reports when the consumer is gone.
      private def send(item : Crig::Streaming::Relayed | Crig::ErrorReport) : Nil
        @events.send(item)
      rescue Channel::ClosedError
        raise SinkClosed.new
      end
    end

    # A reply written part by part (upstream `Reply::written`, #2538): the block
    # runs on its own fiber with the writer, and the reply is the stream of what it
    # sends. The stream ends when the block ends, not when the final item is
    # delivered, so a writer that keeps working after `finish` keeps the reply
    # open.
    #
    # **No task is spawned upstream** (it co-polls the writing future with the
    # receiver); Crystal's equivalent is a fiber over an unbuffered `Channel`, which
    # keeps the same rendezvous and the same end. A consumer that stops pulling
    # closes the channel (`WriterStream#close`), which raises `SinkClosed` in the
    # writer — the ending upstream's dropped receiver gives it. `Reply#consume`
    # states that scope: its `ensure` closes the reply on return, break or raise,
    # which is how a port without destructors gives `Drop` deterministically.
    struct Reply
      def self.written(&block : StreamWriter -> Nil) : self
        events = WriterStream::Events.new
        reply = stream(WriterStream.new(events))
        spawn { write_into(events, block) }
        reply
      end

      # Run the writing block over `events`, then end the writing side: the reply's
      # stream stops when the block returns, not when its final item is delivered.
      private def self.write_into(events : WriterStream::Events, block : StreamWriter -> Nil) : Nil
        block.call(StreamWriter.new(events))
      rescue SinkClosed
        # The consumer stopped pulling: upstream's dropped writing future.
      ensure
        events.close unless events.closed?
      end
    end
  end
end
