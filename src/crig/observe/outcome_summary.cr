require "../effect/effect_family"
require "../effect/outcome"
require "../error_report"
require "./reason"

module Crig
  module Observe
    # The compact form of an outcome an observation carries (upstream
    # `observe::OutcomeSummary`, #2502): enough to classify without duplicating
    # the exchange record that holds the value.
    struct OutcomeSummary
      enum Kind
        # The handler answered with an outcome of this family.
        Ok
        # The handler or a decision answered with this report.
        Err
      end

      getter kind : Kind
      # `Ok`: the answer's family.
      getter family : Crig::Effect::EffectFamily?
      # `Err`: the report's kind and message.
      getter reason : Reason?
      # `Err`: whether the report says a retry may succeed.
      getter? retryable : Bool

      def initialize(
        @kind : Kind,
        @family : Crig::Effect::EffectFamily? = nil,
        @reason : Reason? = nil,
        @retryable : Bool = false,
      )
      end

      # The summary of an answer.
      def self.of(outcome : Crig::Effect::Outcome) : self
        new(Kind::Ok, family: outcome.family)
      end

      # The summary of a failure.
      def self.of(report : Crig::ErrorReport) : self
        new(Kind::Err, reason: Reason.from_report(report), retryable: report.retryable)
      end

      def ok? : Bool
        @kind.ok?
      end

      def error? : Bool
        @kind.err?
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          case @kind
          in .ok?
            json.field "outcome", "ok"
            if family = @family
              json.field "family" { family.to_json(json) }
            end
          in .err?
            json.field "outcome", "err"
            if reason = @reason
              json.field "reason" { reason.to_json(json) }
            end
            json.field "retryable", @retryable
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        tag = value["outcome"]?.try(&.as_s?)
        raise Crig::ProviderError.response("An outcome summary requires its outcome tag") if tag.nil?

        case tag
        when "ok"
          family = value["family"]?
          raise Crig::ProviderError.response("An ok summary requires its family") if family.nil?

          new(Kind::Ok, family: Crig::Effect::EffectFamily.from_json(family.to_json))
        when "err"
          reason = value["reason"]?
          raise Crig::ProviderError.response("An err summary requires its reason") if reason.nil?

          new(
            Kind::Err,
            reason: Reason.from_json(reason.to_json),
            retryable: value["retryable"]?.try(&.as_bool?) || false,
          )
        else
          raise JSON::ParseException.new("Unknown outcome summary: #{tag.inspect}", 0, 0)
        end
      end
    end
  end
end
