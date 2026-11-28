module Crig::Completion::History
  module MessagePolicy
    def self.users(history : Array(Message)) : Array(Message)
      merged = [] of Message
      history.each do |message|
        previous = merged.last?
        if previous && previous.role.user? && message.role.user? && !previous.content.empty? && !message.content.empty?
          merged[-1] = Message.new(Message::Role::User, previous.content + message.content)
        else
          merged << message
        end
      end
      merged
    end

    def self.apply(history : Array(Message), target : ReplayTarget, model : String, stored : Bool) : Array(Message)
      case target.later_system(model)
      in .in_place?
      in .leading?
        if history.skip_while(&.role.system?).any?(&.role.system?)
          system, rest = history.partition(&.role.system?)
          prompt = system.compact_map(&.rag_text).join("\n\n")
          history = (prompt.empty? ? [] of Message : [Message.system(prompt)]) + users(rest)
        end
      in .user_text?
        leading = true
        history = users(history.map do |message|
          if message.role.system? && !leading
            Message.user(message.rag_text || "")
          else
            leading &&= message.role.system?
            message
          end
        end)
      end
      if target.starts_with_user? && !stored
        history = from_first_user(history)
      end

      target.alternates_roles? ? alternate(history) : history
    end

    private def self.from_first_user(history : Array(Message)) : Array(Message)
      lead = history.take_while(&.role.system?).size
      while (turn = history[lead]?) && turn.role.assistant?
        calls = turn.content.compact_map { |part| part.as(AssistantContent).tool_call.try(&.id) }.to_set
        history.delete_at(lead)
        if (user = history[lead]?) && user.role.user?
          content = user.content.reject do |part|
            result = part.as(UserContent).tool_result
            result && calls.includes?(result.call)
          end
          content.empty? ? history.delete_at(lead) : (history[lead] = Message.new(Message::Role::User, content))
        end
      end
      history
    end

    private def self.alternate(history : Array(Message)) : Array(Message)
      result = [] of Message
      held = [] of Message
      history.each do |message|
        previous = result.last?
        if message.role.system? && result.any? { |entry| !entry.role.system? }
          held << message
        elsif previous && message.role.user? && previous.role.user?
          result[-1] = Message.new(Message::Role::User, previous.content + message.content)
        elsif previous && message.role.assistant? && previous.role.assistant?
          origin = previous.origin == message.origin ? previous.origin : nil
          result[-1] = Message.new(Message::Role::Assistant, previous.content + message.content, origin: origin, stop: message.stop)
        else
          result.concat(held)
          held.clear
          result << message
        end
      end
      result.concat(held)
    end
  end
end
