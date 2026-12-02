require "../streaming/event"

module Crig
  # An unmodeled provider item forwarded by the runtime without turning it
  # into assistant history. The payload's inspect remains content-redacted.
  struct StreamUnknown
    getter payload : Streaming::UnknownPayload

    def initialize(@payload : Streaming::UnknownPayload)
    end
  end
end
