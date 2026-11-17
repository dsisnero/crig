require "json"
require "./error_kind"
require "../error_report"

module Crig
  module Tool
    struct ToolExecutionError
      getter kind : ToolErrorKind
      getter message : String
      getter retryable : Bool?
      getter code : String?
      getter http_status : Int32?
      getter? refusal : Bool
      getter model_output : ToolOutput?
      getter source : Exception?

      # A failure of `kind`. The retry verdict starts as the kind's own default,
      # as upstream's constructor does; `with_retryable` is the explicit
      # override.
      def initialize(
        kind : ToolErrorKind,
        @message : String,
        retryable : Bool? = kind.default_retryable,
        @code : String? = nil,
        @http_status : Int32? = nil,
        @refusal : Bool = false,
        @model_output : ToolOutput? = nil,
        @source : Exception? = nil,
      )
        @kind = kind
        @retryable = retryable
      end

      private def self.with_defaults(kind : ToolErrorKind, message : String, refusal : Bool = false) : self
        model_out = ToolOutput.text(message)
        new(kind, message, retryable: kind.default_retryable, refusal: refusal, model_output: model_out)
      end

      def self.invalid_args(message : String) : self
        with_defaults(ToolErrorKind::InvalidArgs, message)
      end

      def self.timeout(message : String) : self
        with_defaults(ToolErrorKind::Timeout, message)
      end

      def self.cancelled(message : String) : self
        with_defaults(ToolErrorKind::Cancelled, message)
      end

      def self.not_found(message : String) : self
        with_defaults(ToolErrorKind::NotFound, message)
      end

      def self.permission_denied(message : String) : self
        with_defaults(ToolErrorKind::PermissionDenied, message)
      end

      def self.refused(message : String) : self
        with_defaults(ToolErrorKind::PermissionDenied, message, refusal: true)
      end

      def self.rate_limited(message : String) : self
        with_defaults(ToolErrorKind::RateLimited, message)
      end

      def self.provider(message : String) : self
        with_defaults(ToolErrorKind::Provider, message)
      end

      def self.network(message : String) : self
        with_defaults(ToolErrorKind::Network, message)
      end

      def self.other(message : String) : self
        with_defaults(ToolErrorKind::Other, message)
      end

      def self.from_error(error : self) : self
        error
      end

      def self.from_error(error : Exception) : self
        other(error.message || "unknown error").redact_model_feedback.with_source(error)
      end

      def model_feedback : String?
        @model_output.try(&.as_text)
      end

      def with_model_feedback(feedback : String) : self
        ToolExecutionError.new(@kind, @message, retryable: @retryable, code: @code, http_status: @http_status, refusal: @refusal, model_output: ToolOutput.text(feedback), source: @source)
      end

      def with_model_output(output : ToolOutput) : self
        ToolExecutionError.new(@kind, @message, retryable: @retryable, code: @code, http_status: @http_status, refusal: @refusal, model_output: output, source: @source)
      end

      def redact_model_feedback : self
        with_model_feedback(@kind.default_model_feedback)
      end

      def with_retryable(retryable : Bool) : self
        ToolExecutionError.new(@kind, @message, retryable: retryable, code: @code, http_status: @http_status, refusal: @refusal, model_output: @model_output, source: @source)
      end

      def with_code(code : String) : self
        ToolExecutionError.new(@kind, @message, retryable: @retryable, code: code, http_status: @http_status, refusal: @refusal, model_output: @model_output, source: @source)
      end

      def with_http_status(status : Int32) : self
        ToolExecutionError.new(@kind, @message, retryable: @retryable, code: @code, http_status: status, refusal: @refusal, model_output: @model_output, source: @source)
      end

      def with_source(source : Exception) : self
        ToolExecutionError.new(@kind, @message, retryable: @retryable, code: @code, http_status: @http_status, refusal: @refusal, model_output: @model_output, source: source)
      end

      def to_s(io : IO) : Nil
        io << @kind.as_str << ": " << @message
      end

      # Whether the tool may reasonably be re-run: the explicit override when
      # one was set, else the kind's own default. A kind that leaves it to the
      # tool is not retryable on the wire (upstream `is_retryable`).
      # ameba:disable Naming/PredicateName
      def is_retryable? : Bool
        override = @retryable
        return override unless override.nil?

        @kind.default_retryable || false
      end

      # ameba:enable Naming/PredicateName

      # The wire form of this failure (upstream `ErrorReport::from`): the tool's
      # own classification, the retry verdict every surface agrees on, the
      # message, and whatever the tool reported beside it. Nothing is preserved
      # as a provider reply and no request id travels with a tool failure.
      def report : Crig::ErrorReport
        Crig::ErrorReport.new(
          Crig::ErrorKind::Tool,
          @message,
          retryable: is_retryable?,
          code: @code,
          http_status: @http_status,
          refusal: @refusal,
          source_chain: Crig::ErrorReport.source_chain(@source),
          tool_kind: @kind,
        )
      end

      # Diagnostics only: the model-visible output and the source's detail are
      # redacted, so a tool that echoes a credential into its error never leaks
      # it through logs or failure output (upstream #2589).
      def inspect(io : IO) : Nil
        io << "ToolExecutionError(kind: " << @kind.as_str
        io << ", retryable: " << @retryable.inspect
        io << ", code: " << @code.inspect
        io << ", http_status: " << @http_status.inspect
        io << ", refusal: " << @refusal
        io << ", model_output: \"<redacted>\""
        io << ", source_configured: " << (@source.nil? ? "false" : "true")
        io << ')'
      end
    end

    struct ToolResult
      getter output : ToolOutput
      getter disposition : ToolDisposition
      @error : ToolExecutionError?

      def initialize(@disposition : ToolDisposition, @output : ToolOutput, @error : ToolExecutionError? = nil)
      end

      def self.success(output : ToolOutput) : self
        new(ToolDisposition::Success, output)
      end

      def self.failed(err : ToolExecutionError) : self
        if err.refusal?
          new(ToolDisposition::Refused, err.model_output || ToolOutput.text(err.message), err)
        else
          new(ToolDisposition::Error, err.model_output || ToolOutput.text(err.message), err)
        end
      end

      def self.skipped(reason : String) : self
        new(ToolDisposition::Skipped, ToolOutput.text(reason))
      end

      def success? : Bool
        @disposition.success?
      end

      def error? : Bool
        @disposition.error?
      end

      def error : ToolExecutionError?
        return unless @disposition.error?
        @error
      end

      def skipped? : Bool
        @disposition.skipped?
      end

      def refused? : Bool
        @disposition.refused?
      end

      def refusal : ToolExecutionError?
        return unless @disposition.refused?
        @error
      end

      # ameba:disable Naming/PredicateName
      def is_error_kind(kind : ToolErrorKind) : Bool
        @disposition.error? && @error.try(&.kind) == kind
      end

      # The model-visible output on success or skip, the failure otherwise
      # (upstream `ToolResult::into_result`, whose `Result` is a union here).
      def into_result : ToolOutput | ToolExecutionError
        case @disposition
        in ToolDisposition::Success, ToolDisposition::Skipped
          @output
        in ToolDisposition::Error, ToolDisposition::Refused
          @error || ToolExecutionError.new(ToolErrorKind::Other, "tool execution failed")
        end
      end

      # Replace the model-visible output, keeping the disposition: a failure's
      # own words stay on the error it carries, and only what the model reads
      # changes (upstream `ToolResult::with_output`).
      def with_output(output : ToolOutput) : self
        case @disposition
        in ToolDisposition::Success
          self.class.new(ToolDisposition::Success, output)
        in ToolDisposition::Skipped
          self.class.new(ToolDisposition::Skipped, output)
        in ToolDisposition::Error
          error = @error
          rewritten = error.try(&.with_model_output(output))
          self.class.new(ToolDisposition::Error, output, rewritten || error)
        in ToolDisposition::Refused
          error = @error
          rewritten = error.try(&.with_model_output(output))
          self.class.new(ToolDisposition::Refused, output, rewritten || error)
        end
      end

      def status_name : String
        case @disposition
        in ToolDisposition::Success then "success"
        in ToolDisposition::Error   then "error"
        in ToolDisposition::Refused then "denied"
        in ToolDisposition::Skipped then "skipped"
        end
      end
    end

    enum ToolDisposition
      Success
      Error
      Refused
      Skipped
    end
  end
end
