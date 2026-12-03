module Crig
  module Providers
    module Gemini
      # Legacy Interactions raw-item envelope; retired with that API family (6B.5).
      GEMINI_RAW_CONTENT_KEY = "gemini_content"

      # The parts every Gemini wire writes the same way (upstream
      # `providers/gemini/streaming.rs::shared_parts`, #2538).
      module InteractionParts
        # Write a whole function call. An id-less call gets an id rig issues,
        # never a fabricated provider id, even when it shares a tool name; a
        # nameless one is dropped.
        #
        # A single-identifier wire states the id it was given as the provider's
        # `call_id` and leaves `item_id` empty: filling both would fabricate a
        # dual identity. The `wire_id` is the provider's own (`fc_…`), never the
        # id rig issued.
        def self.function_call(
          writer : W,
          name : String,
          args : JSON::Any,
          wire_id : String?,
          signature : String?,
        ) : Nil forall W
          return if name.empty?

          writer.tool_call(
            Crig::Completion::ToolCall.new(
              wire_id || "",
              Crig::Completion::ToolFunction.new(name, args),
              signature: signature,
              provider: wire_id.try { |id| Crig::Completion::ProviderCallId.new(id) },
            ),
          )
        end
      end
    end
  end
end
