module Crig::Providers::Anthropic::Wire
  # System placement and conversation state of a prepared Messages history.
  class MessagesHistory
    alias C = Crig::Completion

    def self.split(history : Array(C::Message), mid : Bool) : {Array(JSON::Any), Array(C::Message)}
      system = [] of JSON::Any
      remaining = [] of C::Message
      deferred = [] of String
      lead = history.take_while(&.role.system?).size
      history.each_with_index do |message, index|
        if message.role.system?
          content = message.rag_text || ""
          next if content.empty?
          if index < lead
            system << MessagesContent.text(content)
          elsif mid && valid?(history, index)
            remaining << message
          elsif mid && index > 0 && ((index + 1)...history.size).any? { |slot| slot?(history, slot) }
            deferred << content
          else
            system << MessagesContent.text(content)
          end
        else
          remaining << message
          if !deferred.empty? && slot?(history, index)
            remaining << C::Message.system(deferred.join("\n\n"))
            deferred.clear
          end
        end
      end
      {system, remaining}
    end

    private def self.slot?(history : Array(C::Message), index : Int32) : Bool
      history[index].role.user? && history[(index + 1)..].find { |message| !message.role.system? }.try(&.role.assistant?) != false
    end

    private def self.valid?(history : Array(C::Message), index : Int32) : Bool
      before = history[...index].reverse.find { |message| !message.role.system? }
      after = history[(index + 1)..].find { |message| !message.role.system? }
      follows = if before.try(&.role.user?)
                  true
                elsif turn = before.try(&.assistant_turn)
                  block = turn.content.reverse.find { |part| part.opaque.try(&.kind) != "container" }
                  block.try(&.opaque).try(&.kind).try(&.ends_with?("_tool_result")) || false
                else
                  false
                end
      follows && after.try(&.role.assistant?) != false
    end

    def self.container(history : Array(C::Message)) : String?
      history.reverse_each do |message|
        if turn = message.assistant_turn
          turn.content.reverse_each do |block|
            if opaque = block.opaque
              next unless opaque.kind == "container"
              if id = opaque.item.as_h?.try(&.["container"]?).try(&.as_h?).try(&.["id"]?).try(&.as_s?)
                return id
              end
            end
          end
        end
      end
      nil
    end
  end
end
