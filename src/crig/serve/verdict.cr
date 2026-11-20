require "json"
require "../effect/outcome"
require "../error_report"

module Crig
  module Serve
    # What a layer decides about an answer on its way out (upstream
    # `serve::Verdict`, #2538).
    #
    # `Replace` gives the consumer another answer while the record keeps the
    # handler's own. Over a streaming dispatch the events were already delivered
    # as they came, so only a failure can replace the answer there: a replacement
    # *answer* reaches the consumer as an `internal` failure naming the layer.
    struct Verdict
      enum Kind
        # The consumer receives what the handler answered.
        Keep
        # The consumer receives this instead.
        Replace
      end

      getter kind : Kind
      # `Replace`: the answer the consumer receives — an outcome, or the report of
      # the failure it is replaced with (upstream's `Result`).
      getter replacement : (Crig::Effect::Outcome | Crig::ErrorReport)?

      private def initialize(
        @kind : Kind,
        @replacement : (Crig::Effect::Outcome | Crig::ErrorReport)? = nil,
      )
      end

      # Keep the handler's answer.
      def self.keep : self
        new(Kind::Keep)
      end

      # Replace the handler's answer with `answer`.
      def self.replace(answer : Crig::Effect::Outcome | Crig::ErrorReport) : self
        new(Kind::Replace, replacement: answer)
      end

      # The variant's tag on the wire.
      def to_wire : String
        case @kind
        in .keep?    then "keep"
        in .replace? then "replace"
        end
      end

      # The verdict's wire form: the tag, then the replacement as the externally
      # tagged `Result` upstream's `Replace` carries (`{"Ok": …}`/`{"Err": …}`)
      # beside it.
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "verdict", to_wire
          if answer = @replacement
            json.field(answer.is_a?(Crig::ErrorReport) ? "Err" : "Ok") do
              answer.to_json(json)
            end
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        tag = value["verdict"]?.try(&.as_s?)
        raise Crig::ProviderError.response("A verdict requires its verdict tag") if tag.nil?

        case tag
        when "keep" then keep
        when "replace"
          if ok = value["Ok"]?
            replace(Crig::Effect::Outcome.from_json(ok.to_json))
          elsif err = value["Err"]?
            replace(Crig::ErrorReport.from_json(err.to_json))
          else
            raise Crig::ProviderError.response("A replacement verdict carries Ok or Err")
          end
        else
          raise JSON::ParseException.new("Unknown verdict: #{tag.inspect}", 0, 0)
        end
      end
    end
  end
end
