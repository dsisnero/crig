module Crig
  # Host-facing diagnostics scrubbing (upstream #2502). A host that persists
  # its own failure records and checkpoints can scrub them with the same rules
  # the observe adapter uses: a URL's credentials become secrets, and a
  # diagnostic carrying one is redacted whole.
  module Observe
    # Diagnostics longer than this are not persisted, so a credential is never
    # truncated into a useful prefix.
    LIMIT = 512

    QUERY_SECRET_NAMES = %w[key api_key api-key token access_token]

    SENSITIVE_MARKERS = [
      "bearer ",
      "api_key",
      "api-key",
      "access_token",
      "key=",
      "token=",
      "authorization",
      "sk-",
      "aiza",
    ]

    # The credential-bearing values in `value`: URL userinfo and the secrets
    # carried by a `key`/`api_key`/`api-key`/`token`/`access_token` query
    # parameter, in raw and percent-decoded form. Sorted and de-duplicated.
    def self.diagnostic_url_secrets(value : String) : Array(String)
      secrets = [] of String
      parsed = URI.parse(value) rescue nil

      if parsed
        if user = parsed.user
          unless user.empty?
            secrets << user
            secrets << normalized(user)
          end
        end
        if password = parsed.password
          secrets << password
          secrets << normalized(password)
        end
      end

      query = parsed.try(&.query)
      if query.nil?
        if index = value.index('?')
          query = value[index + 1..].split('#', 2).first
        end
      end

      (query || "").split('&').each do |pair|
        decoded_name, _, decoded_value = URI.decode_www_form(pair).partition('=')
        next unless QUERY_SECRET_NAMES.includes?(decoded_name.downcase)

        if equals = pair.index('=')
          secrets << pair[equals + 1..]
        end
        secrets << decoded_value
      end

      secrets.reject!(&.empty?)
      secrets.sort!
      secrets.uniq!
      secrets
    end

    # `value` with control characters removed, unless it is longer than
    # `LIMIT` (then `"[truncated]"`) or carries a secret or a sensitive marker
    # (then `"[redacted]"`).
    def self.scrub_diagnostic(value : String, secrets : Array(String)) : String
      return "[truncated]" if value.size > LIMIT

      cleaned = strip_controls(value)
      comparable = normalized(cleaned)
      lower = comparable.downcase

      secrets.each do |secret|
        raw = strip_controls(secret)
        decoded = normalized(secret)
        [raw, decoded].each do |candidate|
          next if candidate.empty?
          return "[redacted]" if cleaned.includes?(candidate) || comparable.includes?(candidate)
        end
      end

      return "[redacted]" if SENSITIVE_MARKERS.any? { |marker| lower.includes?(marker) }

      cleaned
    end

    # Percent-decode for comparison only, dropping control characters on both
    # sides. Unlike form decoding, `+` stays a literal character.
    private def self.normalized(value : String) : String
      cleaned = strip_controls(value)
      bytes = cleaned.to_slice
      decoded = String::Builder.new
      index = 0
      while index < bytes.size
        byte = bytes[index]
        if byte == 0x25 && (high = hex_value(bytes[index + 1]?)) && (low = hex_value(bytes[index + 2]?))
          decoded.write_byte(((high * 16) + low).to_u8)
          index += 3
          next
        end
        decoded.write_byte(byte)
        index += 1
      end
      strip_controls(decoded.to_s)
    end

    private def self.hex_value(byte : UInt8?) : Int32?
      return unless byte

      case char = byte.chr
      when '0'..'9' then char.ord - '0'.ord
      when 'a'..'f' then char.ord - 'a'.ord + 10
      when 'A'..'F' then char.ord - 'A'.ord + 10
      end
    end

    private def self.strip_controls(value : String) : String
      value.chars.reject(&.control?).join
    end

    # One usage counter a provider payload may spell as a number or null: only
    # a non-negative JSON integer is a count; anything else stays unknown rather
    # than failing the payload. v0.44 dropped the shared `observe::lenient_count`
    # deserializer for `AdapterUsage` (it derives plain serde now) and each
    # projector states this rule inline (`Value::as_u64`); the port keeps one
    # door for them.
    def self.lenient_count(value : JSON::Any?) : UInt64?
      count = value.try(&.as_i?)
      return unless count

      count >= 0 ? count.to_u64 : nil
    end
  end
end
