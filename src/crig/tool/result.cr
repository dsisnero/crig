require "json"
require "./error_kind"
require "../error_report"

module Crig
  module Tool
    # The report a rebuilt failure keeps as its source (upstream's
    # `ToolExecutionError::from(ErrorReport)` sets `source = report`). Crystal
    # has no `downcast_ref`, so this wrapper is how the report stays reachable
    # without a second `report` field.
    class ReportedFailure < Exception
      getter report : Crig::ErrorReport

      def initialize(@report : Crig::ErrorReport)
        super(@report.message)
      end
    end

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
        # Upstream's constructor presents the message to the model unless a
        # caller supplies something safer.
        @model_output ||= ToolOutput.text(@message)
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

      # A failure rebuilt from a report (upstream `From<ErrorReport> for
      # ToolExecutionError`): a tool report keeps its own kind, any other report
      # maps its classification onto the tool vocabulary, the retry verdict and
      # the code/status ride along, and the report itself stays the failure's
      # source (`#reported_source`).
      def self.from_report(report : Crig::ErrorReport) : self
        kind = case report.kind
               in .tool?                          then report.tool_kind || ToolErrorKind::Other
               in .timeout?                       then ToolErrorKind::Timeout
               in .cancelled?                     then ToolErrorKind::Cancelled
               in .denied?                        then ToolErrorKind::PermissionDenied
               in .handler_unavailable?           then ToolErrorKind::NotFound
               in .http?                          then ToolErrorKind::Network
               in .provider?, .provider_response? then ToolErrorKind::Provider
               in .json?, .url?, .request?, .response?, .memory_backend?,
                  .memory_policy?, .internal?, .bus_closed?, .divergence?, .other?
                 ToolErrorKind::Other
               end
        error = report.refusal ? refused(report.message) : new(kind, report.message)
        error = error.with_retryable(report.retryable)
        if code = report.code
          error = error.with_code(code)
        end
        if status = report.http_status
          error = error.with_http_status(status)
        end
        error.with_source(ReportedFailure.new(report))
      end

      # The report this failure was rebuilt from, when it was (upstream's
      # `source.downcast_ref::<ErrorReport>()`). Nil for a failure that arose in
      # a tool.
      def reported_source : Crig::ErrorReport?
        @source.as?(ReportedFailure).try(&.report)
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

      # The wire form of a failure (upstream `ToolExecutionErrorRepr`): every
      # field but the source, which is live process state and does not cross a
      # wire. Nothing is skipped when it is absent, so a reader always finds the
      # key — `retryable`, `code` and `http_status` are written as null rather
      # than dropped. A failure built without an explicit presentation carries
      # its own message as the model-visible output, which is exactly what
      # upstream's constructor guarantees.
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "kind", @kind.as_str
          json.field "message", @message
          json.field "model_output" { (@model_output || ToolOutput.text(@message)).to_json(json) }
          json.field "retryable", @retryable
          json.field "code", @code
          json.field "http_status", @http_status
          json.field "refusal", @refusal
        end
      end

      # A read-back restores every wire field and no source, so its presentation
      # is the one the payload carried.
      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h

        kind_name = value["kind"]?.try(&.as_s?)
        raise "A tool execution error requires a kind" if kind_name.nil?

        message = value["message"]?.try(&.as_s?)
        raise "A tool execution error requires a message" if message.nil?

        model_output = value["model_output"]?
        raise "A tool execution error requires its model output" if model_output.nil?

        refusal = value["refusal"]?.try(&.as_bool?)
        raise "A tool execution error requires its refusal flag" if refusal.nil?

        http_status = value["http_status"]?.try(&.as_i?)
        new(
          ToolErrorKind.from_str(kind_name),
          message,
          retryable: value["retryable"]?.try(&.as_bool?),
          code: value["code"]?.try(&.as_s?),
          http_status: http_status.try(&.to_i32),
          refusal: refusal.as(Bool),
          model_output: ToolOutput.from_json(model_output.to_json),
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

      # The result's wire form (upstream's `#[serde(transparent)]` over the
      # tagged disposition): the `{status, value}` envelope itself, with no
      # wrapper. The value is the output for a success or a skip, and the whole
      # failure for an error or a refusal.
      def to_json(json : JSON::Builder) : Nil
        failure = failure_for_wire
        json.object do
          json.field "status", @disposition.to_wire
          json.field "value" do
            if error = failure
              error.to_json(json)
            else
              @output.to_json(json)
            end
          end
        end
      end

      # A read-back takes the disposition from the tag, not from the payload's
      # refusal flag: upstream's tagged enum restores exactly the variant the
      # tag names. A failure's model-visible output comes from the failure
      # itself, where `failed` put it.
      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h

        tag = value["status"]?.try(&.as_s?)
        raise "A tool result requires a status" if tag.nil?

        payload = value["value"]?
        raise "A tool result requires its value" if payload.nil?

        case disposition = ToolDisposition.from_wire(tag)
        in .success?, .skipped?
          new(disposition, ToolOutput.from_json(payload.to_json))
        in .error?, .refused?
          error = ToolExecutionError.from_json(payload.to_json)
          new(disposition, error.model_output || ToolOutput.text(error.message), error)
        end
      end

      # The failure an error or refusal carries. A result built straight from
      # `new` without one has nothing to write where the envelope expects it.
      private def failure_for_wire : ToolExecutionError?
        case @disposition
        in .success?, .skipped? then nil
        in .error?, .refused?   then @error || raise "A failed tool result carries no error to write"
        end
      end
    end

    enum ToolDisposition
      Success
      Error
      Refused
      Skipped

      # The variant's own tag on the wire (upstream's
      # `#[serde(tag = "status", content = "value", rename_all = "snake_case")]`;
      # the `content` half is `ToolResult#to_json`). It is not
      # `ToolResult#status_name`: a refusal reports `denied` there and `refused`
      # here, because one names the telemetry disposition and the other the
      # variant.
      def to_wire : String
        case self
        in .success? then "success"
        in .error?   then "error"
        in .refused? then "refused"
        in .skipped? then "skipped"
        end
      end

      # The variant a tag names; a tag this build does not know is a parse
      # failure rather than a silent skip, as for `ToolErrorKind`.
      def self.from_wire(tag : String) : self
        case tag
        when "success" then Success
        when "error"   then Error
        when "refused" then Refused
        when "skipped" then Skipped
        else
          raise JSON::ParseException.new("Unknown tool result status: #{tag.inspect}", 0, 0)
        end
      end
    end
  end
end
