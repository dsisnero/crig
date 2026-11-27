module Crig
  module Completion
    struct Message
      enum Role
        User
        Assistant
        System
      end

      getter role : Role
      getter content : Array(UserContent | AssistantContent)
      getter id : String?
      getter origin : Origin?
      getter stop : StopReason?

      def initialize(@role : Role, @content : Array(UserContent | AssistantContent), @id : String? = nil, @origin : Origin? = nil, @stop : StopReason? = nil)
      end

      # Compatibility constructor for callers still building the pre-v0.42
      # non-empty wrapper. The canonical message contract is an ordered Array.
      def initialize(role : Role, content : Crig::OneOrMany(UserContent | AssistantContent), id : String? = nil)
        initialize(role, content.to_a, id)
      end

      # Whether a service replaying reasoning `issuers` issued has anything to
      # read in this message: false only for an assistant message whose every
      # part is reasoning none of them opens.
      def replays_to(issuers : Enumerable(Issuer)) : Bool
        return true unless @role.assistant?

        @content.any? do |part|
          content = part.as(AssistantContent)
          if content.kind.reasoning?
            if issuer = content.reasoning_issuer
              issuers.any?(&.accepts(issuer))
            else
              false
            end
          else
            true
          end
        end
      end

      def self.user(text : String) : self
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).one(UserContent.text(text)))
      end

      def self.system(text : String) : self
        new(Role::System, Crig::OneOrMany(UserContent | AssistantContent).one(UserContent.text(text)))
      end

      def self.user(content : UserContent) : self
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).one(content))
      end

      def self.user(contents : Array(UserContent)) : self
        mixed = contents.map(&.as(UserContent | AssistantContent))
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).many(mixed))
      end

      def self.user(contents : Crig::OneOrMany(UserContent)) : self
        new(Role::User, contents.map_one_or_many(&.as(UserContent | AssistantContent)))
      end

      def self.assistant(turn : AssistantMessage) : self
        new(Role::Assistant, turn.content.map(&.as(UserContent | AssistantContent)), origin: turn.origin, stop: turn.stop)
      end

      def assistant_turn : AssistantMessage?
        return unless @role.assistant?
        AssistantMessage.new(@content.map(&.as(AssistantContent)), @origin, @stop)
      end

      def self.assistant(text : String) : self
        new(Role::Assistant, Crig::OneOrMany(UserContent | AssistantContent).one(AssistantContent.text(text)))
      end

      def self.assistant_with_id(id : String, text : String) : self
        new(Role::Assistant, Crig::OneOrMany(UserContent | AssistantContent).one(AssistantContent.text(text)), id)
      end

      def self.tool_result(id : String, content : String) : self
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).one(
          UserContent.tool_result(id, Crig::OneOrMany(ToolResultContent).one(ToolResultContent.text(content)))
        ))
      end

      def self.tool_result_with_call_id(id : String, call_id : String?, content : String) : self
        result_content = Crig::OneOrMany(ToolResultContent).one(ToolResultContent.text(content))
        user_content = call_id ? UserContent.tool_result_with_call_id(id, call_id, result_content) : UserContent.tool_result(id, result_content)
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).one(user_content))
      end

      def self.from(text : Text) : self
        user(text.text)
      end

      def self.from(text : String) : self
        user(text)
      end

      def self.from(image : Image) : self
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).one(UserContent.new(UserContent::Kind::Image, image: image)))
      end

      def self.from(audio : Audio) : self
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).one(UserContent.new(UserContent::Kind::Audio, audio: audio)))
      end

      def self.from(document : Document) : self
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).one(UserContent.new(UserContent::Kind::Document, document: document)))
      end

      def self.from(content : UserContent) : self
        new(Role::User, Crig::OneOrMany(UserContent | AssistantContent).one(content))
      end

      def self.from(content : AssistantContent) : self
        new(Role::Assistant, Crig::OneOrMany(UserContent | AssistantContent).one(content))
      end

      def self.from(content : Crig::OneOrMany(UserContent)) : self
        new(Role::User, content.map_one_or_many(&.as(UserContent | AssistantContent)))
      end

      def self.from(content : Crig::OneOrMany(AssistantContent)) : self
        new(Role::Assistant, content.map_one_or_many(&.as(UserContent | AssistantContent)))
      end

      def self.from(tool_call : ToolCall) : self
        from(AssistantContent.new(AssistantContent::Kind::ToolCall, nil, tool_call))
      end

      def self.from(tool_result : ToolResult) : self
        from(UserContent.new(UserContent::Kind::ToolResult, tool_result: tool_result))
      end

      def self.from(tool_result_content : ToolResultContent) : self
        from(UserContent.new(
          UserContent::Kind::ToolResult,
          tool_result: ToolResult.new(Crig.generate_id, "tool_result", [tool_result_content]),
        ))
      end

      def rag_text : String?
        return unless @role.user? || @role.system?
        @content.each do |item|
          if item.is_a?(UserContent) && item.kind.text?
            text = item.text
            return text.text if text
          end
        end
        nil
      end

      # Role-tagged message storage with assistant origin/stop flattened beside
      # content (v0.44 completion/message.rs). Absent ids are omitted; retiring
      # the legacy non-null id goes with Phase 6's response/replay adoption.
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "role", @role.to_s.downcase
          case @role
          in .system?
            json.field "content", system_text
          in .assistant?
            if id = @id
              json.field "id", id
            end
            if origin = @origin
              json.field "origin", origin
            end
            if stop = @stop
              json.field "stop", stop
            end
            json.field "content" do
              write_content(json)
            end
          in .user?
            json.field "content" do
              write_content(json)
            end
          end
        end
      end

      # A message a host stored, in the shape `to_json` writes.
      def self.new(pull : JSON::PullParser)
        value = JSON::Any.new(pull)
        object = value.as_h? || raise MessageError.new("Message must be a JSON object")
        role = object["role"]?.try(&.as_s?) || raise MessageError.new("Message requires a role")

        case role
        when "system"
          system(object["content"]?.try(&.as_s?) ||
                 raise MessageError.new("System message requires content text"))
        when "user"
          new(
            Role::User,
            message_content(object, role).map do |item|
              UserContent.from_json(item.to_json).as(UserContent | AssistantContent)
            end,
          )
        when "assistant"
          new(
            Role::Assistant,
            message_content(object, role).map do |item|
              AssistantContent.from_json(item.to_json).as(UserContent | AssistantContent)
            end,
            object["id"]?.try(&.as_s?),
            object["origin"]?.try { |origin| Origin.from_json(origin.to_json) },
            object["stop"]?.try { |stop| StopReason.from_json(stop.to_json) },
          )
        else
          raise MessageError.new("Unknown message role: #{role}")
        end
      end

      private def write_content(json : JSON::Builder) : Nil
        json.array do
          @content.each do |part|
            case part
            in UserContent      then part.to_json(json)
            in AssistantContent then part.to_json(json)
            end
          end
        end
      end

      # The text a system message states. Upstream stores a system message's
      # content as one string, so a system message holding anything else is a
      # message that shape cannot carry.
      private def system_text : String
        part = @content.first?
        text = part.try { |item| item.as?(UserContent).try(&.text) }
        if @content.size == 1 && text
          text.text
        else
          raise MessageError.new("A system message stores exactly one text")
        end
      end

      private def self.message_content(object : Hash(String, JSON::Any), role : String) : Array(JSON::Any)
        object["content"]?.try(&.as_a?) ||
          raise MessageError.new("A #{role} message requires an array of content")
      end
    end
  end
end
