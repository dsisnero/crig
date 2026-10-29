require "json"
require "../../../../completion"

module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # DeepSeek's Chat Completions body rewrite (upstream
          # `providers::openai::wire::chat::finalize_deepseek`, #2538).
          #
          # DeepSeek takes message content as a string, wants `content: ""` on
          # an assistant turn that only calls tools, tags echoed tool calls
          # with an `index`, and refuses a forced tool choice while thinking is
          # on.
          module DeepSeekBody
            # Rewrite one body in place.
            def self.apply(body : JSON::Any) : JSON::Any
              map = body.as_h? || return body

              if messages = map["messages"]?.try(&.as_a?)
                messages.each { |message| rewrite_message(message) }
              end
              suppress_forced_tool_choice(map)
              body
            end

            private def self.rewrite_message(message : JSON::Any) : Nil
              object = message.as_h?
              return unless object

              assistant = object["role"]?.try(&.as_s?) == "assistant"
              if content = object["content"]?
                object["content"] = flatten(content, assistant ? "" : "\n")
              elsif assistant
                object["content"] = JSON::Any.new("")
              end

              return unless assistant

              if calls = object["tool_calls"]?.try(&.as_a?)
                calls.each do |call|
                  fields = call.as_h?
                  next unless fields
                  next if fields.has_key?("index")

                  fields["index"] = JSON::Any.new(0_i64)
                end
              end
            end

            # Flatten only when every part is textual; a mixed array stays so
            # the provider rejects the unsupported part instead of it quietly
            # missing from the prompt.
            private def self.flatten(content : JSON::Any, separator : String) : JSON::Any
              parts = content.as_a? || return content
              return content unless parts.all? { |part| part_text(part) }

              flattened = ""
              parts.each do |part|
                text = part_text(part) || next
                flattened += separator unless flattened.empty?
                flattened += text
              end
              JSON::Any.new(flattened)
            end

            private def self.part_text(part : JSON::Any) : String?
              part["text"]?.try(&.as_s?) || part["refusal"]?.try(&.as_s?)
            end

            # A forced tool choice is suppressed to an explicit null while
            # thinking is on.
            private def self.suppress_forced_tool_choice(map : Hash(String, JSON::Any)) : Nil
              return if thinking_disabled?(map)

              choice = map["tool_choice"]?
              return unless choice

              forced = !choice.as_h?.nil? || choice.as_s? == "required"
              map["tool_choice"] = JSON::Any.new(nil) if forced
            end

            private def self.thinking_disabled?(map : Hash(String, JSON::Any)) : Bool
              mode = map["thinking"]?.try(&.as_h?).try(&.["type"]?).try(&.as_s?)
              mode.try(&.downcase) == "disabled"
            end
          end
        end
      end
    end
  end
end
