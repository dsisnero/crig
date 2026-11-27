module Crig
  module Completion
    # The message helpers upstream exposes beside the message types (upstream
    # `completion/message.rs`): a writer assembles a turn's parts in one order,
    # a streamed choice is regrouped the same way, and the results of several
    # calls are one user turn.
    #
    # They live here rather than in `message.cr` so the message types and the
    # helpers that assemble them stay separate concerns.
    struct Message
      # `reasoning`, then `text`, then `trailing`, in the order given (upstream
      # `ordered_assistant_content`): a writer appends each kind as it closes,
      # and the turn it produces reads reasoning-first whatever order the
      # provider streamed them in.
      def self.ordered_assistant_content(
        reasoning : Enumerable(AssistantContent),
        text : Enumerable(AssistantContent),
        trailing : Enumerable(AssistantContent),
      ) : Array(AssistantContent)
        reasoning.to_a + text.to_a + trailing.to_a
      end

      # A streamed choice regrouped as reasoning, text, tool calls, then images,
      # preserving order within each group (upstream
      # `canonical_streamed_choice`). A choice with no reasoning and no tool call
      # is already canonical, so it is returned as the stream sent it.
      def self.canonical_streamed_choice(
        choice : Array(AssistantContent),
      ) : Array(AssistantContent)
        return choice unless choice.any? { |part| part.kind.reasoning? || part.kind.tool_call? }

        reasoning = [] of AssistantContent
        text = [] of AssistantContent
        calls = [] of AssistantContent
        images = [] of AssistantContent
        choice.each do |part|
          case part.kind
          in .reasoning? then reasoning << part
          in .text?      then text << part
          in .tool_call? then calls << part
          in .image?     then images << part
          in .opaque?
            images << part
          end
        end

        ordered_assistant_content(reasoning, text, calls + images)
      end

      # One user turn carrying `results`, in order (upstream
      # `Message::tool_results`): the turn that answers several calls at once.
      def self.tool_results(results : Enumerable(ToolResult)) : self
        contents = results.map do |result|
          UserContent.new(UserContent::Kind::ToolResult, tool_result: result)
            .as(UserContent | AssistantContent)
        end
        new(Role::User, contents)
      end
    end
  end
end
