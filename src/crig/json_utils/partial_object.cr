module Crig::JSONUtils
  # The longest cut-off object prefix, closing open strings and containers.
  # Bounded to the last 256 cuts, exactly as json_utils.rs::parse_partial_object.
  # Keep the pin's single scanning state machine recognizable.
  # ameba:disable Metrics/CyclomaticComplexity
  def self.parse_partial_object(text : String) : JSON::Any?
    stack = [] of UInt8
    cuts = [] of {Int32, Array(UInt8), Bool}
    in_string = false
    escaped = false
    bytes = text.to_slice
    bytes.each_with_index do |byte, index|
      if in_string
        if escaped
          escaped = false
        elsif byte == '\\'.ord
          escaped = true
        elsif byte == '"'.ord
          in_string = false
          cuts << {index + 1, stack.dup, false}
        end
        next
      end
      case byte
      when '"'.ord
        in_string = true
      when '{'.ord, '['.ord
        stack << byte
        cuts << {index + 1, stack.dup, false}
      when '}'.ord, ']'.ord
        stack.pop?
        cuts << {index + 1, stack.dup, false}
      else
        if json_atom_byte?(byte) && !bytes[index + 1]?.try { |following| json_atom_byte?(following) }
          cuts << {index + 1, stack.dup, false}
        end
      end
    end
    cuts << {text.bytesize - (escaped ? 1 : 0), stack.dup, true} if in_string
    cuts.reverse_each.first(256).each do |offset, containers, quote|
      candidate = String.build do |io|
        io << text.byte_slice(0, offset)
        io << '"' if quote
        containers.reverse_each { |container| io << (container == '{'.ord ? '}' : ']') }
      end
      begin
        parsed = JSON.parse(candidate)
        return parsed if parsed.as_h?
      rescue JSON::ParseException
        # A dangling key or invalid number may leave an earlier valid cut.
      end
    end
    nil
  end

  # ameba:enable Metrics/CyclomaticComplexity

  private def self.json_atom_byte?(byte : UInt8) : Bool
    byte.unsafe_chr.ascii_alphanumeric? || byte == '.'.ord || byte == '-'.ord || byte == '+'.ord
  end
end
