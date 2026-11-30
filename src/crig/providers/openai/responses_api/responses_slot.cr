module Crig::Providers::OpenAI
  # One item of the Responses stream, separate from its provider output index.
  class ResponsesSlot
    enum Kind
      Message
      Reasoning
      Call
      Opaque
    end

    getter at : UInt64
    getter kind : Kind
    property id : String?
    property? open : Bool = true
    property text : String = ""
    property field : String? = nil
    property part : UInt64 = 0_u64
    property arguments : String
    property sent : String = ""
    getter? custom : Bool
    getter? named : Bool
    getter? titled : Bool

    def initialize(@at : UInt64, item : JSON::Any)
      @kind = self.class.kind_of(item)
      @id = ResponsesNative.id(item)
      @custom = ResponsesNative.str(item, "type") == "custom_tool_call"
      @arguments = ResponsesNative.str(item, @custom ? "input" : "arguments") || ""
      @named = ResponsesNative.str(item, "call_id").try { |id| !id.empty? } || false
      @titled = ResponsesNative.str(item, "name").try { |name| !name.empty? } || false
    end

    def self.kind_of(item : JSON::Any) : Kind
      case ResponsesNative.str(item, "type")
      when "message"                           then Kind::Message
      when "reasoning"                         then Kind::Reasoning
      when "function_call", "custom_tool_call" then Kind::Call
      else                                          Kind::Opaque
      end
    end

    def streamed_arguments : String
      @custom ? {"input" => @arguments}.to_json : @arguments
    end

    def send(writer : ResponsesWriter) : Nil
      return if @arguments.empty?
      streamed = if @custom
                   quoted = @arguments.to_json
                   %({"input":#{quoted.byte_slice(0, quoted.bytesize - 1)})
                 else
                   @arguments
                 end
      return unless streamed.starts_with?(@sent)
      rest = streamed.byte_slice(@sent.bytesize, streamed.bytesize - @sent.bytesize)
      return if rest.empty?
      writer.fragment(@at, Crig::Operation::CallFragment.new(arguments: rest))
      @sent = streamed
    end

    def remainder(arguments : String, writer : ResponsesWriter) : String
      rest = if arguments.starts_with?(@sent)
               arguments.byte_slice(@sent.bytesize, arguments.bytesize - @sent.bytesize)
             else
               writer.restate(@at, arguments)
               ""
             end
      @sent = arguments
      rest
    end

    def flush(writer : ResponsesWriter) : Nil
      writer.fragment(@at, Crig::Operation::CallFragment.new(arguments: remainder(streamed_arguments, writer)))
    end
  end
end
