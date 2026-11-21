require "../spec_helper"

# A scripted peer for the Responses websocket session (port of upstream
# `tests/common/websocket_script.rs`).
#
# The session tests used to need a live local websocket server, a TLS-capable
# backend and a reactor to assert on protocol behaviour that involves none of
# those things. The session drives a `WebSocketConnection`, so the "server" here
# is a queue of frames.
#
# The script is expressed in *turns*, which is how the protocol works: each
# `response.create` the session writes releases the next turn's server frames, so
# an assertion about what the server received reads `Script#sent`.
module WebSocketScript
  # What a scripted connection does once its scripted frames run out.
  enum WhenDrained
    # End the stream, as a peer that hung up would: the session sees the close.
    EndStream
    # Never resolve, so an event timeout is the only way out — the in-memory
    # equivalent of a server that accepted the turn and went quiet.
    Stall
  end

  # A scripted connection: turns of JSON payloads, one released per write.
  class Script
    getter turns : Array(Array(String))
    getter sent : Array(String)
    property drained : WhenDrained
    property? closed : Bool

    def initialize(@turns : Array(Array(String)) = [] of Array(String))
      @sent = [] of String
      @closed = false
      @drained = WhenDrained::EndStream
      @holds_turns = false
    end

    # A single-turn script.
    def self.turn(frames : Array(String)) : self
      new([frames])
    end

    # A script that goes quiet instead of ending the stream when it runs out.
    def stalling : self
      @drained = WhenDrained::Stall
      self
    end

    # A script whose next turn's frames are held until the spec releases them
    # (upstream `serve_one_turn_after`'s release gate), so a frame can be
    # provably non-existent, or not-yet-read, when the spec asserts.
    def holding : self
      @holds_turns = true
      self
    end

    def holds_turns? : Bool
      @holds_turns
    end

    # The connection handle to hand to a session.
    def connection : ScriptedConnection
      ScriptedConnection.new(self)
    end
  end

  # The peer the session drives: it records what the session writes, answers each
  # write with the next turn's frames, and — when the script runs out — either
  # closes (a peer that hung up) or says nothing at all.
  class ScriptedConnection
    include Crig::Providers::OpenAI::WebSocketConnection

    @messages : Proc(String, Nil)?
    @closes : Proc(Int32, String, Nil)?

    @held : Array(String)?

    def initialize(@script : Script)
      @messages = nil
      @closes = nil
      @held = nil
      @released = false
    end

    def on_message(&block : String ->) : Nil
      @messages = block
    end

    def on_close(&block : Int32, String ->) : Nil
      @closes = block
    end

    # Nothing to read: the script answers a write, which is what a real
    # endpoint's reply to a `response.create` looks like.
    def run : Nil
    end

    # The frames the peer holds for the spec to release.
    getter? released : Bool

    def send(message : String) : Nil
      @script.sent << message
      if turn = @script.turns.shift?
        if @script.holds_turns?
          @held = turn
          return
        end
        deliver(turn)
      end
    end

    # Release the frames the peer held: they arrive with no read pending, as a
    # frame that the caller's abandoned read did not take off the socket.
    def release : Nil
      turn = @held
      return unless turn

      @held = nil
      @released = true
      deliver(turn)
    end

    private def deliver(turn : Array(String)) : Nil
      turn.each { |frame| @messages.try &.call(frame) }
      drain if @script.turns.empty? && @script.drained.end_stream?
    end

    def close : Nil
      @script.closed = true
      @closes.try &.call(1000, "")
    end

    # A peer that hung up: the session reads the turn's frames first (the channel
    # keeps order) and then the close.
    private def drain : Nil
      @closes.try &.call(1000, "")
    end
  end
end
