require "json"
require "../effect/outcome"
require "../error_report"
require "../provider_error"

module Crig
  module Serve
    # What a layer decides about an answer on its way out (upstream
    # `serve::Verdict`, #2538).
    #
    # `Replace` gives the consumer another answer while the record keeps the
    # handler's own. Over a streaming dispatch the events were already delivered
    # as they came, so only a failure can replace the answer there: a replacement
    # *answer* reaches the consumer as an `internal` failure naming the layer.
    #
    # The variants are the pin's enum arms — one type each, chosen by the wire's
    # `verdict` tag (`use_json_discriminator`), and `Replace`'s answer is the
    # externally tagged `Result` upstream carries (`{"Ok": …}` / `{"Err": …}`).
    abstract class Verdict
      include JSON::Serializable

      use_json_discriminator "verdict", {keep: Keep, replace: Replace}

      # Keep the handler's answer.
      def self.keep : Verdict
        Keep.new
      end

      # Replace the handler's answer with `answer`.
      def self.replace(answer : Crig::Effect::Outcome | Crig::ErrorReport) : Verdict
        case answer
        in Crig::ErrorReport then Replace.new(err: answer)
        in Crig::Effect::Outcome
          Replace.new(ok: answer)
        end
      end

      # The consumer receives what the handler answered.
      class Keep < Verdict
        @[JSON::Field(key: "verdict")]
        getter verdict : String

        def initialize(@verdict : String = "keep")
        end
      end

      # The consumer receives this instead: an outcome, or the report of the
      # failure it is replaced with (upstream's `Result`). Exactly one is set.
      class Replace < Verdict
        @[JSON::Field(key: "verdict")]
        getter verdict : String
        # `Ok`: the answer the consumer receives.
        @[JSON::Field(key: "Ok", emit_null: false)]
        getter ok : Crig::Effect::Outcome?
        # `Err`: the failure the consumer reads instead.
        @[JSON::Field(key: "Err", emit_null: false)]
        getter err : Crig::ErrorReport?

        def initialize(
          @ok : Crig::Effect::Outcome? = nil,
          @err : Crig::ErrorReport? = nil,
          @verdict : String = "replace",
        )
        end

        # A replacement carries its outcome or its failure, never both and never
        # neither (`after_initialize` runs for a parsed verdict as well).
        def after_initialize
          return unless @ok.nil? == @err.nil?

          raise Crig::ProviderError.response("A replacement verdict carries Ok or Err")
        end

        # The answer the consumer receives instead.
        def replacement : Crig::Effect::Outcome | Crig::ErrorReport
          @ok || @err || raise Crig::ProviderError.response("A replacement verdict carries Ok or Err")
        end
      end
    end
  end
end
