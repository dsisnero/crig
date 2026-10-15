require "json"

module Crig
  module Providers
    module Internal
      # Classifies stream frames as known, unknown, or corrupt before
      # interpretation (upstream #2617, #2258). Known discriminators require
      # typed decoding; invalid known payloads must not become ignorable
      # unknown events. Every JSON wire routes through one of these
      # classifiers, so the decode-then-validate policy is not re-derived per
      # provider.
      module Wire
        # Classify JSON by its top-level `tag` string. Unknown strings and
        # non-object JSON produce `Unknown`. Known, missing, or non-string tags
        # require typed decoding. Invalid JSON, duplicate tags, and failed
        # typed decoding produce `Corrupt`.
        def self.classify_tagged_frame(
          data : String,
          tag : String,
          is_known_event_type : String -> Bool,
          &decode : String -> T
        ) : ::Crig::Wire::WireEvent(T) forall T
          scored =
            begin
              scan_discriminators(data, [tag], true)
            rescue error : JSON::ParseException
              return ::Crig::Wire::WireEvent(T).corrupt(error)
            end
          if scored.nil?
            return unknown_with_payload(data, "") { |json| decode.call(json) }
          end
          scan = scored[0]
          if (event_type = scan.string_value) && !is_known_event_type.call(event_type)
            return unknown_with_payload(data, event_type) { |json| decode.call(json) }
          end
          decode_known(data) { |json| decode.call(json) }
        end

        # Classify one chat-completions SSE frame. The chat wire has no `type`
        # discriminator, so recognizability substitutes: a frame saying
        # `"object": "chat.completion.chunk"` or carrying `choices` is a chunk
        # and must pass the full typed decode (failure is `Corrupt`); valid JSON
        # that is neither is `Unknown`. A frame carrying `object` or `choices`
        # more than once is `Corrupt` outright.
        def self.classify_chat_completions_frame(
          data : String,
          &decode : String -> T
        ) : ::Crig::Wire::WireEvent(T) forall T
          scored =
            begin
              scan_discriminators(data, ["object", "choices"], true)
            rescue error : JSON::ParseException
              return ::Crig::Wire::WireEvent(T).corrupt(error)
            end
          if scored.nil?
            return unknown_with_payload(data, "") { |json| decode.call(json) }
          end

          object_value = scored[0].string_value
          has_choices = scored[1].present?
          is_chat_chunk = object_value == "chat.completion.chunk" || has_choices
          unless is_chat_chunk
            return unknown_with_payload(data, object_value || "") { |json| decode.call(json) }
          end

          decode_known(data) { |json| decode.call(json) }
        end

        # Classify JSON by the presence of any top-level `marker_keys`.
        # Recognized frames require typed decoding; failures produce `Corrupt`.
        # Valid JSON without markers produces `Unknown`. Duplicate markers are
        # allowed.
        def self.classify_marker_keyed_frame(
          data : String,
          marker_keys : Array(String),
          &decode : String -> T
        ) : ::Crig::Wire::WireEvent(T) forall T
          scored =
            begin
              scan_discriminators(data, marker_keys, false)
            rescue error : JSON::ParseException
              return ::Crig::Wire::WireEvent(T).corrupt(error)
            end
          if scored.try(&.any?(&.present?))
            return decode_known(data) { |json| decode.call(json) }
          end

          value =
            begin
              JSON.parse(data)
            rescue error : JSON::ParseException
              return ::Crig::Wire::WireEvent(T).corrupt(error)
            end
          event_type = value.as_h?.try(&.keys.join(",")) || ""
          ::Crig::Wire::WireEvent(T).unknown(event_type, ::Crig::Streaming::UnknownPayload.new(value))
        end

        # Classify one line of an undiscriminated NDJSON wire (Ollama). The
        # wire has no discriminator at all: a line either decodes as the
        # response shape (`Known`) or is `Corrupt`. This family never produces
        # `Unknown`.
        def self.classify_untyped_line(
          line : Bytes,
          &decode : String -> T
        ) : ::Crig::Wire::WireEvent(T) forall T
          decode_known(String.new(line)) { |json| decode.call(json) }
        end

        # Parse the payload for raw passthrough after classifying a frame as
        # unknown.
        private def self.unknown_with_payload(
          data : String,
          event_type : String,
          & : String -> T
        ) : ::Crig::Wire::WireEvent(T) forall T
          value =
            begin
              JSON.parse(data)
            rescue error : JSON::ParseException
              return ::Crig::Wire::WireEvent(T).corrupt(error)
            end
          ::Crig::Wire::WireEvent(T).unknown(event_type, ::Crig::Streaming::UnknownPayload.new(value))
        end

        private def self.decode_known(
          data : String,
          &decode : String -> T
        ) : ::Crig::Wire::WireEvent(T) forall T
          ::Crig::Wire::WireEvent(T).known(decode.call(data))
        rescue error : JSON::ParseException
          ::Crig::Wire::WireEvent(T).corrupt(error)
        end

        # Presence and first string value for each requested top-level key.
        private class KeyScan
          property? present : Bool = false
          property string_value : String? = nil
        end

        # The requested top-level keys' scans, or nil for valid non-object JSON.
        private def self.scan_discriminators(
          data : String,
          keys : Array(String),
          reject_duplicates : Bool,
        ) : Array(KeyScan)?
          pull = JSON::PullParser.new(data)
          unless pull.kind.begin_object?
            pull.skip
            return
          end

          found = Array(KeyScan).new(keys.size) { KeyScan.new }
          pull.read_object do |key, _location|
            if index = keys.index(key)
              entry = found[index]
              if entry.present?
                if reject_duplicates
                  raise JSON::ParseException.new("duplicate `#{key}` discriminator key in stream frame", 0, 0)
                end
                pull.skip
              else
                entry.present = true
                if pull.kind.string?
                  entry.string_value = pull.read_string
                else
                  pull.skip
                end
              end
            else
              pull.skip
            end
          end
          found
        end
      end
    end
  end
end
