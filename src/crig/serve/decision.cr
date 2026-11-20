require "json"
require "../effect/effect_kind"
require "../error_kind"
require "../error_report"

module Crig
  module Serve
    # What a layer decides about a dispatch before the handler sees it (upstream
    # `serve::Decision`, #2538).
    #
    # `Patch` never changes the family or a tool call's target name — either
    # change is an `internal` report and never reaches the next layer or the
    # handler — while a tool's arguments may be patched. `Deny` answers without
    # invoking the handler and without recording a dispatch.
    struct Decision
      enum Kind
        # Serve it as it is.
        Proceed
        # Serve this instead.
        Patch
        # Answer with this report instead.
        Deny
      end

      getter kind : Kind
      # `Patch`: the effect to serve instead.
      getter patched : Crig::Effect::EffectKind?
      # `Deny`: the report the consumer reads.
      getter report : Crig::ErrorReport?

      private def initialize(
        @kind : Kind,
        @patched : Crig::Effect::EffectKind? = nil,
        @report : Crig::ErrorReport? = nil,
      )
      end

      # Serve the dispatch as it is.
      def self.proceed : self
        new(Kind::Proceed)
      end

      # Serve `kind` instead.
      def self.patch(kind : Crig::Effect::EffectKind) : self
        new(Kind::Patch, patched: kind)
      end

      # Answer with `report` instead, preserving its kind.
      def self.deny(report : Crig::ErrorReport) : self
        new(Kind::Deny, report: report)
      end

      # A denial by policy: `denied`, never retryable.
      def self.deny(reason : String) : self
        deny(
          Crig::ErrorReport.new(Crig::ErrorKind::Denied, reason, retryable: false),
        )
      end

      # The variant's tag on the wire (upstream's tagged serde).
      def to_wire : String
        case @kind
        in .proceed? then "proceed"
        in .patch?   then "patch"
        in .deny?    then "deny"
        end
      end

      # The decision's wire form: the tag, then the payload's own fields *beside*
      # it — a newtype variant of a tagged type, as upstream's internally tagged
      # serde writes it.
      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "decision", to_wire
          case @kind
          in .patch?
            if patched = @patched
              ReplyFields.flatten(json, patched.to_json)
            end
          in .deny?
            if report = @report
              ReplyFields.flatten(json, report.to_json)
            end
          in .proceed?
            # The tag is the whole decision.
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        tag = value["decision"]?.try(&.as_s?)
        raise Crig::ProviderError.response("A decision requires its decision tag") if tag.nil?

        rest = value.dup
        rest.delete("decision")
        case tag
        when "proceed" then proceed
        when "patch"   then patch(Crig::Effect::EffectKind.from_json(rest.to_json))
        when "deny"    then deny(Crig::ErrorReport.from_json(rest.to_json))
        else
          raise JSON::ParseException.new("Unknown decision: #{tag.inspect}", 0, 0)
        end
      end
    end

    # The fields of an already-serialized value, written into an object being
    # built: how a tagged variant's payload joins the tag that names it.
    module ReplyFields
      def self.flatten(json : JSON::Builder, serialized : String) : Nil
        JSON.parse(serialized).as_h.each do |key, value|
          json.field(key) { value.to_json(json) }
        end
      end
    end
  end
end
