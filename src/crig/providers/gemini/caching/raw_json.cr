module Crig
  module Providers
    module Gemini
      module Caching
        # A byte-faithful reader of JSON objects and arrays: it returns each
        # field's **exact source span**, whitespace and key order included.
        #
        # Automatic caching builds digests and cache bodies from a request's own
        # bytes, so a re-serialization would be the wrong input. Upstream gets
        # this from serde's `RawValue`; Crystal's `JSON::PullParser#read_raw`
        # re-emits the value it parsed, so the spans come from a scan instead.
        module RawJSON
          extend self

          # The top-level fields of a JSON object, in source order, each value
          # as its exact bytes. nil when the text is not a single JSON object.
          def object_fields(text : String) : Array(Tuple(String, String))?
            index = skip_whitespace(text, 0)
            return unless text[index]? == '{'

            index += 1
            fields = [] of Tuple(String, String)
            loop do
              index = skip_whitespace(text, index)
              case text[index]?
              when '}'
                return fields
              when '"'
                key_end = string_end(text, index)
                return unless key_end

                key = text[(index + 1)...(key_end - 1)]
                index = skip_whitespace(text, key_end)
                return unless text[index]? == ':'

                index = skip_whitespace(text, index + 1)
                value_end = value_end(text, index)
                return unless value_end

                fields << {key, text[index...value_end]}
                index = skip_whitespace(text, value_end)
                case text[index]?
                when ',' then index += 1
                when '}' then return fields
                else          return
                end
              else
                return
              end
            end
            nil
          end

          # The elements of a JSON array, in source order, each as its exact
          # bytes. nil when the text is not a single JSON array.
          def array_elements(text : String) : Array(String)?
            index = skip_whitespace(text, 0)
            return unless text[index]? == '['

            index += 1
            items = [] of String
            loop do
              index = skip_whitespace(text, index)
              case text[index]?
              when ']'
                return items
              else
                item_end = value_end(text, index)
                return unless item_end

                items << text[index...item_end]
                index = skip_whitespace(text, item_end)
                case text[index]?
                when ',' then index += 1
                when ']' then return items
                else          return
                end
              end
            end
            nil
          end

          # The index just past the value that starts at `index`.
          private def value_end(text : String, index : Int32) : Int32?
            case text[index]?
            when '"'
              string_end(text, index)
            when '{', '['
              return unless closing = closing_index(text, index)

              closing + 1
            when nil
              return
            else
              # A number, `true`, `false` or `null`: it ends at the next
              # structural character.
              cursor = index
              while char = text[cursor]?
                break if char == ',' || char == '}' || char == ']'

                cursor += 1
              end
              trimmed = cursor
              while trimmed > index && whitespace?(text[trimmed - 1])
                trimmed -= 1
              end
              trimmed > index ? trimmed : nil
            end
          end

          # The index of the `}` or `]` that closes the container at `index`,
          # skipping over strings and nested containers.
          private def closing_index(text : String, index : Int32) : Int32?
            depth = 0
            cursor = index
            while char = text[cursor]?
              case char
              when '"'
                finish = string_end(text, cursor)
                return unless finish

                cursor = finish
                next
              when '{', '['
                depth += 1
              when '}', ']'
                depth -= 1
                return cursor if depth == 0
              end
              cursor += 1
            end
            nil
          end

          # The index just past the string literal that starts at `index`.
          private def string_end(text : String, index : Int32) : Int32?
            cursor = index + 1
            while char = text[cursor]?
              case char
              when '\\'
                cursor += 2
              when '"'
                return cursor + 1
              else
                cursor += 1
              end
            end
            nil
          end

          private def skip_whitespace(text : String, index : Int32) : Int32
            cursor = index
            while whitespace?(text[cursor]?)
              cursor += 1
            end
            cursor
          end

          private def whitespace?(char : Char?) : Bool
            char == ' ' || char == '\t' || char == '\n' || char == '\r'
          end
        end
      end
    end
  end
end
