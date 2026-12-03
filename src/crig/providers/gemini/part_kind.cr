require "base64"

module Crig::Providers::Gemini
  struct PartKind
    enum Kind
      Text
      InlineData
      FunctionCall
      FunctionResponse
      FileData
      ExecutableCode
      CodeExecutionResult
    end

    getter kind : Kind
    getter text : String?
    getter inline_data : Blob?
    getter function_call : FunctionCall?
    getter function_response : FunctionResponse?
    getter file_data : FileData?
    getter executable_code : ExecutableCode?
    getter code_execution_result : CodeExecutionResult?

    def initialize(
      @kind : Kind,
      @text : String? = nil,
      @inline_data : Blob? = nil,
      @function_call : FunctionCall? = nil,
      @function_response : FunctionResponse? = nil,
      @file_data : FileData? = nil,
      @executable_code : ExecutableCode? = nil,
      @code_execution_result : CodeExecutionResult? = nil,
    )
    end

    def self.text(text : String) : self
      new(Kind::Text, text: text)
    end

    def self.inline_data(blob : Blob) : self
      new(Kind::InlineData, inline_data: blob)
    end

    def self.function_call(function_call : FunctionCall) : self
      new(Kind::FunctionCall, function_call: function_call)
    end

    def self.function_response(function_response : FunctionResponse) : self
      new(Kind::FunctionResponse, function_response: function_response)
    end

    def self.file_data(file_data : FileData) : self
      new(Kind::FileData, file_data: file_data)
    end

    def self.executable_code(executable_code : ExecutableCode) : self
      new(Kind::ExecutableCode, executable_code: executable_code)
    end

    def self.code_execution_result(code_execution_result : CodeExecutionResult) : self
      new(Kind::CodeExecutionResult, code_execution_result: code_execution_result)
    end

    def to_json(json : JSON::Builder) : Nil
      case @kind
      in .text?
        json.field "text", @text
      in .inline_data?
        json.field "inlineData", @inline_data
      in .function_call?
        json.field "functionCall", @function_call
      in .function_response?
        json.field "functionResponse", @function_response
      in .file_data?
        json.field "fileData", @file_data
      in .executable_code?
        json.field "executableCode", @executable_code
      in .code_execution_result?
        json.field "codeExecutionResult", @code_execution_result
      end
    end

    # ameba:disable Metrics/CyclomaticComplexity
    def self.new(pull : JSON::PullParser)
      kind = nil
      text = nil
      inline_data = nil
      function_call = nil
      function_response = nil
      file_data = nil
      executable_code = nil
      code_execution_result = nil

      pull.read_begin_object
      until pull.kind.end_object?
        key = pull.read_object_key
        case key
        when "text"
          kind = Kind::Text
          text = pull.read_string
        when "inlineData"
          kind = Kind::InlineData
          inline_data = Blob.new(pull)
        when "functionCall"
          kind = Kind::FunctionCall
          function_call = FunctionCall.new(pull)
        when "functionResponse"
          kind = Kind::FunctionResponse
          function_response = FunctionResponse.new(pull)
        when "fileData"
          kind = Kind::FileData
          file_data = FileData.new(pull)
        when "executableCode"
          kind = Kind::ExecutableCode
          executable_code = ExecutableCode.new(pull)
        when "codeExecutionResult"
          kind = Kind::CodeExecutionResult
          code_execution_result = CodeExecutionResult.new(pull)
        else
          pull.skip
        end
      end
      pull.read_end_object

      case kind
      when Kind::Text
        text(text || "")
      when Kind::InlineData
        inline_data(inline_data.as(Blob))
      when Kind::FunctionCall
        function_call(function_call.as(FunctionCall))
      when Kind::FunctionResponse
        function_response(function_response.as(FunctionResponse))
      when Kind::FileData
        file_data(file_data.as(FileData))
      when Kind::ExecutableCode
        executable_code(executable_code.as(ExecutableCode))
      when Kind::CodeExecutionResult
        code_execution_result(code_execution_result.as(CodeExecutionResult))
      else
        raise Crig::ProviderError.response("Unknown Gemini part kind")
      end
    end
    # ameba:enable Metrics/CyclomaticComplexity
  end
end
