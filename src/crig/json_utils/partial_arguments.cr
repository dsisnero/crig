module Crig::JSONUtils
  # A tool call's argument JSON read as far as it goes, for display: the
  # fragments a stream delivered, repaired where models write raw control
  # characters or stray backslashes, and cut back to the last complete object
  # prefix. Never fails and always returns an object.
  #
  # It is for display only. A call's arguments are what its end states, and
  # only those are validated and executed (upstream
  # `json_utils.rs::parse_partial_arguments`).
  def self.parse_partial_arguments(text : String) : JSON::Any
    return JSON.parse("{}") if text.strip.empty?

    repaired = repair_json(text)
    if complete = parse_object_or_nil(text) || parse_object_or_nil(repaired)
      return complete
    end

    parse_partial_object(without_partial_escape(repaired)) ||
      parse_partial_object(text) ||
      JSON.parse("{}")
  end

  # `text` parsed only when it is one complete object.
  private def self.parse_object_or_nil(text : String) : JSON::Any?
    parsed = JSON.parse(text)
    parsed.as_h? ? parsed : nil
  rescue JSON::ParseException
    nil
  end

  # `text` with raw control characters inside strings escaped and each
  # backslash that starts no valid escape doubled, as models sometimes write
  # them.
  private def self.repair_json(text : String) : String
    chars = text.chars
    String.build do |io|
      in_string = false
      index = 0
      while index < chars.size
        char = chars[index]
        unless in_string
          in_string = char == '"'
          io << char
          index += 1
          next
        end
        case char
        when '"'
          in_string = false
          io << char
        when '\\'
          following = chars[index + 1]?
          case following
          when '"', '\\', '/', 'b', 'f', 'n', 'r', 't', 'u'
            io << char << following
            index += 1
          when Nil
            # A trailing backslash may begin an escape the next fragment ends.
            io << char
          else
            io << "\\\\"
          end
        when '\n'
          io << "\\n"
        when '\r'
          io << "\\r"
        when '\t'
          io << "\\t"
        else
          if char.control?
            io << "\\u" << char.ord.to_s(16).rjust(4, '0')
          else
            io << char
          end
        end
        index += 1
      end
    end
  end

  # `text` without a `\u` escape its end cuts short, which would otherwise
  # cost the whole string it ends.
  private def self.without_partial_escape(text : String) : String
    bytes = text.to_slice
    tail = bytes.size > 5 ? bytes.size - 5 : 0
    at = nil.as(Int32?)
    index = bytes.size - 1
    while index >= tail
      if bytes[index]? == '\\'.ord && bytes[index + 1]? == 'u'.ord
        at = index
        break
      end
      index -= 1
    end
    return text unless at

    digits = bytes[at + 2..]? || Bytes.empty
    # A preceding backslash run of odd length escapes this backslash itself.
    escaping = 0
    preceding = at - 1
    while preceding >= 0 && bytes[preceding] == '\\'.ord
      escaping += 1
      preceding -= 1
    end
    if digits.size < 4 && digits.all? { |byte| hex_digit?(byte) } && escaping.even?
      text.byte_slice(0, at)
    else
      text
    end
  end

  private def self.hex_digit?(byte : UInt8) : Bool
    char = byte.unsafe_chr
    char.ascii_number? || ('a'..'f').includes?(char) || ('A'..'F').includes?(char)
  end
end
