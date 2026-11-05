module Crig
  # Normalized classification of an operation failure (upstream
  # `error::ErrorKind`, #2582). The kind is the stable, machine-readable half of
  # an error: it serializes as its snake-case code, so a consumer routes on it
  # without parsing a message.
  #
  # `Tool`'s payload is not a member here, because a Crystal enum holds no
  # data: the tool's own classification travels beside the kind on
  # `ErrorReport#tool_kind` and the report writes it as upstream serializes it
  # (`{"tool": "timeout"}`).
  enum ErrorKind
    # A transport failure that produced no provider reply: a reset connection,
    # a timeout, a protocol error, an unreadable response. It never carries a
    # status; a reply the server made is `ProviderResponse`.
    Http
    # JSON serialization or deserialization failed.
    Json
    # A URL could not be parsed.
    Url
    # The request could not be built.
    Request
    # The response could not be parsed.
    Response
    # The provider reported a failure without a preserved raw response.
    Provider
    # The provider replied and its raw response was preserved: a non-2xx status
    # with a body, a 2xx error envelope, or a non-HTTP transport's error
    # payload. Status, body, request id and headers are on the report.
    ProviderResponse
    # A tool failed; `ErrorReport#tool_kind` carries the tool's own
    # classification.
    Tool
    # A conversation-memory backend failed.
    MemoryBackend
    # A conversation-memory policy or filter rejected the history.
    MemoryPolicy
    # An internal invariant was violated.
    Internal
    # The operation was cancelled.
    Cancelled
    # The operation exceeded its deadline.
    Timeout
    # The effect bus's driver is gone: the owner dropped it, so nothing can
    # serve a dispatch. A lifecycle event; never retryable on the same bus.
    BusClosed
    # No handler serves the requested key and effect family on the live bus.
    HandlerUnavailable
    # Replay requested a different effect or exhausted the log.
    Divergence
    # Policy denied dispatch before handler execution. Not retryable under the
    # same policy; distinct from program cancellation.
    Denied
    # Anything else.
    Other

    # Stable snake-case classification code, excluding variant payloads.
    def code : String
      case self
      in .http?                then "http"
      in .json?                then "json"
      in .url?                 then "url"
      in .request?             then "request"
      in .response?            then "response"
      in .provider?            then "provider"
      in .provider_response?   then "provider_response"
      in .tool?                then "tool"
      in .memory_backend?      then "memory_backend"
      in .memory_policy?       then "memory_policy"
      in .internal?            then "internal"
      in .cancelled?           then "cancelled"
      in .timeout?             then "timeout"
      in .bus_closed?          then "bus_closed"
      in .handler_unavailable? then "handler_unavailable"
      in .divergence?          then "divergence"
      in .denied?              then "denied"
      in .other?               then "other"
      end
    end

    # The kind a code names. A code this build does not know is a parse
    # failure rather than a silent `Other`: a report from another build's kind
    # would otherwise be filed wrongly.
    # ameba:disable Metrics/CyclomaticComplexity
    def self.from_code(code : String) : self
      case code
      when "http"                then Http
      when "json"                then Json
      when "url"                 then Url
      when "request"             then Request
      when "response"            then Response
      when "provider"            then Provider
      when "provider_response"   then ProviderResponse
      when "tool"                then Tool
      when "memory_backend"      then MemoryBackend
      when "memory_policy"       then MemoryPolicy
      when "internal"            then Internal
      when "cancelled"           then Cancelled
      when "timeout"             then Timeout
      when "bus_closed"          then BusClosed
      when "handler_unavailable" then HandlerUnavailable
      when "divergence"          then Divergence
      when "denied"              then Denied
      when "other"               then Other
      else
        raise JSON::ParseException.new("unknown error kind: #{code.inspect}", 0, 0)
      end
    end

    def to_json(json : JSON::Builder) : Nil
      json.string(code)
    end

    def self.new(pull : JSON::PullParser) : self
      from_code(pull.read_string)
    end
  end
end
