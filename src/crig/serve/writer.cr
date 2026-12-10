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
      # The fold under the reply's origin: the writer's owner states it before
      # the first item, so a reply cut short still knows where it is from.
      @turn : Crig::Operation::Turn
      @origin : Crig::Completion::Origin
      @raw : JSON::Any
      @request_id : String?

      def initialize(@events : WriterStream::Events, @origin : Crig::Completion::Origin)
        @items = Crig::Operation::Turn::Items.new
        @turn = Crig::Operation::Turn.new(@origin)
        @raw = JSON::Any.new(nil)
        @request_id = nil
      end

      # The reply's origin.
      getter origin : Crig::Completion::Origin

      # A text fragment: extends the open text run, or opens one after closing
      # an open reasoning run.
      def text(fragment : String) : Nil
        write(Crig::Operation::Block.text, fragment)
      end

      # A reasoning fragment: extends the open reasoning run, or opens one after
      # closing an open text run.
      def reasoning(fragment : String) : Nil
        write(Crig::Operation::Block.reasoning, fragment)
      end

      # A whole tool call, under an id the runtime issues.
      def tool_call(name : String, arguments : JSON::Any) : Nil
        @turn.end_run(@items)
        if name.empty?
          return error(Crig::ProviderError.response("a tool call needs a name").report)
        end

        @turn.write_content(
          @items,
          Crig::Completion::AssistantContent.new(
            Crig::Completion::AssistantContent::Kind::ToolCall,
            tool_call: Crig::Completion::ToolCall.new(
              Crig::Completion::CallId.new(Crig::Completion::LocalCallId.new),
              Crig::Completion::ToolFunction.new(name, arguments),
            ),
          ),
        )
        flush
      end

      # Extend the run `block` names, or open one: a fragment of another kind
      # ends the open run first.
      private def write(block : Crig::Operation::Block, fragment : String) : Nil
        begin
          @turn.run_item(@items, block, fragment)
        rescue error : Crig::ProviderError
          return error(error.report)
        end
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

      # End the reply as the provider ended it: closes the runs still open, then
      # sends the response the reply folds into under its origin.
      def finish(end_value : Crig::Operation::Finish) : Nil
        @turn.close_open(@items)
        flush

        reply = Crig::Wire::Reply.new(@origin.provider, @raw, @request_id)
        @raw = JSON::Any.new(nil)
        @request_id = nil
        turn = @turn
        @turn = Crig::Operation::Turn.new(@origin)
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

      # Send what the writer emitted, folding each event as it leaves.
      private def flush : Nil
        while item = @items.shift?
          # `item.event` is a nilable struct: test it by name, never `if event = …`.
          event = item.event
          @turn.absorb(event) unless event.nil?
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
      # `origin` names what the reply comes from; it is the stream's first item,
      # so a consumer that stops early still knows it (upstream
      # `Reply::written(origin, ...)`).
      def self.written(origin : Crig::Completion::Origin, &block : StreamWriter -> Nil) : self
        events = WriterStream::Events.new
        reply = stream(WriterStream.new(events))
        spawn { write_into(events, origin, block) }
        reply
      end

      # Run the writing block over `events`, then end the writing side: the reply's
      # stream stops when the block returns, not when its final item is delivered.
      #
      # The origin goes first, as upstream's sender-reserved slot sends it, so the
      # consumer sees where the reply is from before any of its parts.
      private def self.write_into(
        events : WriterStream::Events,
        origin : Crig::Completion::Origin,
        block : StreamWriter -> Nil,
      ) : Nil
        events.send(Crig::Streaming::Relayed.origin(origin))
        block.call(StreamWriter.new(events, origin))
      rescue SinkClosed
        # The consumer stopped pulling: upstream's dropped writing future.
      ensure
        events.close unless events.closed?
      end
    end
  end
end
