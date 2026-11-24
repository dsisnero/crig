module Crig
  module Completion
    module Options
      # What a wire does with one option (upstream `Mapping`, v0.44 #2750). It is
      # one struct over a `Kind` with the payload that belongs to each, which is
      # how Crystal states a union whose arms carry different fields.
      struct Mapping
        enum Kind
          # The option is unset. For a set option this is an encode error.
          Nothing
          # Deep-merge this JSON object into the body, above the wire's own
          # encoding of the request and below `additional_params`.
          Send
          # Honour the option by sending nothing: the provider default already
          # does what was asked. Logged with the reason.
          Omit
          # Honour the option through markers the wire's base builder writes
          # inside the body's arrays. Valid for `cache` only.
          Place
          # The wire or model cannot honour it: an error under
          # `OnUnsupported::Error`, a warning under `OnUnsupported::Ignore`.
          Unsupported
        end

        getter kind : Kind
        # The object a `Send` merges.
        getter value : JSON::Any?
        # Why an `Omit` sends nothing, or why an `Unsupported` value is refused.
        getter reason : String?

        private def initialize(@kind : Kind, @value : JSON::Any? = nil, @reason : String? = nil)
        end

        # The option is unset.
        def self.nothing : self
          new(Kind::Nothing)
        end

        # Deep-merge `value` into the body.
        def self.send(value : JSON::Any) : self
          new(Kind::Send, value: value)
        end

        # Honour the option by sending nothing, because `reason`.
        def self.omit(reason : String) : self
          new(Kind::Omit, reason: reason)
        end

        # Honour the option through the base builder's markers.
        def self.place : self
          new(Kind::Place)
        end

        # The refusal for `reason`. Answer it only for a set option, through
        # `Mapping.of` or `Mapping.of_stop`: an unset option answers
        # `Mapping.nothing`.
        def self.unsupported(reason : String) : self
          new(Kind::Unsupported, reason: reason)
        end

        # `nothing` for an unset option, otherwise what the block answers for it.
        def self.of(value : T?, & : T -> self) : self forall T
          value.nil? ? nothing : yield value
        end

        # `nothing` for an empty stop list, otherwise what the block answers.
        def self.of_stop(stop : Array(String), & : Array(String) -> self) : self
          stop.empty? ? nothing : yield stop
        end

        def nothing? : Bool
          @kind.nothing?
        end

        # The merged object a `Send` carries, or nil for every other answer.
        def sent_value : JSON::Any?
          @value
        end
      end
    end
  end
end
