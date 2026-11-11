require "digest/sha256"
require "json"

module Crig
  module Providers
    module Gemini
      module Caching
        # The request math of automatic caching (upstream `caching.rs`'s
        # "request bodies: parsing, digests, stripping and cache bodies"
        # section). Every function reads a `generateContent` body's bytes and
        # returns bytes, so a cache decision needs no transport, no clock and no
        # book.
        module RequestBody
          extend self

          # A ``generateContent`` body, taken apart. Returns nil when the bytes
          # are not a JSON object.
          #
          # Upstream parses twice — once for the key order, once for the raw
          # values — because serde's raw-value map keeps no order. Crystal's
          # `JSON::PullParser#read_raw` gives both in one pass.
          def parse(bytes : Bytes) : Parsed?
            text = String.new(bytes)
            # Validate first: the scanner is structural, so malformed JSON has
            # to be rejected by a real parse.
            begin
              JSON.parse(text)
            rescue JSON::ParseException
              return
            end

            fields = RawJSON.object_fields(text)
            return unless fields

            rest = [] of Tuple(String, String)
            prefix = [nil, nil, nil] of String?
            contents = [] of String
            has_cached_content = false

            fields.each do |(key, value)|
              if key == "contents"
                contents = RawJSON.array_elements(value) || return
              elsif slot = PREFIX_KEYS.index(key)
                # A `null` prefix field is absent, as upstream states it ("when
                # present and not null"). This is a rule about the *body*, not
                # about how it was serialized: upstream's own requests carry
                # explicit nulls — its pinned transcription body sends
                # `"safetySettings": null` and `"toolConfig": null` — and a
                # cache that folded a null into its prefix would digest and
                # store a field no model ever saw. The port's own serializer
                # omits nil fields, so nulls reach here through replayed bodies
                # and `additional_params` pass-through.
                prefix[slot] = value unless value == "null"
              else
                has_cached_content = true if key == "cachedContent" && value != "null"
                rest << {key, value}
              end
            end

            Parsed.new(
              rest: rest,
              prefix: prefix,
              contents: contents,
              has_cached_content: has_cached_content,
            )
          end

          # ``d[k]``: the digest of the model, the prefix and ``contents[..k]``.
          # One boundary per content, so a cache read is looked up by the
          # longest prefix the book already holds.
          def digests(model : String, parsed : Parsed) : Array(String)
            hasher = Digest::SHA256.new
            hasher.update(model.to_slice)
            parsed.prefix.each do |field|
              hasher.update(Bytes[0_u8])
              hasher.update(field.to_s.to_slice) if field
            end
            state = hasher.final

            out = [hex(state)]
            parsed.contents.each do |content|
              hasher = Digest::SHA256.new
              hasher.update(state)
              hasher.update(content.to_slice)
              state = hasher.final
              out << hex(state)
            end
            out
          end

          # How much of a digest ends a cache's display name.
          def short_digest(digest : String) : String
            digest[0, Math.min(SHORT_DIGEST_LENGTH, digest.size)]
          end

          # A rough token count of a JSON fragment: its bytes over four, without
          # thought signatures, which Gemini expands into restored thoughts that
          # no explicit cache holds.
          def estimate(json : String) : UInt64
            value =
              begin
                JSON.parse(json)
              rescue JSON::ParseException
                return (json.bytesize // 4).to_u64
              end
            scrub_thought_signature(value)
            (value.to_json.bytesize // 4).to_u64
          end

          # Whether a content is the user's text: a new user turn, not a tool
          # result.
          def user_text?(raw : String) : Bool
            value =
              begin
                JSON.parse(raw)
              rescue JSON::ParseException
                return false
              end
            object = value.as_h?
            return false unless object

            return false unless object["role"]?.try(&.as_s?) == "user"

            parts = object["parts"]?.try(&.as_a?) || return false
            has_text = parts.any? { |part| part.as_h?.try(&.has_key?("text")) || false }
            has_tool_result = parts.any? { |part| part.as_h?.try(&.has_key?("functionResponse")) || false }
            has_text && !has_tool_result
          end

          # The body that reads `lease` instead of what it holds: the cache's
          # name, the contents after the ones it covers, and everything else
          # unchanged. nil when the lease covers more than the request has.
          def stripped(parsed : Parsed, lease : Lease) : Bytes?
            tail = parsed.contents[lease.covers..]? || return

            io = IO::Memory.new
            io << '{'
            io << %("cachedContent":)
            io << lease.name.to_json
            io << %(,"contents":)
            io << '['
            tail.each_with_index do |content, index|
              io << ',' if index > 0
              io << content
            end
            io << ']'
            parsed.rest.each do |(key, value)|
              next if key == "cachedContent"

              io << ','
              io << key.to_json
              io << ':'
              io << value
            end
            io << '}'
            io.to_slice
          end

          # The `cachedContents` create body for the first `covers` contents,
          # built from the request's own bytes. nil when it covers more contents
          # than the request has.
          def cache_body(
            model : String,
            parsed : Parsed,
            covers : Int32,
            display_name : String,
            ttl_secs : UInt64,
          ) : Bytes?
            # The bound is stated rather than left to a sub-slice. `Array`
            # clamps a `count` past the end in *both* spellings — `[0, count]`
            # and `[0...count]` — and the `?` form returns nil only when the
            # *start* is out of range, so `contents[0...covers]?` silently
            # returns the whole array. (`Slice#[0, count]` does raise
            # IndexError, but a raise is not the contract here: upstream's
            # `contents.get(..covers)?` returns `Option`, and
            # `Array#to_unsafe_slice` is private.) Hence the explicit check.
            return if covers > parsed.contents.size

            covered = covers > 0 ? parsed.contents[0, covers] : [] of String

            io = IO::Memory.new
            io << '{'
            io << %("model":) << "models/#{model}".to_json
            io << %(,"displayName":) << display_name.to_json
            io << %(,"ttl":) << "#{ttl_secs}s".to_json

            PREFIX_KEYS.each_with_index do |key, slot|
              field = parsed.prefix[slot]?
              next unless field

              io << ',' << key.to_json << ':' << field
            end

            if covers > 0
              io << %(,"contents":[)
              covered.each_with_index do |content, index|
                io << ',' if index > 0
                io << content
              end
              io << ']'
            end
            io << '}'
            io.to_slice
          end

          private def hex(bytes : Bytes) : String
            bytes.hexstring
          end

          # Drop every `thoughtSignature` in place, however deep.
          private def scrub_thought_signature(value : JSON::Any) : Nil
            case raw = value.raw
            when Hash
              raw.delete("thoughtSignature")
              raw.each_value { |entry| scrub_thought_signature(entry) }
            when Array
              raw.each { |entry| scrub_thought_signature(entry) }
            end
          end
        end
      end
    end
  end
end
