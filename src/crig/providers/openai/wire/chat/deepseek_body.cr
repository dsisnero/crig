require "json"

module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # DeepSeek's pinned Chat finalizer (`chat.rs::finalize_deepseek`).
          # History is already shaped by the shared adapter and encoder; the
          # finalizer only drops forced choices when the merged body thinks.
          module DeepSeekBody
            # Rewrite the final merged body without changing its messages.
            def self.apply(body : JSON::Any) : JSON::Any
              map = body.as_h? || return body
              return body unless thinking?(map)

              choice = map["tool_choice"]?
              forced = choice && (!choice.as_h?.nil? || choice.as_s? == "required")
              map.delete("tool_choice") if forced
              body
            end

            private def self.thinking?(map : Hash(String, JSON::Any)) : Bool
              mode = map["thinking"]?.try(&.as_h?).try(&.["type"]?).try(&.as_s?)
              mode ? mode.downcase != "disabled" : map["model"]?.try(&.as_s?) != "deepseek-chat"
            end
          end
        end
      end
    end
  end
end
