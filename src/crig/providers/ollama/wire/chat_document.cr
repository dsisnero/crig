require "json"
require "../../../wire/document"

module Crig
  module Providers
    module Ollama
      module Wire
        # The `/api/chat` reply a stream of records adds up to (upstream
        # `providers/ollama/streaming/document.rs`, v0.44 #2680): the body a unary
        # call returns, rebuilt from the frames of one reply.
        #
        # Top-level fields take the last non-null value a record states, so the
        # final `done` record's reason, counts and durations stand. Within
        # `message`, `content` and `thinking` append, `tool_calls`, `images` and
        # `logprobs` collect, and other fields take the last non-null value. A
        # reply that failed in band keeps its `error` beside what arrived before
        # it.
        class ChatDocument
          include Crig::Wire::Document::Reassemble(Crig::HttpClient::WireFrame)

          # The `message` fields whose fragments join as text.
          APPENDED = %w[content thinking]

          # The fields whose lists join, in `message` and at the top level.
          COLLECTED = %w[tool_calls images logprobs]

          @document = {} of String => JSON::Any

          # Fold one record. A frame that is not a JSON object is no part of the
          # document, and the driver reports what the decoder makes of it.
          def absorb(frame : Crig::HttpClient::WireFrame) : Nil
            record = begin
              Crig::JSONUtils.parse_full_width(frame.as_str)
            rescue JSON::ParseException
              return
            end
            fields = record.as_h?
            return unless fields

            if message = fields.delete("message")
              into = @document["message"]?.try(&.as_h?)
              if into
                fold(into, message.as_h?, APPENDED)
              else
                @document["message"] = message
              end
            end
            fold(@document, fields, [] of String)
          end

          # The document the absorbed records add up to: `null` for a reply no
          # record added to.
          def finish : JSON::Any
            return JSON::Any.new(nil) if @document.empty?

            JSON::Any.new(@document)
          end

          # Fold `fields` into `into`: text in `appended` joins, lists in
          # `COLLECTED` extend, any other non-null value replaces, and `null`
          # only fills an absent key.
          private def fold(
            into : Hash(String, JSON::Any),
            fields : Hash(String, JSON::Any)?,
            appended : Array(String),
          ) : Nil
            return unless fields

            fields.each do |key, value|
              current = into[key]?
              if current && appended.includes?(key) && value.raw.is_a?(String) &&
                 current.raw.is_a?(String)
                into[key] = JSON::Any.new(current.as_s + value.as_s)
              elsif current && COLLECTED.includes?(key) && value.raw.is_a?(Array) &&
                    current.raw.is_a?(Array)
                into[key] = JSON::Any.new(current.as_a + value.as_a)
              elsif value.raw.nil? && into.has_key?(key)
                # A `null` only fills an absent key.
              else
                into[key] = value
              end
            end
          end
        end
      end
    end
  end
end
