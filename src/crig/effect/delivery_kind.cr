module Crig
  module Effect
    # What a scheduled consumer collected at one observation boundary (upstream
    # `effect::DeliveryKind`, #2538).
    #
    # A tagged Rust enum becomes a kind-tagged struct here; `#stream`'s count is
    # the payload only that variant carries.
    struct DeliveryKind
      enum Kind
        # The effect's outcome became visible.
        Outcome
        # The effect was cancelled after its original handler answer was
        # recorded, without delivering an outcome.
        Cancelled
        # A batch of stream items became visible together.
        Stream
      end

      getter kind : Kind
      # `Stream`: the items collected since the preceding delivery for this
      # effect (error items included).
      getter items : Int32?

      def initialize(@kind : Kind, @items : Int32? = nil)
      end

      # The effect's outcome became visible.
      def self.outcome : self
        new(Kind::Outcome)
      end

      # The effect was cancelled without delivering an outcome.
      def self.cancelled : self
        new(Kind::Cancelled)
      end

      # A batch of `items` stream items became visible together.
      def self.stream(items : Int32) : self
        new(Kind::Stream, items)
      end

      # The variant's label, as the wire spells it (upstream
      # `#[serde(tag = "delivery", rename_all = "snake_case")]`).
      def to_wire : String
        case @kind
        in .outcome?   then "outcome"
        in .cancelled? then "cancelled"
        in .stream?    then "stream"
        end
      end

      def to_json(json : JSON::Builder) : Nil
        json.object do
          json.field "delivery", to_wire
          if items = @items
            json.field "items", items
          end
        end
      end

      def self.new(pull : JSON::PullParser) : self
        value = JSON::Any.new(pull).as_h
        tag = value["delivery"]?.try(&.as_s?) || raise "DeliveryKind requires a delivery tag"
        case tag
        when "outcome"   then outcome
        when "cancelled" then cancelled
        when "stream"
          items = value["items"]?.try(&.as_i?) || raise "A stream delivery requires its item count"
          stream(items)
        else
          raise Crig::ProviderError.response("Unknown delivery kind: #{tag}")
        end
      end
    end
  end
end
