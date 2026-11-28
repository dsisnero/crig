module Crig::Completion::History
  class Adapter
    @model : String
    @accepts : Accepts
    @ids : Renamed
    @assistant : AssistantAdapter
    @media : MediaAdapter

    def initialize(@target : ReplayTarget, @request : Request)
      @model = @request.model || @target.model
      @accepts = @target.accepts(@model)
      @accepts.tools = @accepts.tools? && @request.tools?
      @ids = Renamed.new
      context = @target.binds_context?(@model) ? @request.context : nil
      @assistant = AssistantAdapter.new(@target, @model, context, @accepts, @ids)
      @media = MediaAdapter.new(@target, @model, @accepts)
    end

    def adapt(history : Array(Message)) : Array(Message)
      hosted = @assistant.hosted_pairs(history)
      last_turn = history.rindex(&.role.assistant?)
      shaped = [] of Message?
      history.each_with_index do |message, position|
        case message.role
        in .system?
          shaped << message unless message.rag_text.try(&.strip.empty?)
        in .user?
          shaped.concat(@media.user(message.content.map(&.as(UserContent)), @ids).map(&.as(Message?)))
        in .assistant?
          turn = message.assistant_turn || raise MessageError.new("Missing assistant turn")
          last = position == last_turn && (turn.content.any?(&.kind.tool_call?) || history[(position + 1)..].all?(&.role.system?))
          here = hosted.select { |pair_position| pair_position[0] == position }.map(&.[1]).to_set
          adapted = @assistant.adapt(turn, here, last)
          parts = adapted.content.map do |block|
            if (image = block.image) && image.native.nil?
              @media.assistant_image(image)
            else
              block
            end
          end
          emptied = !turn.content.empty? && !parts.any? { |block| @target.sends_alone?(block) }
          shaped << (emptied ? nil : Message.assistant(adapted.with_content(parts)))
        end
      end
      history = MessagePolicy.users(CallPairer.new(@request.stored?, @accepts.tools?).adapt(shaped))
      history = tools_as_text(history) unless @accepts.tools?
      MessagePolicy.apply(history, @target, @model, @request.stored?)
    end

    private def tools_as_text(history : Array(Message)) : Array(Message)
      shaped = history.map do |message|
        case message.role
        in .assistant?
          turn = message.assistant_turn || raise MessageError.new("Missing turn")
          parts = turn.content.map do |block|
            if call = block.tool_call
              AssistantContent.text("[called tool #{call.function.name} with #{Crig::JSONUtils.to_canonical_string(call.function.arguments)}]")
            else
              block
            end
          end
          Message.assistant(turn.with_content(parts))
        in .user?
          parts = message.content.map do |part|
            content = part.as(UserContent)
            if result = content.tool_result
              text = result.content.map do |output|
                case output.kind
                in .text?  then output.text.try(&.text) || ""
                in .json?  then output.json_value.try(&.to_json) || "null"
                in .image? then TOOL_IMAGE_OMITTED
                end
              end.join('\n')
              UserContent.text("[tool #{result.name} #{result.error? ? "error" : "result"}] #{text}")
            else
              content
            end
          end
          Message.user(parts)
        in .system?
          message
        end
      end
      MessagePolicy.users(shaped)
    end
  end
end
