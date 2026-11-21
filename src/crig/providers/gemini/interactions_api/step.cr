require "json"
require "../../../completion/message"
require "../../../providers/internal/wire_ids"

module Crig
  module Providers
    module Gemini
      module Interactions
        # One step of an interaction (upstream `interactions_api::Step`, #2538):
        # the item the wire accepts back as input and the item it answers with.
        #
        # A step is tagged like a content item, except for the two grouped kinds
        # (`user_input`/`model_output`) which carry a whole run of contents: a
        # message is a step per call, result or thought, with its text and media
        # left grouped where they appeared. Every other kind wraps exactly one
        # content item, so the port stores that item and reads its kind, rather
        # than restating each content type.
        struct Step
          enum Kind
            UserInput
            ModelOutput
            Thought
            FunctionCall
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
          # The contents a grouped step carries; empty for every other kind.
          getter content : Array(Content)
          # The one item a wrapping step carries; nil for a grouped step.
          getter item : Content?

          def initialize(@kind : Kind, @content : Array(Content) = [] of Content, @item : Content? = nil)
          end

          def self.user_input(content : Array(Content)) : self
            new(Kind::UserInput, content)
          end

          def self.model_output(content : Array(Content)) : self
            new(Kind::ModelOutput, content)
          end

          def self.thought(content : ThoughtContent) : self
            new(Kind::Thought, item: Content.thought(content))
          end

          def self.function_call(content : FunctionCallContent) : self
            new(Kind::FunctionCall, item: Content.function_call(content))
          end

          def self.function_result(content : FunctionResultContent) : self
            new(Kind::FunctionResult, item: Content.function_result(content))
          end

          def self.code_execution_call(content : CodeExecutionCallContent) : self
            new(Kind::CodeExecutionCall, item: Content.code_execution_call(content))
          end

          def self.code_execution_result(content : CodeExecutionResultContent) : self
            new(Kind::CodeExecutionResult, item: Content.code_execution_result(content))
          end

          def self.url_context_call(content : UrlContextCallContent) : self
            new(Kind::UrlContextCall, item: Content.url_context_call(content))
          end

          def self.url_context_result(content : UrlContextResultContent) : self
            new(Kind::UrlContextResult, item: Content.url_context_result(content))
          end

          def self.google_search_call(content : GoogleSearchCallContent) : self
            new(Kind::GoogleSearchCall, item: Content.google_search_call(content))
          end

          def self.google_search_result(content : GoogleSearchResultContent) : self
            new(Kind::GoogleSearchResult, item: Content.google_search_result(content))
          end

          def self.mcp_server_tool_call(content : McpServerToolCallContent) : self
            new(Kind::McpServerToolCall, item: Content.mcp_server_tool_call(content))
          end

          def self.mcp_server_tool_result(content : McpServerToolResultContent) : self
            new(Kind::McpServerToolResult, item: Content.mcp_server_tool_result(content))
          end

          def self.file_search_result(content : FileSearchResultContent) : self
            new(Kind::FileSearchResult, item: Content.file_search_result(content))
          end

          # The step stating this content item on its own, for the kinds that are
          # a step of their own (upstream `Step::split`'s "own" arm).
          def self.from_content(content : Content) : self
            kind = case content.kind
                   in .text?, .image?, .audio?, .document?, .video?
                     raise Crig::ProviderError.response("Gemini interaction content of kind #{content.kind} is grouped, not a step")
                   in .thought?                then Kind::Thought
                   in .function_call?          then Kind::FunctionCall
                   in .function_result?        then Kind::FunctionResult
                   in .code_execution_call?    then Kind::CodeExecutionCall
                   in .code_execution_result?  then Kind::CodeExecutionResult
                   in .url_context_call?       then Kind::UrlContextCall
                   in .url_context_result?     then Kind::UrlContextResult
                   in .google_search_call?     then Kind::GoogleSearchCall
                   in .google_search_result?   then Kind::GoogleSearchResult
                   in .mcp_server_tool_call?   then Kind::McpServerToolCall
                   in .mcp_server_tool_result? then Kind::McpServerToolResult
                   in .file_search_result?     then Kind::FileSearchResult
                   end
            new(kind, item: content)
          end

          # The contents this step contributes to the interaction's outputs
          # (upstream `Step::output_contents`): nothing for an input, the group
          # for a model output, and the wrapped item otherwise.
          def output_contents : Array(Content)
            if @kind.user_input?
              [] of Content
            elsif @kind.model_output?
              @content
            else
              [@item.as(Content)]
            end
          end

          # The ordered steps a history message converts to (upstream
          # `Step::from_message`): calls, results and thoughts are steps of their
          # own, while adjacent text and media stay grouped in the message's kind
          # of step.
          def self.from_message(message : Crig::Completion::Message) : Array(Step)
            case message.role
            in .system?
              contents = message.content.map do |content|
                Content.from_user_content(content.as(Crig::Completion::UserContent))
              end
              [user_input(contents)]
            in .user?
              contents = message.content.map do |content|
                Content.from_user_content(content.as(Crig::Completion::UserContent))
              end
              split(contents) { |group| user_input(group) }
            in .assistant?
              contents = message.content.compact_map do |content|
                part = content.as(Crig::Completion::AssistantContent)
                # Reasoning another service issued is not replayed.
                next if part.kind.reasoning? && !Content.replayable_reasoning?(part)

                Content.from_assistant_content(part)
              end
              split(contents) { |group| model_output(group) }
            end
          end

          # The contents that are steps of their own, in the message's order,
          # with each run of the others grouped under `group` (upstream
          # `Step::split`).
          private def self.split(contents : Array(Content), &group : Array(Content) -> Step) : Array(Step)
            steps = [] of Step
            run = [] of Content
            contents.each do |content|
              case content.kind
              in .text?, .image?, .audio?, .document?, .video?
                run << content
              in .thought?, .function_call?, .function_result?, .code_execution_call?,
                 .code_execution_result?, .url_context_call?, .url_context_result?,
                 .google_search_call?, .google_search_result?, .mcp_server_tool_call?,
                 .mcp_server_tool_result?, .file_search_result?
                unless run.empty?
                  steps << group.call(run)
                  run = [] of Content
                end
                steps << from_content(content)
              end
            end
            steps << group.call(run) unless run.empty?
            steps
          end

          # The tool id this step states, when it states one: what
          # `WireIds#apply` spells for the message (`create_request_body`).
          def tool_id : String?
            case @kind
            in .function_call?
              @item.as(Content).function_call.try(&.id)
            in .function_result?
              @item.as(Content).function_result.try(&.call_id)
            in .user_input?, .model_output?, .thought?, .code_execution_call?,
               .code_execution_result?, .url_context_call?, .url_context_result?,
               .google_search_call?, .google_search_result?, .mcp_server_tool_call?,
               .mcp_server_tool_result?, .file_search_result?
              nil
            end
          end

          # The steps with their tool ids spelled by `wire_ids` for the message
          # at `position` (upstream `create_request_body`'s per-message
          # `WireIds#apply`), so a call and the result answering it state one id.
          def self.with_wire_ids(steps : Array(Step), position : Int32, wire_ids : Crig::Providers::Internal::WireIds) : Array(Step)
            slots = steps.compact_map(&.tool_id)
            return steps if slots.empty?

            wire_ids.apply(position, slots)

            next_slot = 0
            steps.map do |step|
              case step.kind
              in .function_call?
                call = step.item.as(Content).function_call.as(FunctionCallContent)
                id = slots[next_slot]
                next_slot += 1
                function_call(FunctionCallContent.new(call.name, call.arguments, id))
              in .function_result?
                result = step.item.as(Content).function_result.as(FunctionResultContent)
                id = slots[next_slot]
                next_slot += 1
                function_result(FunctionResultContent.new(result.name, result.is_error, result.result, id))
              in .user_input?, .model_output?, .thought?, .code_execution_call?,
                 .code_execution_result?, .url_context_call?, .url_context_result?,
                 .google_search_call?, .google_search_result?, .mcp_server_tool_call?,
                 .mcp_server_tool_result?, .file_search_result?
                step
              end
            end
          end

          # This step as one tagged object (`#[serde(tag = "type")]` on
          # upstream's `Step`): a grouped step states its contents, a wrapping
          # step states the item under that item's own tag.
          def to_json(json : JSON::Builder) : Nil
            case @kind
            in .user_input?, .model_output?
              json.object do
                json.field "type", (@kind.user_input? ? "user_input" : "model_output")
                json.field "content", @content
              end
            in .thought?, .function_call?, .function_result?, .code_execution_call?,
               .code_execution_result?, .url_context_call?, .url_context_result?,
               .google_search_call?, .google_search_result?, .mcp_server_tool_call?,
               .mcp_server_tool_result?, .file_search_result?
              @item.as(Content).to_json(json)
            end
          end

          def self.new(pull : JSON::PullParser)
            value = JSON::Any.new(pull)
            object = value.as_h
            type = object["type"].as_s
            case type
            when "user_input"
              user_input(decode_contents(object))
            when "model_output"
              model_output(decode_contents(object))
            when "thought", "function_call", "function_result", "code_execution_call",
                 "code_execution_result", "url_context_call", "url_context_result",
                 "google_search_call", "google_search_result", "mcp_server_tool_call",
                 "mcp_server_tool_result", "file_search_result"
              from_content(Content.from_json(value.to_json))
            else
              raise Crig::ProviderError.response("Unknown Gemini interactions step type: #{type}")
            end
          end

          # A grouped step's contents; the tag defaults them to empty when a
          # streaming announcement has not sent them yet (`#[serde(default)]`).
          private def self.decode_contents(object : Hash(String, JSON::Any)) : Array(Content)
            object["content"]?.try(&.as_a?).try(&.map { |item| Content.from_json(item.to_json) }) || [] of Content
          end
        end
      end
    end
  end
end
