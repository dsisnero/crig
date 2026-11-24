module Crig
  module Catalog
    # Model facts the encoders read that no portable field holds (upstream
    # `catalog::Compat`, from the built-in data's `rig` object). Each defaults to
    # `false` or `nil`, which is what a model the field does not concern has.
    #
    # For rig's own crates; not covered by semver.
    struct Compat
      # The field an OpenAI Chat Completions assistant message must carry its
      # reasoning under, such as `reasoning_content`.
      getter reasoning_field : String?
      # Anthropic: an effort level goes with `thinking: {"type": "adaptive"}`.
      getter? adaptive_thinking : Bool
      # Anthropic: the `thinking.type` that turns reasoning off, where it is not
      # `disabled`.
      getter thinking_off : String?
      # Anthropic: the model takes `role: "system"` inside `messages`.
      getter? mid_conversation_system : Bool
      # Anthropic: the model answers a forced `tool_choice` with an error.
      getter? rejects_forced_tool_choice : Bool
      # Anthropic: the model binds its thinking to the request's tools and system
      # prompt.
      getter? binds_context : Bool
      # OpenAI: the prompt cache takes `prompt_cache_options`, not
      # `prompt_cache_retention`.
      getter? prompt_cache_options : Bool
      # OpenAI: Chat Completions takes the model's tools only while its reasoning
      # is off.
      getter? chat_tools_need_reasoning_off : Bool

      def initialize(
        @reasoning_field : String? = nil,
        @adaptive_thinking : Bool = false,
        @thinking_off : String? = nil,
        @mid_conversation_system : Bool = false,
        @rejects_forced_tool_choice : Bool = false,
        @binds_context : Bool = false,
        @prompt_cache_options : Bool = false,
        @chat_tools_need_reasoning_off : Bool = false,
      )
      end
    end
  end
end
