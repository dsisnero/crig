require "json"

module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # OpenRouter's legacy typed-body compatibility rewrite (#2538).
          # Pinned native `chat.rs::rewrite_body` leaves OpenRouter unchanged;
          # only the cache marker below remains on that path until Phase 11
          # maps the replacement and retires the old prompt-caching knob.
          #
          # The shared assistant message carries hidden reasoning under the
          # llama.cpp/DeepSeek key `reasoning_content`, while OpenRouter's
          # documented assistant field is `reasoning`; its image parts also
          # omit the shared fidelity hint. Prompt caching marks the first
          # system message's last block with an ephemeral `cache_control`.
          module OpenRouterBody
            # Preserve the old cache knob without rewriting native messages.
            def self.cache(body : JSON::Any) : JSON::Any
              map = body.as_h? || return body
              apply_prompt_caching(map)
              body
            end

            # Rewrite one body in place. Routing preferences need no rewrite:
            # they reach the body through `additional_params.provider`.
            def self.apply(body : JSON::Any, prompt_caching : Bool) : JSON::Any
              map = body.as_h? || return body

              apply_prompt_caching(map) if prompt_caching

              if messages = map["messages"]?.try(&.as_a?)
                messages.each { |message| rewrite_message(message) }
              end
              body
            end

            private def self.rewrite_message(message : JSON::Any) : Nil
              object = message.as_h?
              return unless object

              if object["role"]?.try(&.as_s?) == "assistant"
                if reasoning = object["reasoning_content"]?
                  object.delete("reasoning_content")
                  object["reasoning"] = reasoning
                end
              end

              parts = object["content"]?.try(&.as_a?)
              return unless parts

              parts.each do |part|
                image = part["image_url"]?.try(&.as_h?)
                image.try(&.delete("detail"))
              end
            end

            # The first system message marks the cache boundary: a string
            # becomes one text block carrying the control, and an array gets
            # it on its last block without altering earlier content.
            private def self.apply_prompt_caching(map : Hash(String, JSON::Any)) : Nil
              messages = map["messages"]?.try(&.as_a?)
              return unless messages

              system = messages.find { |message| message["role"]?.try(&.as_s?) == "system" }
              return unless system

              object = system.as_h?
              return unless object

              content = object["content"]?
              if text = content.try(&.as_s?)
                object["content"] = JSON::Any.new([
                  JSON::Any.new({
                    "type"          => JSON::Any.new("text"),
                    "text"          => JSON::Any.new(text),
                    "cache_control" => ephemeral,
                  }),
                ])
              elsif block = content.try(&.as_h?)
                # Crystal writes one system part as a bare block; the control
                # still needs the array upstream sends.
                block["cache_control"] = ephemeral
                object["content"] = JSON::Any.new([JSON::Any.new(block)])
              elsif blocks = content.try(&.as_a?)
                if last = blocks.last?
                  if fields = last.as_h?
                    fields["cache_control"] = ephemeral
                  end
                end
              end
            end

            private def self.ephemeral : JSON::Any
              JSON::Any.new({"type" => JSON::Any.new("ephemeral")})
            end
          end
        end
      end
    end
  end
end
