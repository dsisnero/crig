module Crig
  module Tool
    # A tool failure's normalized classification (upstream `ToolErrorKind`,
    # #2589). One table answers three questions per kind — its stable
    # machine-readable name, whether the tool may be re-run by default, and the
    # feedback a model sees when the tool says nothing better — so a new kind
    # cannot update one and miss another.
    enum ToolErrorKind
      # Arguments could not be decoded or validated.
      InvalidArgs
      # Execution exceeded its deadline.
      Timeout
      # Execution was cancelled.
      Cancelled
      # The requested tool or resource was not found.
      NotFound
      # An authorization or permission check failed. Intentional tool refusals
      # use this normalized kind with a separate refusal disposition.
      PermissionDenied
      # A rate limit was reached.
      RateLimited
      # An upstream provider failed.
      Provider
      # A network operation failed.
      Network
      # Any other failure.
      Other

      def as_str : String
        case self
        in InvalidArgs      then "invalid_args"
        in Timeout          then "timeout"
        in Cancelled        then "cancelled"
        in NotFound         then "not_found"
        in PermissionDenied then "permission_denied"
        in RateLimited      then "rate_limited"
        in Provider         then "provider"
        in Network          then "network"
        in Other            then "other"
        end
      end

      # The kind a stable name stands for. A name this build does not know is a
      # parse failure rather than a silent `Other`, as for `ErrorKind`.
      def self.from_str(value : String) : self
        case value
        when "invalid_args"      then InvalidArgs
        when "timeout"           then Timeout
        when "cancelled"         then Cancelled
        when "not_found"         then NotFound
        when "permission_denied" then PermissionDenied
        when "rate_limited"      then RateLimited
        when "provider"          then Provider
        when "network"           then Network
        when "other"             then Other
        else
          raise JSON::ParseException.new("unknown tool error kind: #{value.inspect}", 0, 0)
        end
      end

      # Default retryability, or nil when the tool must supply a verdict.
      # Without an override, nil becomes non-retryable on the wire.
      def default_retryable : Bool?
        case self
        in Timeout, RateLimited, Network                      then true
        in InvalidArgs, NotFound, PermissionDenied, Cancelled then false
        in Provider, Other                                    then nil
        end
      end

      def default_model_feedback : String
        case self
        in InvalidArgs      then "tool arguments were invalid"
        in Timeout          then "tool execution timed out"
        in Cancelled        then "tool execution was cancelled"
        in NotFound         then "the requested tool or resource was not found"
        in PermissionDenied then "the tool denied the request"
        in RateLimited      then "the tool was rate limited; try again later"
        in Provider         then "the tool provider failed"
        in Network          then "the tool could not reach its upstream service"
        in Other            then "the tool failed"
        end
      end

      def to_s(io : IO) : Nil
        io << as_str
      end
    end
  end
end
