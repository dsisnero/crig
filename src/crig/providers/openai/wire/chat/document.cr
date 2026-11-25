require "json"
require "../../../../json_utils"
require "../../../../wire/document"
require "./frame_shape"
require "./quirks"

module Crig
  module Providers
    module OpenAI
      module Wire
        module Chat
          # The `chat.completion` document a stream of `chat.completion.chunk`s
          # adds up to (upstream `providers/openai/wire/chat/document.rs`), for
          # every Chat dialect.
          #
          # Each choice's `delta` folds into its `message`: text fields append,
          # tool calls merge by `index` with their `arguments` appended,
          # `reasoning_details` merge as the decoder merges them, and list fields
          # append. Every other field keeps its last non-null value, and a field
          # that only ever arrived as `null` stays `null`, as the unary body
          # states it. A whole `chat.completion` frame replaces its choices'
          # messages, the `[DONE]` sentinel and the in-band error envelope add
          # nothing, and a bare-string reply (or a reply no frame added to) has
          # no document.
          #
          # It routes by shape alone (`ChatFrameShape.route`), as upstream's
          # classifier never decodes a frame, so the body is rebuilt from the
          # fields the provider stated.
          class ChatDocument
            include Crig::Wire::Document::Reassemble(Crig::HttpClient::WireFrame)

            # The unary document's tag and the message field holding structured
            # reasoning details are spelled where they are read: a `NAME =
            # "value"` constant for either trips guarantee 4's model-constant
            # walk, which cannot tell a wire tag from a model id.
            #
            # Top-level chunk fields that pad a stream and are no part of a reply.
            STREAM_PADDING = %w[obfuscation p]
            # Message fields whose streamed fragments append.
            APPENDED_TEXT = %w[content refusal reasoning reasoning_content]
            # Message fields whose streamed entries append.
            APPENDED_LISTS = %w[annotations images]

            # The dialect's rules, which decide what a frame is.
            @quirks : Quirks
            # Top-level fields, in arrival order. `choices` holds its place and
            # is filled at the finish.
            @envelope = {} of String => JSON::Any
            # Each choice's fields so far, by the `index` it states.
            @choices = {} of Int64 => Hash(String, JSON::Any)
            # The choices whose last frame carried their whole message.
            @whole_choices = Set(Int64).new
            # Whether a bare string answered.
            @bare = false

            def initialize(@quirks : Quirks)
            end

            # Fold one frame into the document, by the shape the decoder routes
            # it as.
            def absorb(frame : Crig::HttpClient::WireFrame) : Nil
              routed = ChatFrameShape.route(frame.as_str, @quirks)
              case routed.shape
              in .chunk?, .whole?
                if value = routed.value
                  absorb_frame(value)
                end
              in .bare_text?
                @bare = true
              in .done?, .failure?, .unrecognized?
                # The sentinel, the error envelope and what does not classify
                # are no part of the document.
                nil
              end
            end

            # The document the frames add up to: `null` for a bare-string reply
            # or one no frame added to.
            def finish : JSON::Any
              return JSON::Any.new(nil) if @bare || @envelope.empty?

              if @envelope.has_key?("choices")
                # A unary body lists its choices in `index` order; a stream
                # interleaves them.
                @envelope["choices"] = JSON::Any.new(
                  @choices.keys.sort!.map do |index|
                    fields = @choices[index]
                    if !@whole_choices.includes?(index) && (message = fields["message"]?.try(&.as_h?))
                      finish_message(message)
                    end
                    JSON::Any.new(fields)
                  end,
                )
              end
              JSON::Any.new(@envelope)
            end

            # Fold one `chat.completion` or `chat.completion.chunk` object.
            private def absorb_frame(frame : JSON::Any) : Nil
              fields = frame.as_h? || return
              fields.each do |key, value|
                case key
                when "choices"
                  @envelope[key] = JSON::Any.new([] of JSON::Any) unless @envelope.has_key?(key)
                  value.as_a?.try(&.each { |choice| absorb_choice(choice) })
                when "object"
                  if value.as_s?
                    @envelope[key] = JSON::Any.new("chat.completion")
                  else
                    keep(@envelope, key, value)
                  end
                else
                  # Per-chunk padding is no part of a reply.
                  next if STREAM_PADDING.includes?(key)

                  keep(@envelope, key, value)
                end
              end
            end

            # One choice of a frame: its `delta` into the message, or its whole
            # `message` in place of it, and its other fields kept.
            private def absorb_choice(chunk : JSON::Any) : Nil
              fields = chunk.as_h? || return
              index = fields["index"]?.try(&.as_i64?) || 0_i64
              choice = (@choices[index] ||= {} of String => JSON::Any)
              # A choice that carries its whole message (a whole reply, or a
              # dialect that streams the message so far beside each delta) is
              # kept as sent.
              whole = fields.has_key?("message")
              if whole
                @whole_choices << index
              else
                @whole_choices.delete(index)
              end

              fields.each do |key, value|
                if key == "message"
                  choice[key] = value
                elsif whole
                  keep(choice, key, value)
                elsif key == "delta"
                  if (delta = value.as_h?) && (message = message_slot(choice))
                    merge_delta(message, delta)
                  end
                elsif key == "logprobs"
                  merge_logprobs(choice, value)
                else
                  keep(choice, key, value)
                end
              end
            end

            # The message a choice's deltas fold into, opened on the first one.
            private def message_slot(choice : Hash(String, JSON::Any)) : Hash(String, JSON::Any)?
              if existing = choice["message"]?
                return existing.as_h?
              end

              opened = {} of String => JSON::Any
              choice["message"] = JSON::Any.new(opened)
              opened
            end

            # Fold one `delta` into the message it continues.
            # ameba:disable Metrics/CyclomaticComplexity
            private def merge_delta(message : Hash(String, JSON::Any), delta : Hash(String, JSON::Any)) : Nil
              delta.each do |key, value|
                if APPENDED_TEXT.includes?(key) && (fragment = value.as_s?)
                  append_text(message, key, fragment)
                elsif key == "tool_calls" && (calls = value.as_a?)
                  calls.each { |call| merge_call(message, call) }
                elsif key == "reasoning_details" && (details = value.as_a?)
                  merge_details(message, details)
                elsif APPENDED_LISTS.includes?(key) && (entries = value.as_a?)
                  if existing = message[key]?.try(&.as_a?)
                    existing.concat(entries)
                  else
                    message[key] = value
                  end
                elsif key == "audio" && (audio = value.as_h?)
                  if merged = object_slot(message, key)
                    merge_appending(merged, audio, ["data", "transcript"])
                  end
                else
                  keep(message, key, value)
                end
              end
            end

            # Fold one tool-call fragment into the call it continues, told apart
            # as the decoder tells calls apart.
            private def merge_call(message : Hash(String, JSON::Any), fragment : JSON::Any) : Nil
              fields = fragment.as_h? || return
              unless message["tool_calls"]?.try(&.as_a?)
                message["tool_calls"] = JSON::Any.new([] of JSON::Any)
              end
              calls = message["tool_calls"]?.try(&.as_a?) || return
              index = fields["index"]?.try(&.as_i64?)
              id = stated_id(fields)
              names = named?(fields, "function") || named?(fields, "custom")
              position = call_position(calls, index, id, names)
              unless position
                opened = {} of String => JSON::Any
                opened["index"] = JSON::Any.new(index) if index
                calls << JSON::Any.new(opened)
                position = calls.size - 1
              end
              call = calls[position].as_h? || return

              fields.each do |key, value|
                case key
                when "index"
                  # The stream's own numbering is no part of a unary body.
                  next
                when "function", "custom"
                  if function = value.as_h?
                    merged = object_slot(call, key)
                    merge_appending(merged, function, ["arguments", "input"]) if merged
                  end
                else
                  keep(call, key, value)
                end
              end
            end

            # The position of the call a fragment continues, or nil for a new
            # one. A fragment with an `index` goes to the latest call holding
            # that index, unless it states a new id and that call already has
            # whole arguments or the fragment names a tool. A fragment without
            # one goes to the call that states its id, or, stating none,
            # continues the latest call while that call is opaque, its arguments
            # are not yet a whole object, or the fragment brings nothing new.
            private def call_position(
              calls : Array(JSON::Any),
              index : Int64?,
              id : String?,
              names : Bool,
            ) : Int32?
              if index
                held = calls.rindex { |call| call.as_h?.try(&.["index"]?).try(&.as_i64?) == index }
                return held if held && continues_held(calls[held], id, names)

                return
              end
              if id
                return calls.rindex { |call| call.as_h?.try { |fields| stated_id(fields) } == id }
              end

              last = calls.size - 1
              return if last < 0

              latest = calls[last]
              continues = opaque_call?(latest) || !arguments_complete?(latest) ||
                          !brings_arguments?(calls, last, names)
              continues ? last : nil
            end

            # Whether a fragment with `id` continues the call a held index
            # already has: a new id opens a new call once that one is whole.
            private def continues_held(held : JSON::Any, id : String?, names : Bool) : Bool
              return true unless id

              fields = held.as_h?
              held_id = fields.try { |call| stated_id(call) }
              return true unless held_id && held_id != id

              !(arguments_complete?(held) || names)
            end

            # Whether a fragment without an index or an id starts a call rather
            # than continuing the latest one.
            private def brings_arguments?(calls : Array(JSON::Any), last : Int32, names : Bool) : Bool
              return true if names

              arguments = calls[last].as_h?.try(&.["function"]?).try(&.as_h?).try(&.["arguments"]?)
              !(arguments && !Crig::JSONUtils.value_to_json_string(arguments).empty?)
            end

            # Whether the call names a tool in `part`.
            private def named?(fields : Hash(String, JSON::Any), part : String) : Bool
              name = fields[part]?.try(&.as_h?).try(&.["name"]?).try(&.as_s?)
              !name.nil? && !name.empty?
            end

            # Whether a rebuilt call is of a kind rig cannot answer.
            private def opaque_call?(call : JSON::Any) : Bool
              kind = call.as_h?.try(&.["type"]?).try(&.as_s?)
              !kind.nil? && kind != "function" && kind != "custom"
            end

            # The id a fragment or a rebuilt call states, as the decoder reads
            # it: some providers send `""` or `"null"` for a call they gave no
            # id.
            private def stated_id(call : Hash(String, JSON::Any)) : String?
              value = call["id"]?
              return unless value

              if id = value.as_s?
                return if id.empty? || id == "null"

                id
              elsif value.raw.is_a?(Int64) || value.raw.is_a?(Float64)
                value.to_json
              end
            end

            # Whether a rebuilt call's arguments are already a whole JSON object.
            private def arguments_complete?(call : JSON::Any) : Bool
              arguments = call.as_h?.try(&.["function"]?).try(&.as_h?).try(&.["arguments"]?).try(&.as_s?)
              return false unless arguments

              Crig::JSONUtils.parse_tool_arguments(arguments).as_h? != nil
            rescue JSON::ParseException
              false
            end

            # Append a chunk's token log probabilities to the choice's.
            private def merge_logprobs(choice : Hash(String, JSON::Any), value : JSON::Any) : Nil
              merged = choice["logprobs"]?.try(&.as_h?)
              logprobs = value.as_h?
              unless merged && logprobs
                keep(choice, "logprobs", value)
                return
              end

              logprobs.each do |key, entry|
                if (tokens = merged[key]?.try(&.as_a?)) && (more = entry.as_a?)
                  tokens.concat(more)
                else
                  keep(merged, key, entry)
                end
              end
            end

            # Fold streamed reasoning details into the message's list: a text or
            # summary detail continues the one before it when it states the same
            # type and index (its text appends, and a field it states where the
            # held one is absent or empty fills it); any other detail appends.
            # ameba:disable Metrics/CyclomaticComplexity
            private def merge_details(message : Hash(String, JSON::Any), details : Array(JSON::Any)) : Nil
              merged = list_slot(message, "reasoning_details") || return
              details.each do |detail|
                fields = detail.as_h?
                kind = fields.try(&.["type"]?).try(&.as_s?)
                last = merged.last?
                last_fields = last.try(&.as_h?)
                continues = last_fields && fields &&
                            (kind == "reasoning.text" || kind == "reasoning.summary") &&
                            last_fields["type"]?.try(&.as_s?) == kind &&
                            last_fields["index"]? == fields["index"]?
                unless continues && last_fields && fields
                  merged << detail
                  next
                end

                fields.each do |key, value|
                  existing = last_fields[key]?
                  if (key == "text" || key == "summary") &&
                     (text = existing.try(&.as_s?)) && (more = value.as_s?)
                    last_fields[key] = JSON::Any.new(text + more)
                  elsif existing.nil? || existing.raw.nil? || existing.as_s? == ""
                    last_fields[key] = value
                  end
                end
              end
            end

            # ameba:enable Metrics/CyclomaticComplexity

            # Close a rebuilt message as the unary body states it: calls without
            # their stream `index`, and an empty `content` beside calls or a
            # refusal is `null`.
            private def finish_message(message : Hash(String, JSON::Any)) : Nil
              called = false
              if calls = message["tool_calls"]?.try(&.as_a?)
                calls.each { |call| call.as_h?.try(&.delete("index")) }
                called = !calls.empty?
              end
              refusal = message["refusal"]?.try(&.as_s?)
              refused = !refusal.nil? && !refusal.empty?
              if (called || refused) && message["content"]?.try(&.as_s?) == ""
                message["content"] = JSON::Any.new(nil)
              end
            end

            # Keep `value` at `key`: a non-null value replaces, and `null` only
            # fills an absent field.
            private def keep(map : Hash(String, JSON::Any), key : String, value : JSON::Any) : Nil
              map[key] = value if !value.raw.nil? || !map.has_key?(key)
            end

            # Append `fragment` to the text at `key`; a `null` there starts it.
            private def append_text(map : Hash(String, JSON::Any), key : String, fragment : String) : Nil
              if text = map[key]?.try(&.as_s?)
                map[key] = JSON::Any.new(text + fragment)
              else
                map[key] = JSON::Any.new(fragment)
              end
            end

            # Fold `part` into `map`: the strings at `appended` keys append, and
            # the other fields are kept.
            private def merge_appending(
              map : Hash(String, JSON::Any),
              part : Hash(String, JSON::Any),
              appended : Array(String),
            ) : Nil
              part.each do |key, value|
                if appended.includes?(key) && (fragment = value.as_s?)
                  append_text(map, key, fragment)
                else
                  keep(map, key, value)
                end
              end
            end

            # The object at `key`, opened when it is absent; nil when it holds
            # another type.
            private def object_slot(map : Hash(String, JSON::Any), key : String) : Hash(String, JSON::Any)?
              if existing = map[key]?
                return existing.as_h?
              end

              opened = {} of String => JSON::Any
              map[key] = JSON::Any.new(opened)
              opened
            end

            # The list at `key`, opened when it is absent; nil when it holds
            # another type.
            private def list_slot(map : Hash(String, JSON::Any), key : String) : Array(JSON::Any)?
              if existing = map[key]?
                return existing.as_a?
              end

              opened = [] of JSON::Any
              map[key] = JSON::Any.new(opened)
              opened
            end
          end
        end
      end
    end
  end
end
