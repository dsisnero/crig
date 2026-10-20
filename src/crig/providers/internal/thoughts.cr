require "../../completion"
require "../../operation/seal"
require "../../streaming/event"

module Crig
  module Providers
    module Internal
      # Reasoning a boundary-less wire streams (upstream
      # `providers::internal::thoughts::Thoughts`, #2538): fragments extend one
      # part until text or a tool call interleaves, and the wire's signature
      # closes it.
      #
      # The writer is duck-typed (`W`) so the accumulator carries no operation
      # parameters; only a completion writer offers the methods it calls.
      class Thoughts
        @slot : Int32?

        def initialize
          @slot = nil
          @open = false
          @signed = false
        end

        # Whether fragments still extend the current part.
        def open? : Bool
          @open
        end

        # Whether the last part closed with the wire's own signature.
        def signed? : Bool
          @signed
        end

        # A reasoning fragment: extends the open part, or starts a new one
        # after output interleaved the last.
        def fragment(writer : W, text : String) : Nil forall W
          return if text.empty?

          unless @open
            close(writer, nil)
            @slot = writer.open_reasoning
            @open = true
            @signed = false
          end
          if slot = @slot
            writer.write_reasoning(slot, text)
          end
        end

        # The wire's signature for the reasoning so far: it closes the part it
        # signs, or stands as a part of its own when nothing unsigned is left.
        def signature(writer : W, signature : String) : Nil forall W
          if @slot
            close(writer, signature)
            return
          end

          @signed = true
          writer.reasoning_block(
            Crig::Completion::Reasoning.new(
              [Crig::Completion::ReasoningContent.text("", signature)],
            ),
          )
        end

        # Output interleaved: later fragments are a new part.
        def boundary : Nil
          @open = false
        end

        # Close the current part, signed with `signature` when the wire sent
        # one.
        def close(writer : W, signature : String?) : Nil forall W
          if slot = @slot
            @slot = nil
            @signed = !signature.nil?
            writer.end_reasoning(slot, Crig::Operation::Seal.new(signature: signature))
          end
          @open = false
        end
      end
    end
  end
end
