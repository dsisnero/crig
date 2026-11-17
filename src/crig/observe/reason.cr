require "json"

module Crig
  module Observe
    # A structured reason (upstream `observe::Reason`, #2502): a stable code and
    # an optional free-text detail. The code is what a comparison keys on; the
    # detail is for a reader.
    struct Reason
      # The explicit unknown reason's code.
      UNKNOWN_CODE = "unknown"

      # A stable, machine-readable code: an `ErrorKind#code` for a fact
      # carrying a report, or an emitter's own (`intake_bound`,
      # `serial_key_busy`, `reentrant`, `ids_exhausted`, `layer_discarded`, …).
      getter code : String
      # What a reader wants to know.
      getter detail : String?

      def initialize(@code : String, @detail : String? = nil)
      end

      # A reason with a code and no detail.
      def self.code(code : String) : self
        new(code)
      end

      # A reason with a code and a detail.
      def self.with_detail(code : String, detail : String) : self
        new(code, detail)
      end

      # The reason an error report carries: its kind's stable code, its message
      # as the detail.
      def self.from_report(report : Crig::ErrorReport) : self
        with_detail(report.kind.code, report.message)
      end

      # The explicit unknown reason.
      def self.unknown : self
        code(UNKNOWN_CODE)
      end

      def unknown? : Bool
        @code == UNKNOWN_CODE
      end

      def ==(other : self) : Bool
        @code == other.code && @detail == other.detail
      end

      def hash(hasher)
        @code.hash(hasher)
        @detail.hash(hasher)
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "code", @code
          if value = @detail
            json.field "detail", value
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        code = nil
        detail = nil
        pull.read_object do |key|
          case key
          when "code"   then code = pull.read_string
          when "detail" then detail = pull.read_string
          else               pull.skip
          end
        end
        new(
          code || raise JSON::ParseException.new("a reason needs a code", pull.location[0], pull.location[1]),
            detail,
        )
      end
    end
  end
end
