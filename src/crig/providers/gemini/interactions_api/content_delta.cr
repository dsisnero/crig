require "json"
require "./frame_fields"

module Crig
  module Providers
    module Gemini
      module Interactions
        # Text a `step.delta` streams (upstream `TextDelta`): the fragment and
        # the citations it carries, both optional because a delta may restate
        # only one of them.
        struct TextDelta
          include JSON::Serializable

          getter text : String?
          getter annotations : Array(Annotation)?

          def initialize(@text : String? = nil, @annotations : Array(Annotation)? = nil)
          end
        end

        # A thought summary restated one item at a time.
        struct ThoughtSummaryDelta
          include JSON::Serializable

          getter content : ThoughtSummaryContent

          def initialize(@content : ThoughtSummaryContent)
          end
        end

        # A thought signature on its own: it must survive even when no summary
        # text streamed.
        struct ThoughtSignatureDelta
          include JSON::Serializable

          getter signature : String

          def initialize(@signature : String)
          end
        end

        # Raw JSON argument fragment for the function call at the enclosing step
        # index. It is not valid JSON on its own: the fragments of one call
        # concatenate into the call's arguments.
        struct ArgumentsDelta
          include JSON::Serializable

          getter arguments : String?

          def initialize(@arguments : String? = nil)
          end
        end

        # A tagged content delta (upstream `ContentDelta`): a whole content item,
        # or one of the four fragment kinds (`text`, `arguments_delta`,
        # `thought_summary`, `thought_signature`).
        #
        # Every kind but the fragments carries the same payload a `Content` item
        # of that kind does, so the port stores the item's payload and reads its
        # kind rather than restating each content type.
        struct ContentDelta
          enum Kind
            Text
            Image
            Audio
            Document
            Video
            ThoughtSummary
            ThoughtSignature
            FunctionCall
            ArgumentsDelta
            FunctionResult
            CodeExecutionCall
            CodeExecutionResult
            UrlContextCall
            UrlContextResult
            GoogleSearchCall
            GoogleSearchResult
            McpServerToolCall
            McpServerToolResult
            FileSearchResult
          end

          getter kind : Kind
          getter text : TextDelta?
          getter image : ImageContent?
          getter audio : AudioContent?
          getter document : DocumentContent?
          getter video : VideoContent?
          getter thought_summary : ThoughtSummaryDelta?
          getter thought_signature : ThoughtSignatureDelta?
          getter function_call : FunctionCallContent?
          getter arguments_delta : ArgumentsDelta?
          getter function_result : FunctionResultContent?
          getter code_execution_call : CodeExecutionCallContent?
          getter code_execution_result : CodeExecutionResultContent?
          getter url_context_call : UrlContextCallContent?
          getter url_context_result : UrlContextResultContent?
          getter google_search_call : GoogleSearchCallContent?
          getter google_search_result : GoogleSearchResultContent?
          getter mcp_server_tool_call : McpServerToolCallContent?
          getter mcp_server_tool_result : McpServerToolResultContent?
          getter file_search_result : FileSearchResultContent?

          def initialize(
            @kind : Kind,
            @text : TextDelta? = nil,
            @image : ImageContent? = nil,
            @audio : AudioContent? = nil,
            @document : DocumentContent? = nil,
            @video : VideoContent? = nil,
            @thought_summary : ThoughtSummaryDelta? = nil,
            @thought_signature : ThoughtSignatureDelta? = nil,
            @function_call : FunctionCallContent? = nil,
            @arguments_delta : ArgumentsDelta? = nil,
            @function_result : FunctionResultContent? = nil,
            @code_execution_call : CodeExecutionCallContent? = nil,
            @code_execution_result : CodeExecutionResultContent? = nil,
            @url_context_call : UrlContextCallContent? = nil,
            @url_context_result : UrlContextResultContent? = nil,
            @google_search_call : GoogleSearchCallContent? = nil,
            @google_search_result : GoogleSearchResultContent? = nil,
            @mcp_server_tool_call : McpServerToolCallContent? = nil,
            @mcp_server_tool_result : McpServerToolResultContent? = nil,
            @file_search_result : FileSearchResultContent? = nil,
          )
          end

          # This delta as one tagged object (`#[serde(tag = "type")]` on
          # upstream's `ContentDelta`).
          def to_json(json : JSON::Builder) : Nil
            json.object do
              case @kind
              in .text?
                write_tagged(json, "text", @text.as(TextDelta))
              in .image?
                write_tagged(json, "image", @image.as(ImageContent))
              in .audio?
                write_tagged(json, "audio", @audio.as(AudioContent))
              in .document?
                write_tagged(json, "document", @document.as(DocumentContent))
              in .video?
                write_tagged(json, "video", @video.as(VideoContent))
              in .thought_summary?
                write_tagged(json, "thought_summary", @thought_summary.as(ThoughtSummaryDelta))
              in .thought_signature?
                write_tagged(json, "thought_signature", @thought_signature.as(ThoughtSignatureDelta))
              in .function_call?
                write_tagged(json, "function_call", @function_call.as(FunctionCallContent))
              in .arguments_delta?
                write_tagged(json, "arguments_delta", @arguments_delta.as(ArgumentsDelta))
              in .function_result?
                write_tagged(json, "function_result", @function_result.as(FunctionResultContent))
              in .code_execution_call?
                write_tagged(json, "code_execution_call", @code_execution_call.as(CodeExecutionCallContent))
              in .code_execution_result?
                write_tagged(json, "code_execution_result", @code_execution_result.as(CodeExecutionResultContent))
              in .url_context_call?
                write_tagged(json, "url_context_call", @url_context_call.as(UrlContextCallContent))
              in .url_context_result?
                write_tagged(json, "url_context_result", @url_context_result.as(UrlContextResultContent))
              in .google_search_call?
                write_tagged(json, "google_search_call", @google_search_call.as(GoogleSearchCallContent))
              in .google_search_result?
                write_tagged(json, "google_search_result", @google_search_result.as(GoogleSearchResultContent))
              in .mcp_server_tool_call?
                write_tagged(json, "mcp_server_tool_call", @mcp_server_tool_call.as(McpServerToolCallContent))
              in .mcp_server_tool_result?
                write_tagged(json, "mcp_server_tool_result", @mcp_server_tool_result.as(McpServerToolResultContent))
              in .file_search_result?
                write_tagged(json, "file_search_result", @file_search_result.as(FileSearchResultContent))
              end
            end
          end

          private def write_tagged(json : JSON::Builder, type : String, content : JSON::Serializable) : Nil
            json.field "type", type
            JSON.parse(content.to_json).as_h.each do |key, value|
              json.field key do
                value.to_json(json)
              end
            end
          end

          # ameba:disable Metrics/CyclomaticComplexity
          def self.new(pull : JSON::PullParser)
            value = JSON::Any.new(pull)
            type = InteractionFrameFields.required_string(value.as_h, "type")
            case type
            when "text"                   then new(Kind::Text, text: TextDelta.from_json(value.to_json))
            when "image"                  then new(Kind::Image, image: ImageContent.from_json(value.to_json))
            when "audio"                  then new(Kind::Audio, audio: AudioContent.from_json(value.to_json))
            when "document"               then new(Kind::Document, document: DocumentContent.from_json(value.to_json))
            when "video"                  then new(Kind::Video, video: VideoContent.from_json(value.to_json))
            when "thought_summary"        then new(Kind::ThoughtSummary, thought_summary: ThoughtSummaryDelta.from_json(value.to_json))
            when "thought_signature"      then new(Kind::ThoughtSignature, thought_signature: ThoughtSignatureDelta.from_json(value.to_json))
            when "function_call"          then new(Kind::FunctionCall, function_call: FunctionCallContent.from_json(value.to_json))
            when "arguments_delta"        then new(Kind::ArgumentsDelta, arguments_delta: ArgumentsDelta.from_json(value.to_json))
            when "function_result"        then new(Kind::FunctionResult, function_result: FunctionResultContent.from_json(value.to_json))
            when "code_execution_call"    then new(Kind::CodeExecutionCall, code_execution_call: CodeExecutionCallContent.from_json(value.to_json))
            when "code_execution_result"  then new(Kind::CodeExecutionResult, code_execution_result: CodeExecutionResultContent.from_json(value.to_json))
            when "url_context_call"       then new(Kind::UrlContextCall, url_context_call: UrlContextCallContent.from_json(value.to_json))
            when "url_context_result"     then new(Kind::UrlContextResult, url_context_result: UrlContextResultContent.from_json(value.to_json))
            when "google_search_call"     then new(Kind::GoogleSearchCall, google_search_call: GoogleSearchCallContent.from_json(value.to_json))
            when "google_search_result"   then new(Kind::GoogleSearchResult, google_search_result: GoogleSearchResultContent.from_json(value.to_json))
            when "mcp_server_tool_call"   then new(Kind::McpServerToolCall, mcp_server_tool_call: McpServerToolCallContent.from_json(value.to_json))
            when "mcp_server_tool_result" then new(Kind::McpServerToolResult, mcp_server_tool_result: McpServerToolResultContent.from_json(value.to_json))
            when "file_search_result"     then new(Kind::FileSearchResult, file_search_result: FileSearchResultContent.from_json(value.to_json))
            else
              # A recognized frame that fails its decode is corrupt, never
              # skippable: the parser's failure is what the classifier reads.
              raise JSON::ParseException.new("Unknown Gemini interactions content delta type: #{type}", 0, 0)
            end
          end
          # ameba:enable Metrics/CyclomaticComplexity
        end
      end
    end
  end
end
